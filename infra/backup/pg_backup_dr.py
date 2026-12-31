#!/usr/bin/env python3
"""PlateGrid Cloud DR Tooling: Authenticated AES-256-GCM Backup, WAL PITR & Restore Verifier.

Zero plaintext credentials are ever written to manifests or logs.
All encrypted artifacts bind their JSON header as AES-GCM associated data (AAD)
and record the plaintext SHA-256 digest inside AAD to prevent silent corruption
or truncation attacks.
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import secrets
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import uuid
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

import psycopg
from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.pbkdf2 import PBKDF2HMAC

MAGIC = b"PGDRENC1"
GENESIS_HASH = "0" * 64
KDF_ITERATIONS = 200_000

TENANT_TABLES: tuple[str, ...] = (
    "users",
    "paired_devices",
    "refresh_tokens",
    "menu_categories",
    "menu_items",
    "tables",
    "table_sessions",
    "pending_qr_orders",
    "kots",
    "bills",
    "expenses",
    "audit_logs",
    "sync_events",
    "tenant_subscriptions",
)

EXPECTED_TRIGGERS: dict[str, tuple[str, ...]] = {
    "bills": ("trg_guard_voided_bill", "trg_guard_bill_delete"),
    "audit_logs": ("trg_guard_audit_log_update",),
}


def find_pg_bin(name: str) -> str:
    """Locate a PostgreSQL CLI binary across Linux, macOS, and Windows."""
    env_dir = os.environ.get("PG_BIN_DIR", "").strip()
    if env_dir:
        for candidate_name in (f"{name}.exe", name):
            p = Path(env_dir) / candidate_name
            if p.is_file():
                return str(p)

    for candidate_name in (name, f"{name}.exe"):
        found = shutil.which(candidate_name)
        if found:
            return found

    win_roots = [
        Path(r"C:\Program Files\PostgreSQL\18\bin"),
        Path(r"C:\Program Files\PostgreSQL\17\bin"),
        Path(r"C:\Program Files\PostgreSQL\16\bin"),
    ]
    for root in win_roots:
        for candidate_name in (f"{name}.exe", name):
            p = root / candidate_name
            if p.is_file():
                return str(p)

    for pg_ver in ("18", "17", "16"):
        p = Path(f"/usr/lib/postgresql/{pg_ver}/bin/{name}")
        if p.is_file():
            return str(p)

    raise FileNotFoundError(f"PostgreSQL binary not found: {name}")


def normalize_libpq_url(url: str) -> str:
    """Convert SQLAlchemy async URLs (postgresql+asyncpg://) into libpq URLs."""
    return url.replace("postgresql+asyncpg://", "postgresql://").replace(
        "postgresql+psycopg://", "postgresql://"
    )


def _derive_aes_key(passphrase: str, salt: bytes, iterations: int) -> bytes:
    if len(passphrase.strip()) < 16:
        raise ValueError("Backup passphrase must be at least 16 characters.")
    kdf = PBKDF2HMAC(
        algorithm=hashes.SHA256(),
        length=32,
        salt=salt,
        iterations=iterations,
    )
    return kdf.derive(passphrase.encode("utf-8"))


def encrypt_file(
    *,
    src_path: Path,
    dest_path: Path,
    passphrase: str,
    kind: str,
    extra_meta: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Encrypt `src_path` to `dest_path` using AES-256-GCM with AAD-bound metadata."""
    plaintext = src_path.read_bytes()
    plaintext_sha256 = hashlib.sha256(plaintext).hexdigest()
    salt = secrets.token_bytes(16)
    nonce = secrets.token_bytes(12)
    key = _derive_aes_key(passphrase, salt, KDF_ITERATIONS)

    meta: dict[str, Any] = {
        "version": 1,
        "kind": kind,
        "kdf": "pbkdf2_hmac_sha256",
        "kdf_iterations": KDF_ITERATIONS,
        "salt_b64": base64.b64encode(salt).decode("ascii"),
        "plaintext_sha256": plaintext_sha256,
        "plaintext_bytes": len(plaintext),
        "created_at": datetime.now(UTC).isoformat(),
    }
    if extra_meta:
        meta.update(extra_meta)

    meta_bytes = json.dumps(meta, sort_keys=True, separators=(",", ":")).encode("utf-8")
    ciphertext = AESGCM(key).encrypt(nonce, plaintext, meta_bytes)
    envelope = MAGIC + struct.pack(">I", len(meta_bytes)) + meta_bytes + nonce + ciphertext
    ciphertext_sha256 = hashlib.sha256(envelope).hexdigest()

    dest_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_dest = dest_path.with_name(f".{dest_path.name}.{secrets.token_hex(4)}.tmp")
    try:
        tmp_dest.write_bytes(envelope)
        os.replace(tmp_dest, dest_path)
    finally:
        if tmp_dest.exists():
            tmp_dest.unlink(missing_ok=True)

    return {
        "archive_path": str(dest_path),
        "kind": kind,
        "plaintext_sha256": plaintext_sha256,
        "ciphertext_sha256": ciphertext_sha256,
        "plaintext_bytes": len(plaintext),
        "ciphertext_bytes": len(envelope),
        "created_at": meta["created_at"],
    }


def decrypt_file(*, src_path: Path, dest_path: Path, passphrase: str) -> dict[str, Any]:
    """Authenticate and decrypt `src_path` into `dest_path`, verifying AAD & SHA-256."""
    raw = src_path.read_bytes()
    if len(raw) < len(MAGIC) + 4 + 12 + 16 or raw[: len(MAGIC)] != MAGIC:
        raise ValueError(f"Invalid PGDR archive header: {src_path}")

    offset = len(MAGIC)
    (meta_len,) = struct.unpack(">I", raw[offset : offset + 4])
    offset += 4
    if meta_len <= 0 or offset + meta_len + 12 + 16 > len(raw):
        raise ValueError("Corrupted PGDR metadata length.")

    meta_bytes = raw[offset : offset + meta_len]
    offset += meta_len
    meta = json.loads(meta_bytes.decode("utf-8"))

    nonce = raw[offset : offset + 12]
    ciphertext = raw[offset + 12 :]

    salt = base64.b64decode(meta["salt_b64"])
    iterations = int(meta.get("kdf_iterations", KDF_ITERATIONS))
    key = _derive_aes_key(passphrase, salt, iterations)

    plaintext = AESGCM(key).decrypt(nonce, ciphertext, meta_bytes)
    actual_sha = hashlib.sha256(plaintext).hexdigest()
    expected_sha = str(meta.get("plaintext_sha256", ""))
    if actual_sha != expected_sha:
        raise ValueError("Plaintext SHA-256 mismatch after AES-GCM decryption.")

    dest_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_dest = dest_path.with_name(f".{dest_path.name}.{secrets.token_hex(4)}.tmp")
    try:
        tmp_dest.write_bytes(plaintext)
        os.replace(tmp_dest, dest_path)
    finally:
        if tmp_dest.exists():
            tmp_dest.unlink(missing_ok=True)

    return meta


def peek_metadata(src_path: Path) -> dict[str, Any]:
    """Read unencrypted header metadata from a PGDR archive (does not contain secrets)."""
    with src_path.open("rb") as f:
        magic = f.read(len(MAGIC))
        if magic != MAGIC:
            raise ValueError(f"Invalid PGDR archive header: {src_path}")
        raw_len = f.read(4)
        (meta_len,) = struct.unpack(">I", raw_len)
        meta_bytes = f.read(meta_len)
    result: dict[str, Any] = json.loads(meta_bytes.decode("utf-8"))
    return result


def compute_audit_entry_hash(
    *,
    restaurant_id: uuid.UUID | str,
    audit_seq: int,
    timestamp: datetime,
    category: str,
    severity: str,
    action: str,
    message: str,
    user_id: str,
    user_name: str,
    user_role: str,
    device_id: str,
    metadata: dict[str, Any],
    prev_hash: str,
) -> str:
    canonical_meta = json.dumps(metadata, sort_keys=True, separators=(",", ":"), default=str)
    ts_iso = timestamp.astimezone(UTC).isoformat()
    payload = "|".join(
        [
            str(restaurant_id).lower(),
            str(audit_seq),
            ts_iso,
            category,
            severity,
            action,
            message,
            user_id,
            user_name,
            user_role,
            device_id,
            canonical_meta,
            prev_hash,
        ]
    )
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


def _free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def _get_passphrase(args: argparse.Namespace) -> str:
    env_var = getattr(args, "passphrase_env", "BACKUP_PASSPHRASE")
    val = os.environ.get(env_var, "").strip()
    if not val:
        raise ValueError(f"Encryption passphrase environment variable '{env_var}' is not set.")
    return val


def cmd_backup_dump(args: argparse.Namespace) -> dict[str, Any]:
    passphrase = _get_passphrase(args)
    pg_dump = find_pg_bin("pg_dump")
    db_url = normalize_libpq_url(args.db_url)
    out_dir = Path(args.output_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    stamp = datetime.now(UTC).strftime("%Y%m%dT%H%M%SZ")
    enc_path = out_dir / f"plategrid_{stamp}.dump.enc"
    manifest_path = out_dir / f"plategrid_{stamp}.meta.json"

    with tempfile.TemporaryDirectory(prefix="pgdr_dump_") as tmp_dir:
        raw_dump = Path(tmp_dir) / "plategrid.dump"
        subprocess.run(  # noqa: S603
            [
                pg_dump,
                "--format=custom",
                "--compress=6",
                "--no-owner",
                f"--file={raw_dump}",
                db_url,
            ],
            check=True,
        )
        info = encrypt_file(
            src_path=raw_dump,
            dest_path=enc_path,
            passphrase=passphrase,
            kind="pg_dump_custom",
        )

    manifest_path.write_text(json.dumps(info, indent=2) + "\n", encoding="utf-8")
    return {"ok": True, **info, "manifest_path": str(manifest_path)}


def cmd_archive_wal(args: argparse.Namespace) -> dict[str, Any]:
    passphrase = _get_passphrase(args)
    src_path = Path(args.src)
    wal_dir = Path(args.wal_dir)
    wal_dir.mkdir(parents=True, exist_ok=True)
    dest_path = wal_dir / f"{args.name}.wal.enc"

    src_sha = hashlib.sha256(src_path.read_bytes()).hexdigest()
    if dest_path.is_file():
        existing_meta = peek_metadata(dest_path)
        if existing_meta.get("plaintext_sha256") == src_sha:
            return {
                "ok": True,
                "archive_path": str(dest_path),
                "deduplicated": True,
                "plaintext_sha256": src_sha,
            }

    info = encrypt_file(
        src_path=src_path,
        dest_path=dest_path,
        passphrase=passphrase,
        kind="wal_segment",
        extra_meta={"segment_name": args.name},
    )
    return {"ok": True, "deduplicated": False, **info}


def cmd_restore_wal(args: argparse.Namespace) -> dict[str, Any]:
    passphrase = _get_passphrase(args)
    wal_dir = Path(args.wal_dir)
    enc_path = wal_dir / f"{args.name}.wal.enc"
    if not enc_path.is_file():
        raise FileNotFoundError(f"Archived WAL segment not found: {enc_path}")
    meta = decrypt_file(src_path=enc_path, dest_path=Path(args.dest), passphrase=passphrase)
    return {"ok": True, "segment_name": args.name, "plaintext_sha256": meta["plaintext_sha256"]}


def verify_restored_database(conn_url: str) -> dict[str, Any]:
    """Verify RLS policies, triggers, and full cryptographic audit hash-chains on a database."""
    libpq_url = normalize_libpq_url(conn_url)
    with psycopg.connect(libpq_url) as conn:
        with conn.cursor() as cur:
            # 1. Verify FORCE ROW LEVEL SECURITY on all tenant tables
            cur.execute(
                """
                SELECT relname, relrowsecurity, relforcerowsecurity
                FROM pg_class
                WHERE relnamespace = 'public'::regnamespace
                  AND relkind = 'r'
                """
            )
            rls_map = {row[0]: (bool(row[1]), bool(row[2])) for row in cur.fetchall()}
            missing_rls: list[str] = []
            for tbl in TENANT_TABLES:
                rls_on, force_on = rls_map.get(tbl, (False, False))
                if not (rls_on and force_on):
                    missing_rls.append(tbl)
            if missing_rls:
                raise RuntimeError(
                    f"Missing ENABLE/FORCE ROW LEVEL SECURITY on tables: {missing_rls}"
                )

            # 2. Verify immutability triggers
            cur.execute(
                """
                SELECT c.relname, t.tgname
                FROM pg_trigger t
                JOIN pg_class c ON c.oid = t.tgrelid
                WHERE NOT t.tgisinternal
                  AND c.relnamespace = 'public'::regnamespace
                """
            )
            present_triggers: dict[str, set[str]] = {}
            for tbl, tgname in cur.fetchall():
                present_triggers.setdefault(str(tbl), set()).add(str(tgname))
            for tbl, expected in EXPECTED_TRIGGERS.items():
                got = present_triggers.get(tbl, set())
                missing = [tg for tg in expected if tg not in got]
                if missing:
                    raise RuntimeError(f"Missing security triggers on {tbl}: {missing}")

            # 3. Collect record summary counts
            counts: dict[str, int] = {}
            summary_tables = (
                "restaurants",
                "users",
                "menu_items",
                "tables",
                "kots",
                "bills",
                "audit_logs",
            )
            for tbl in summary_tables:
                cur.execute(f"SELECT count(*) FROM {tbl}")  # noqa: S608
                row = cur.fetchone()
                counts[tbl] = int(row[0] if row else 0)

            # 4. Verify hash chain across every tenant restaurant
            cur.execute("SELECT id FROM restaurants ORDER BY created_at ASC")
            tenant_ids = [row[0] for row in cur.fetchall()]
            checked_audit_rows = 0
            tenant_heads: dict[str, str | None] = {}

            for rid in tenant_ids:
                cur.execute(
                    """
                    SELECT audit_seq, timestamp, category, severity, action, message,
                           user_id, user_name, user_role, device_id, metadata,
                           prev_hash, entry_hash
                    FROM audit_logs
                    WHERE restaurant_id = %s
                    ORDER BY audit_seq ASC
                    """,
                    (rid,),
                )
                rows = cur.fetchall()
                expected_prev = GENESIS_HASH
                for idx, r in enumerate(rows, start=1):
                    (
                        audit_seq,
                        timestamp,
                        category,
                        severity,
                        action,
                        message,
                        user_id,
                        user_name,
                        user_role,
                        device_id,
                        metadata_json,
                        prev_hash,
                        entry_hash,
                    ) = r
                    if audit_seq != idx:
                        raise RuntimeError(
                            f"Audit sequence gap for tenant {rid}: expected {idx}, got {audit_seq}"
                        )
                    if prev_hash != expected_prev:
                        raise RuntimeError(
                            f"Audit prev_hash mismatch at seq {audit_seq} for tenant {rid}"
                        )
                    recomputed = compute_audit_entry_hash(
                        restaurant_id=rid,
                        audit_seq=audit_seq,
                        timestamp=timestamp,
                        category=category,
                        severity=severity,
                        action=action,
                        message=message,
                        user_id=user_id,
                        user_name=user_name,
                        user_role=user_role,
                        device_id=device_id,
                        metadata=metadata_json or {},
                        prev_hash=prev_hash,
                    )
                    if recomputed != entry_hash:
                        raise RuntimeError(
                            f"Audit entry_hash tampered at seq {audit_seq} for tenant {rid}"
                        )
                    expected_prev = entry_hash
                    checked_audit_rows += 1
                tenant_heads[str(rid)] = expected_prev if rows else None

    return {
        "valid": True,
        "rls_verified_tables": len(TENANT_TABLES),
        "checked_tenants": len(tenant_ids),
        "checked_audit_rows": checked_audit_rows,
        "tenant_heads": tenant_heads,
        "counts": counts,
    }


def _bootstrap_isolated_restore_target(db_url: str) -> None:
    """Ensure the runtime non-superuser role `plategrid_app` exists before pg_restore."""
    libpq_url = normalize_libpq_url(db_url)
    with psycopg.connect(libpq_url, autocommit=True) as conn, conn.cursor() as cur:
        cur.execute(
            """
            DO $$
            BEGIN
                IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'plategrid_app') THEN
                    CREATE ROLE plategrid_app LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS
                    PASSWORD 'plategrid_restore_verify_secret';
                END IF;
            END $$;
            """
        )


def cmd_restore_verify(args: argparse.Namespace) -> dict[str, Any]:
    passphrase = _get_passphrase(args)
    archive_path = Path(args.archive)
    if not archive_path.is_file():
        raise FileNotFoundError(f"Encrypted backup archive not found: {archive_path}")

    target_url = args.target_db_url
    if target_url:
        with tempfile.TemporaryDirectory(prefix="pgdr_dec_") as tmp_dir:
            raw_dump = Path(tmp_dir) / "restore.dump"
            decrypt_file(src_path=archive_path, dest_path=raw_dump, passphrase=passphrase)
            _bootstrap_isolated_restore_target(target_url)
            pg_restore = find_pg_bin("pg_restore")
            subprocess.run(  # noqa: S603
                [
                    pg_restore,
                    "--exit-on-error",
                    "--no-owner",
                    f"--dbname={normalize_libpq_url(target_url)}",
                    str(raw_dump),
                ],
                check=True,
            )
        report = verify_restored_database(target_url)
        return {"ok": True, "isolated_ephemeral_cluster": False, **report}

    initdb = find_pg_bin("initdb")
    pg_ctl = find_pg_bin("pg_ctl")
    pg_restore = find_pg_bin("pg_restore")
    port = _free_port()

    with tempfile.TemporaryDirectory(prefix="pgdr_restore_") as tmp_dir:
        tmp_root = Path(tmp_dir)
        data_dir = tmp_root / "pgdata"
        log_file = tmp_root / "postgres_restore.log"
        raw_dump = tmp_root / "restore.dump"
        decrypt_file(src_path=archive_path, dest_path=raw_dump, passphrase=passphrase)

        subprocess.run(  # noqa: S603
            [
                initdb,
                "-D",
                str(data_dir),
                "-U",
                "postgres",
                "-A",
                "trust",
                "--encoding=UTF8",
                "--locale=C",
                "--no-sync",
            ],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        subprocess.run(  # noqa: S603
            [
                pg_ctl,
                "-D",
                str(data_dir),
                "-l",
                str(log_file),
                "-o",
                f"-p {port} -c listen_addresses=127.0.0.1 -F -c synchronous_commit=off",
                "-w",
                "start",
            ],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        try:
            admin_url = f"postgresql://postgres@127.0.0.1:{port}/postgres"
            restore_db_url = f"postgresql://postgres@127.0.0.1:{port}/plategrid_restore_verify"
            with psycopg.connect(admin_url, autocommit=True) as conn:
                conn.execute("CREATE DATABASE plategrid_restore_verify;")
            _bootstrap_isolated_restore_target(restore_db_url)
            subprocess.run(  # noqa: S603
                [
                    pg_restore,
                    "--exit-on-error",
                    "--no-owner",
                    f"--dbname={restore_db_url}",
                    str(raw_dump),
                ],
                check=True,
            )
            report = verify_restored_database(restore_db_url)
            return {
                "ok": True,
                "isolated_ephemeral_cluster": True,
                "archive": str(archive_path),
                **report,
            }
        finally:
            subprocess.run(  # noqa: S603
                [pg_ctl, "-D", str(data_dir), "-m", "immediate", "-w", "stop"],
                check=False,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="PlateGrid Encrypted PostgreSQL Backup, WAL PITR & Restore Verifier"
    )
    sub = parser.add_subparsers(dest="command", required=True)

    p_dump = sub.add_parser("backup-dump", help="Create AES-256-GCM encrypted pg_dump archive")
    p_dump.add_argument("--db-url", required=True, help="PostgreSQL connection URL")
    p_dump.add_argument("--output-dir", required=True, help="Destination directory for dumps")
    p_dump.add_argument("--passphrase-env", default="BACKUP_PASSPHRASE")

    p_dec = sub.add_parser("decrypt-file", help="Decrypt and verify a .enc backup/WAL artifact")
    p_dec.add_argument("--input", required=True)
    p_dec.add_argument("--output", required=True)
    p_dec.add_argument("--passphrase-env", default="BACKUP_PASSPHRASE")

    p_wal_a = sub.add_parser(
        "archive-wal",
        help="Encrypt a PostgreSQL WAL segment into archive dir",
    )
    p_wal_a.add_argument("--src", required=True)
    p_wal_a.add_argument("--name", required=True)
    p_wal_a.add_argument("--wal-dir", required=True)
    p_wal_a.add_argument("--passphrase-env", default="BACKUP_PASSPHRASE")

    p_wal_r = sub.add_parser("restore-wal", help="Decrypt a WAL segment during PITR recovery")
    p_wal_r.add_argument("--name", required=True)
    p_wal_r.add_argument("--dest", required=True)
    p_wal_r.add_argument("--wal-dir", required=True)
    p_wal_r.add_argument("--passphrase-env", default="BACKUP_PASSPHRASE")

    p_rv = sub.add_parser(
        "restore-verify",
        help="Restore encrypted backup into isolated DB and verify RLS, triggers & audit chain",
    )
    p_rv.add_argument("--archive", required=True, help="Path to .dump.enc file")
    p_rv.add_argument(
        "--target-db-url",
        default=None,
        help="Optional target DB URL; omit to spin up an isolated ephemeral cluster",
    )
    p_rv.add_argument("--passphrase-env", default="BACKUP_PASSPHRASE")

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        if args.command == "backup-dump":
            result = cmd_backup_dump(args)
        elif args.command == "decrypt-file":
            meta = decrypt_file(
                src_path=Path(args.input),
                dest_path=Path(args.output),
                passphrase=_get_passphrase(args),
            )
            result = {"ok": True, "meta": meta}
        elif args.command == "archive-wal":
            result = cmd_archive_wal(args)
        elif args.command == "restore-wal":
            result = cmd_restore_wal(args)
        elif args.command == "restore-verify":
            result = cmd_restore_verify(args)
        else:  # pragma: no cover
            parser.error(f"Unknown command: {args.command}")
            return 2
        print(json.dumps(result, indent=2, default=str))
        return 0
    except FileNotFoundError as exc:
        print(json.dumps({"ok": False, "error": str(exc)}), file=sys.stderr)
        return 1
    except (
        ValueError,
        RuntimeError,
        subprocess.SubprocessError,
        psycopg.Error,
        InvalidTag,
        json.JSONDecodeError,
        OSError,
    ) as exc:
        print(json.dumps({"ok": False, "error": str(exc)}), file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
