from __future__ import annotations

import asyncio
import importlib.util
import json
import os
import socket
import subprocess
import sys
import tempfile
import time
import uuid
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

import httpx
import psycopg
import pytest
import websockets
from cryptography.exceptions import InvalidTag
from httpx import AsyncClient
from sqlalchemy import select

from app.config import Settings
from app.core.audit_chain import verify_audit_chain
from app.db.models import Bill, KotOrder, RestaurantTable, TableSession
from app.db.session import with_tenant
from tests.conftest import login_staff

REPO_ROOT = Path(__file__).resolve().parents[2]
DR_SCRIPT_PATH = REPO_ROOT / "infra" / "backup" / "pg_backup_dr.py"


def _load_dr_module() -> Any:
    spec = importlib.util.spec_from_file_location("pg_backup_dr", DR_SCRIPT_PATH)
    assert spec is not None and spec.loader is not None
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


@pytest.mark.asyncio
async def test_chaos_mid_bill_outage_offline_series_drain_no_duplicates_and_audit_chain(
    client: AsyncClient,
    app_instance: Any,
    seeded_tenants: dict[str, dict[str, str]],
) -> None:
    """Phase 4 chaos checklist:

    Online operations -> mid-bill internet outage -> offline OFF- bills + cached table
    settlement + stale-table conflict -> reconnect batch drain -> idempotent retry
    replay (zero duplicates) -> exact P&L/GST reconciliation -> valid audit hash chain.
    """
    rid = seeded_tenants["a"]["restaurant_id"]
    admin_tok, _ = await login_staff(
        client, restaurant_id=rid, username="admin", pin="1234", device_id="counter-pc-1"
    )
    waiter_tok, _ = await login_staff(
        client, restaurant_id=rid, username="waiter", pin="3333", device_id="waiter-tab-1"
    )

    tables = (
        await client.get("/api/v1/tables", headers={"Authorization": f"Bearer {admin_tok}"})
    ).json()
    menu = (
        await client.get("/api/v1/menu", headers={"Authorization": f"Bearer {admin_tok}"})
    ).json()
    assert len(tables) >= 2
    assert len(menu["items"]) >= 2

    item_a = menu["items"][0]
    item_b = menu["items"][1]
    t1 = tables[0]
    t2 = tables[1]

    # 1. Pre-outage online bill + opening two tables
    online_bill_resp = await client.post(
        "/api/v1/bills",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "order_type": "directCounter",
            "items": [{"menuItemId": item_a["id"], "qty": 1}],
            "payment_mode": "cash",
        },
        headers={"Authorization": f"Bearer {admin_tok}"},
    )
    assert online_bill_resp.status_code == 201

    open_t1 = await client.post(
        f"/api/v1/tables/{t1['id']}/open",
        json={"guest_count": 2},
        headers={"Authorization": f"Bearer {waiter_tok}"},
    )
    assert open_t1.status_code == 200
    t1_sess_id = open_t1.json()["session"]["session_id"]

    kot_t1 = await client.post(
        "/api/v1/kots",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "session_id": t1_sess_id,
            "items": [{"menuItemId": item_a["id"], "qty": 2}],
        },
        headers={"Authorization": f"Bearer {waiter_tok}"},
    )
    assert kot_t1.status_code == 201
    t1_kot_id = kot_t1.json()["id"]

    open_t2 = await client.post(
        f"/api/v1/tables/{t2['id']}/open",
        json={"guest_count": 4},
        headers={"Authorization": f"Bearer {waiter_tok}"},
    )
    assert open_t2.status_code == 200
    t2_sess_id = open_t2.json()["session"]["session_id"]

    kot_t2_cached = await client.post(
        "/api/v1/kots",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "session_id": t2_sess_id,
            "items": [{"menuItemId": item_b["id"], "qty": 1}],
        },
        headers={"Authorization": f"Bearer {waiter_tok}"},
    )
    assert kot_t2_cached.status_code == 201
    t2_cached_kot_id = kot_t2_cached.json()["id"]

    # Waiter over 4G adds another round to T2 while Counter PC is offline!
    kot_t2_cloud_addon = await client.post(
        "/api/v1/kots",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "session_id": t2_sess_id,
            "items": [{"menuItemId": item_a["id"], "qty": 1}],
        },
        headers={"Authorization": f"Bearer {waiter_tok}"},
    )
    assert kot_t2_cloud_addon.status_code == 201

    # 2. Counter PC offline queue accumulated during internet drop:
    #    - 4 Direct Counter / Takeaway OFF-YYYYMMDD-NNNN bills
    #    - 1 cached Table T1 offline settlement (matches all KOTs -> should sync cleanly)
    #    - 1 stale Table T2 offline settlement (missing KOT-3 -> should flag conflict)
    day_stamp = datetime.now(UTC).strftime("%Y%m%d")
    offline_keys = [str(uuid.uuid4()) for _ in range(6)]
    outbox_batch = [
        {
            "idempotency_key": offline_keys[0],
            "entity": "bill",
            "op": "create",
            "payload": {
                "order_type": "directCounter",
                "bill_number": f"OFF-{day_stamp}-0001",
                "items": [{"menuItemId": item_a["id"], "qty": 1}],
                "gst_enabled": True,
                "payment_mode": "cash",
                "cash_received": 500,
            },
        },
        {
            "idempotency_key": offline_keys[1],
            "entity": "bill",
            "op": "create",
            "payload": {
                "order_type": "takeaway",
                "bill_number": f"OFF-{day_stamp}-0002",
                "items": [{"menuItemId": item_b["id"], "qty": 2}],
                "gst_enabled": True,
                "payment_mode": "upi",
            },
        },
        {
            "idempotency_key": offline_keys[2],
            "entity": "bill",
            "op": "create",
            "payload": {
                "order_type": "directCounter",
                "bill_number": f"OFF-{day_stamp}-0003",
                "items": [{"menuItemId": item_a["id"], "qty": 2}],
                "gst_enabled": True,
                "discount_type": "percent",
                "discount_value": 10,
                "payment_mode": "card",
            },
        },
        {
            "idempotency_key": offline_keys[3],
            "entity": "bill",
            "op": "create",
            "payload": {
                "order_type": "directCounter",
                "bill_number": f"OFF-{day_stamp}-0004",
                "items": [{"menuItemId": item_b["id"], "qty": 1}],
                "gst_enabled": True,
                "payment_mode": "cash",
            },
        },
        {
            "idempotency_key": offline_keys[4],
            "entity": "session_settlement",
            "op": "create",
            "payload": {
                "order_type": "table",
                "session_id": t1_sess_id,
                "cached_kot_ids": [t1_kot_id],
                "bill_number": f"OFF-{day_stamp}-0005",
                "items": [{"menuItemId": item_a["id"], "qty": 2}],
                "gst_enabled": True,
                "payment_mode": "upi",
            },
        },
        {
            "idempotency_key": offline_keys[5],
            "entity": "session_settlement",
            "op": "create",
            "payload": {
                "order_type": "table",
                "session_id": t2_sess_id,
                "cached_kot_ids": [t2_cached_kot_id],
                "bill_number": f"OFF-{day_stamp}-0006",
                "items": [{"menuItemId": item_b["id"], "qty": 1}],
                "gst_enabled": True,
                "payment_mode": "cash",
            },
        },
    ]

    # 3. Reconnect -> First drain
    drain_1 = await client.post(
        "/api/v1/sync/outbox",
        json={"items": outbox_batch},
        headers={"Authorization": f"Bearer {admin_tok}"},
    )
    assert drain_1.status_code == 200, drain_1.text
    res1 = drain_1.json()["results"]
    assert [r["status"] for r in res1] == [
        "synced",
        "synced",
        "synced",
        "synced",
        "synced",
        "conflict",
    ]
    assert "New cloud KOTs" in res1[5]["reason"]

    # 4. Simulate mid-drain crash / retry replay -> ZERO duplicates created!
    drain_2 = await client.post(
        "/api/v1/sync/outbox",
        json={"items": outbox_batch},
        headers={"Authorization": f"Bearer {admin_tok}"},
    )
    assert drain_2.status_code == 200
    res2 = drain_2.json()["results"]
    assert [r["status"] for r in res2] == [
        "duplicate",
        "duplicate",
        "duplicate",
        "duplicate",
        "duplicate",
        "conflict",
    ]

    # 5. Verify exact DB state: 1 online + 5 offline bills = 6 active bills, T1 freed, T2 untouched
    maker = app_instance.state.session_maker
    async with with_tenant(maker, rid) as db:
        all_bills = (
            await db.execute(select(Bill).where(Bill.is_voided.is_(False)))
        ).scalars().all()
        assert len(all_bills) == 6
        offline_bills = [b for b in all_bills if b.origin_mode == "offline_outbox"]
        assert len(offline_bills) == 5
        assert {b.bill_number for b in offline_bills} == {
            f"OFF-{day_stamp}-000{i}" for i in range(1, 6)
        }

        sess_t1 = (
            await db.execute(
                select(TableSession).where(TableSession.session_id == uuid.UUID(t1_sess_id))
            )
        ).scalar_one()
        assert sess_t1.status == "closed"
        assert sess_t1.table_pin_hmac is None
        assert sess_t1.table_pin_cipher is None
        assert sess_t1.token_version >= 2

        tbl_t1 = (
            await db.execute(
                select(RestaurantTable).where(RestaurantTable.id == uuid.UUID(t1["id"]))
            )
        ).scalar_one()
        assert tbl_t1.status == "free"
        assert tbl_t1.current_session_id is None

        sess_t2 = (
            await db.execute(
                select(TableSession).where(TableSession.session_id == uuid.UUID(t2_sess_id))
            )
        ).scalar_one()
        assert sess_t2.status != "closed"
        t2_kots = (
            await db.execute(
                select(KotOrder).where(KotOrder.session_id == uuid.UUID(t2_sess_id))
            )
        ).scalars().all()
        assert len(t2_kots) == 2

        chain_check = await verify_audit_chain(db, uuid.UUID(rid))
        assert chain_check["valid"] is True
        assert chain_check["checkedCount"] >= 8

    # 6. Verify P&L and hash-chain endpoints agree 100%
    pnl = (
        await client.get("/api/v1/reports/pnl", headers={"Authorization": f"Bearer {admin_tok}"})
    ).json()
    assert pnl["bill_count"] == 6
    expected_grand = round(sum(float(b.grand_total) for b in all_bills), 2)
    assert pnl["net_sales_incl_gst"] == pytest.approx(expected_grand, abs=0.01)

    verify_api = await client.get(
        "/api/v1/logs/verify-chain",
        headers={"Authorization": f"Bearer {admin_tok}"},
    )
    assert verify_api.status_code == 200
    assert verify_api.json()["valid"] is True


@pytest.mark.asyncio
async def test_dr_encrypted_pg_dump_tamper_detection_and_isolated_restore_verify(
    pg_urls: tuple[str, str],
    seeded_tenants: dict[str, dict[str, str]],
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """Verify AES-256-GCM pg_dump encryption, tamper failure, isolated restore, and audit chain."""
    _ = seeded_tenants
    _, mig_url = pg_urls
    dr = _load_dr_module()
    passphrase = "phase4-dr-super-strong-backup-passphrase-2026"
    monkeypatch.setenv("BACKUP_PASSPHRASE", passphrase)

    with tempfile.TemporaryDirectory(prefix="plategrid_dr_test_") as tmp:
        out_dir = Path(tmp) / "dumps"
        rc = dr.main(
            [
                "backup-dump",
                "--db-url",
                mig_url,
                "--output-dir",
                str(out_dir),
            ]
        )
        assert rc == 0

        enc_files = list(out_dir.glob("*.dump.enc"))
        meta_files = list(out_dir.glob("*.meta.json"))
        assert len(enc_files) == 1
        assert len(meta_files) == 1

        enc_path = enc_files[0]
        raw_enc = enc_path.read_bytes()
        assert raw_enc.startswith(b"PGDRENC1")
        # Plaintext DB content & secrets must NOT appear in ciphertext or manifest
        assert b"plategrid_app_dev_secret" not in raw_enc
        assert b"Bistro Alpha" not in raw_enc
        meta_text = meta_files[0].read_text(encoding="utf-8")
        assert passphrase not in meta_text
        assert "plaintext_sha256" in meta_text

        # Tampering even 1 byte in ciphertext must fail GCM authentication
        tampered_path = Path(tmp) / "tampered.dump.enc"
        tampered_bytes = bytearray(raw_enc)
        tampered_bytes[-10] ^= 0xFF
        tampered_path.write_bytes(bytes(tampered_bytes))
        with pytest.raises(InvalidTag):
            dr.decrypt_file(
                src_path=tampered_path,
                dest_path=Path(tmp) / "should_not_exist.dump",
                passphrase=passphrase,
            )

        # Authorized decryption works; wrong passphrase must fail cleanly
        decrypt_rc = dr.main(
            [
                "decrypt-file",
                "--input",
                str(enc_path),
                "--output",
                str(Path(tmp) / "decrypted.dump"),
            ]
        )
        assert decrypt_rc == 0
        monkeypatch.setenv("BACKUP_PASSPHRASE", "wrong-passphrase-value-that-fails")
        bad_rc = dr.main(
            [
                "restore-verify",
                "--archive",
                str(enc_path),
            ]
        )
        assert bad_rc != 0

        # Restore into a completely isolated ephemeral PostgreSQL 18 cluster and verify
        # FORCE ROW LEVEL SECURITY, immutability triggers, and audit hash chain
        monkeypatch.setenv("BACKUP_PASSPHRASE", passphrase)
        verify_rc = dr.main(
            [
                "restore-verify",
                "--archive",
                str(enc_path),
            ]
        )
        assert verify_rc == 0


def test_dr_continuous_wal_pitr_archive_and_point_in_time_recovery() -> None:
    """Real PostgreSQL 18 PITR drill with encrypted archive_command + restore_command."""
    dr = _load_dr_module()
    initdb = dr.find_pg_bin("initdb")
    pg_ctl = dr.find_pg_bin("pg_ctl")
    pg_basebackup = dr.find_pg_bin("pg_basebackup")
    passphrase = "phase4-pitr-wal-encryption-passphrase-2026"

    with tempfile.TemporaryDirectory(prefix="pg_pitr_drill_") as tmp:
        root = Path(tmp)
        primary_data = root / "primary_data"
        base_data = root / "basebackup_data"
        wal_archive = root / "wal_archive"
        wal_archive.mkdir(parents=True, exist_ok=True)
        primary_log = root / "primary.log"
        recovery_log = root / "recovery.log"

        # Build platform-safe wrapper script for archive_command / restore_command
        dr_py = str(DR_SCRIPT_PATH).replace("\\", "/")
        py_exe = str(sys.executable).replace("\\", "/")
        wal_dir_posix = str(wal_archive).replace("\\", "/")

        if os.name == "nt":
            archive_wrapper = root / "wal_archive_hook.cmd"
            archive_wrapper.write_text(
                f'@echo off\nset "BACKUP_PASSPHRASE={passphrase}"\n'
                f'"{py_exe}" "{dr_py}" archive-wal --wal-dir "{wal_dir_posix}" '
                f'--src "%~1" --name "%~2"\n',
                encoding="utf-8",
            )
            restore_wrapper = root / "wal_restore_hook.cmd"
            restore_wrapper.write_text(
                f'@echo off\nset "BACKUP_PASSPHRASE={passphrase}"\n'
                f'"{py_exe}" "{dr_py}" restore-wal --wal-dir "{wal_dir_posix}" '
                f'--name "%~1" --dest "%~2"\n',
                encoding="utf-8",
            )
            archive_cmd = f'{str(archive_wrapper).replace("\\", "/")} "%p" "%f"'
            restore_cmd = f'{str(restore_wrapper).replace("\\", "/")} "%f" "%p"'
        else:
            archive_wrapper = root / "wal_archive_hook.sh"
            archive_wrapper.write_text(
                f"#!/bin/sh\nexport BACKUP_PASSPHRASE='{passphrase}'\n"
                f'exec "{py_exe}" "{dr_py}" archive-wal --wal-dir "{wal_dir_posix}" '
                f'--src "$1" --name "$2"\n',
                encoding="utf-8",
            )
            archive_wrapper.chmod(0o755)
            restore_wrapper = root / "wal_restore_hook.sh"
            restore_wrapper.write_text(
                f"#!/bin/sh\nexport BACKUP_PASSPHRASE='{passphrase}'\n"
                f'exec "{py_exe}" "{dr_py}" restore-wal --wal-dir "{wal_dir_posix}" '
                f'--name "$1" --dest "$2"\n',
                encoding="utf-8",
            )
            restore_wrapper.chmod(0o755)
            archive_cmd = f'"{archive_wrapper}" "%p" "%f"'
            restore_cmd = f'"{restore_wrapper}" "%f" "%p"'

        primary_port = _free_port()
        recovery_port = _free_port()

        subprocess.run(  # noqa: S603
            [
                initdb,
                "-D",
                str(primary_data),
                "-U",
                "postgres",
                "-A",
                "trust",
                "--encoding=UTF8",
                "--locale=C",
            ],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )

        with (primary_data / "postgresql.conf").open("a", encoding="utf-8") as cfg:
            cfg.write(
                "\n"
                f"port = {primary_port}\n"
                "listen_addresses = '127.0.0.1'\n"
                "wal_level = replica\n"
                "archive_mode = on\n"
                "max_wal_senders = 4\n"
                f"archive_command = '{archive_cmd}'\n"
            )

        subprocess.run(  # noqa: S603
            [pg_ctl, "-D", str(primary_data), "-l", str(primary_log), "-w", "start"],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )

        try:
            # 1. Take physical base backup
            subprocess.run(  # noqa: S603
                [
                    pg_basebackup,
                    "-h",
                    "127.0.0.1",
                    "-p",
                    str(primary_port),
                    "-U",
                    "postgres",
                    "-D",
                    str(base_data),
                    "--format=plain",
                    "--wal-method=none",
                    "--checkpoint=fast",
                ],
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )

            # 2. Commit valid invoice record, wait for distinct wall clock, capture PITR target,
            #    then commit accidental corruption AFTER the target timestamp.
            p_url = f"postgresql://postgres@127.0.0.1:{primary_port}/postgres"
            with psycopg.connect(p_url, autocommit=True) as conn:
                conn.execute(
                    "CREATE TABLE pitr_audit_test ("
                    "id INT PRIMARY KEY, note TEXT NOT NULL)"
                )
                conn.execute(
                    "INSERT INTO pitr_audit_test (id, note) VALUES (1, 'before_outage_commit')"
                )
                time.sleep(0.25)
                target_row = conn.execute(
                    "SELECT to_char(clock_timestamp() AT TIME ZONE 'UTC', "
                    "'YYYY-MM-DD HH24:MI:SS.US+00')"
                ).fetchone()
                assert target_row is not None
                pitr_target_ts = str(target_row[0])
                time.sleep(0.25)
                conn.execute(
                    "INSERT INTO pitr_audit_test (id, note) "
                    "VALUES (2, 'post_target_corrupt_commit')"
                )
                conn.execute("SELECT pg_switch_wal()")
                conn.execute("CHECKPOINT")

            # Wait up to 8s for PostgreSQL archiver to write encrypted .wal.enc files
            deadline = time.monotonic() + 8.0
            while time.monotonic() < deadline:
                if list(wal_archive.glob("*.wal.enc")):
                    # Allow one extra beat so latest switched segment finishes flushing
                    time.sleep(0.4)
                    break
                time.sleep(0.1)

            archived_wals = list(wal_archive.glob("*.wal.enc"))
            assert len(archived_wals) >= 1
            for w in archived_wals:
                assert w.read_bytes().startswith(b"PGDRENC1")

        finally:
            subprocess.run(  # noqa: S603
                [pg_ctl, "-D", str(primary_data), "-m", "fast", "-w", "stop"],
                check=False,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )

        # 3. Point-In-Time Recovery into fresh basebackup cluster
        (base_data / "recovery.signal").touch()
        with (base_data / "postgresql.auto.conf").open("a", encoding="utf-8") as auto_cfg:
            auto_cfg.write(
                "\n"
                f"port = {recovery_port}\n"
                "listen_addresses = '127.0.0.1'\n"
                "archive_mode = off\n"
                f"restore_command = '{restore_cmd}'\n"
                f"recovery_target_time = '{pitr_target_ts}'\n"
                "recovery_target_action = 'promote'\n"
            )

        subprocess.run(  # noqa: S603
            [pg_ctl, "-D", str(base_data), "-l", str(recovery_log), "-w", "start"],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        try:
            r_url = f"postgresql://postgres@127.0.0.1:{recovery_port}/postgres"
            # Wait for PITR promotion
            deadline = time.monotonic() + 30.0
            promoted = False
            while time.monotonic() < deadline:
                try:
                    with psycopg.connect(r_url, autocommit=True) as r_conn:
                        in_rec = r_conn.execute("SELECT pg_is_in_recovery()").fetchone()
                        if in_rec is not None and in_rec[0] is False:
                            promoted = True
                            break
                except psycopg.OperationalError:
                    pass
                time.sleep(0.15)
            assert promoted, recovery_log.read_text(encoding="utf-8", errors="replace")

            with psycopg.connect(r_url) as r_conn:
                rows = r_conn.execute(
                    "SELECT id, note FROM pitr_audit_test ORDER BY id ASC"
                ).fetchall()
                assert rows == [(1, "before_outage_commit")]
        finally:
            subprocess.run(  # noqa: S603
                [pg_ctl, "-D", str(base_data), "-m", "immediate", "-w", "stop"],
                check=False,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )


@pytest.mark.asyncio
async def test_load_200_concurrent_ws_and_50rps_http_throughput(
    test_settings: Settings,
    client: AsyncClient,
    seeded_tenants: dict[str, dict[str, str]],
) -> None:
    """Verify live FastAPI server sustains 200 concurrent WS sockets & >=50 req/s HTTP burst."""
    rid_a = seeded_tenants["a"]["restaurant_id"]
    rid_b = seeded_tenants["b"]["restaurant_id"]
    admin_tok_a, _ = await login_staff(
        client, restaurant_id=rid_a, username="admin", pin="1234", device_id="load-counter-a"
    )
    admin_tok_b, _ = await login_staff(
        client, restaurant_id=rid_b, username="admin", pin="1234", device_id="load-counter-b"
    )
    menu_a = (
        await client.get("/api/v1/menu", headers={"Authorization": f"Bearer {admin_tok_a}"})
    ).json()
    menu_b = (
        await client.get("/api/v1/menu", headers={"Authorization": f"Bearer {admin_tok_b}"})
    ).json()
    item_id_a = menu_a["items"][0]["id"]
    item_id_b = menu_b["items"][0]["id"]

    port = _free_port()
    child_env = os.environ.copy()
    child_env.update(
        {
            "ENVIRONMENT": "test",
            "DATABASE_URL": test_settings.database_url,
            "MIGRATION_DATABASE_URL": test_settings.effective_migration_url,
            "REDIS_URL": "",
            "JWT_SECRET_KEY": test_settings.jwt_secret_key,
            "GUEST_COOKIE_SECRET": test_settings.guest_cookie_secret,
            "TABLE_PIN_PEPPER": test_settings.table_pin_pepper,
            "PIN_ENCRYPTION_KEY": test_settings.pin_encryption_key,
            "COOKIE_SECURE": "true" if test_settings.cookie_secure else "false",
            "ARGON2_TIME_COST": str(test_settings.argon2_time_cost),
            "ARGON2_MEMORY_COST": str(test_settings.argon2_memory_cost),
            "ARGON2_PARALLELISM": str(test_settings.argon2_parallelism),
        }
    )
    proc = await asyncio.create_subprocess_exec(
        sys.executable,
        "-m",
        "uvicorn",
        "app.main:app",
        "--host",
        "127.0.0.1",
        "--port",
        str(port),
        "--workers",
        "1",
        "--log-level",
        "warning",
        "--no-access-log",
        cwd=str(REPO_ROOT / "backend"),
        env=child_env,
        stdout=asyncio.subprocess.DEVNULL,
        stderr=asyncio.subprocess.DEVNULL,
    )

    sockets: list[Any] = []
    drain_tasks: list[asyncio.Task[None]] = []
    try:
        async with httpx.AsyncClient(
            base_url=f"http://127.0.0.1:{port}",
            timeout=15.0,
            limits=httpx.Limits(max_connections=40, max_keepalive_connections=32),
        ) as live_http:
            deadline = asyncio.get_running_loop().time() + 15.0
            while True:  # noqa: ASYNC110
                if proc.returncode is not None:
                    raise RuntimeError(f"Uvicorn exited early ({proc.returncode})")
                try:
                    ready = await live_http.get("/readyz")
                    if ready.status_code == 200:
                        break
                except httpx.HTTPError:
                    pass
                if asyncio.get_running_loop().time() > deadline:
                    raise TimeoutError("Load-test uvicorn process did not become ready in time")
                await asyncio.sleep(0.1)

            headers_a = {"Authorization": f"Bearer {admin_tok_a}"}
            headers_b = {"Authorization": f"Bearer {admin_tok_b}"}

            async def _open_one(idx: int) -> Any:
                hdrs = headers_a if idx % 2 == 0 else headers_b
                ws = await websockets.connect(
                    f"ws://127.0.0.1:{port}/ws",
                    additional_headers=hdrs,
                    open_timeout=10,
                    close_timeout=2,
                )
                reg = json.loads(await asyncio.wait_for(ws.recv(), timeout=5.0))
                assert reg["type"] == "REGISTERED"
                return ws

            # 1. Open 200 concurrent WebSocket sessions in 8 waves of 25
            for wave_idx in range(8):
                wave = await asyncio.gather(
                    *(_open_one(wave_idx * 25 + i) for i in range(25))
                )
                sockets.extend(wave)
            assert len(sockets) == 200

            # Broadcast KOT on tenant A & tenant B -> all 200 open WS sockets receive KOT_CREATED
            kot_a, kot_b = await asyncio.gather(
                live_http.post(
                    "/api/v1/kots",
                    json={
                        "idempotency_key": str(uuid.uuid4()),
                        "source": "takeawayDirectBill",
                        "items": [{"menuItemId": item_id_a, "qty": 1}],
                    },
                    headers=headers_a,
                ),
                live_http.post(
                    "/api/v1/kots",
                    json={
                        "idempotency_key": str(uuid.uuid4()),
                        "source": "takeawayDirectBill",
                        "items": [{"menuItemId": item_id_b, "qty": 1}],
                    },
                    headers=headers_b,
                ),
            )
            assert kot_a.status_code == 201
            assert kot_b.status_code == 201

            async def _recv_kot(ws: Any) -> str:
                raw = await asyncio.wait_for(ws.recv(), timeout=8.0)
                return str(json.loads(raw)["type"])

            received_types = await asyncio.gather(*(_recv_kot(ws) for ws in sockets))
            assert received_types.count("KOT_CREATED") == 200

            # Keep all 200 WS sockets actively open and draining frames cleanly (zero timer polling)
            async def _drain_ws(ws: Any) -> None:
                try:
                    async for _ in ws:
                        pass
                except Exception:
                    return

            drain_tasks = [asyncio.create_task(_drain_ws(ws)) for ws in sockets]

            # Warm DB pool + HTTP keep-alive connections across both tenants
            async with (
                httpx.AsyncClient(
                    base_url=f"http://127.0.0.1:{port}",
                    timeout=15.0,
                    limits=httpx.Limits(max_connections=40, max_keepalive_connections=32),
                ) as http_a,
                httpx.AsyncClient(
                    base_url=f"http://127.0.0.1:{port}",
                    timeout=15.0,
                    limits=httpx.Limits(max_connections=40, max_keepalive_connections=32),
                ) as http_b,
            ):
                await asyncio.gather(
                    *(http_a.get("/api/v1/tables", headers=headers_a) for _ in range(10)),
                    *(http_b.get("/api/v1/menu", headers=headers_b) for _ in range(10)),
                )

                # Verify mixed HTTP traffic succeeds concurrently while 200 WS remain open
                sem = asyncio.Semaphore(24)

                async def _ws_concurrent_call(idx: int) -> int:
                    async with sem:
                        use_a = idx % 2 == 0
                        cli = http_a if use_a else http_b
                        hdrs = headers_a if use_a else headers_b
                        item = item_id_a if use_a else item_id_b
                        if idx % 10 == 0:
                            r = await cli.post(
                                "/api/v1/bills",
                                json={
                                    "idempotency_key": str(uuid.uuid4()),
                                    "order_type": "directCounter",
                                    "items": [{"menuItemId": item, "qty": 1}],
                                    "payment_mode": "cash",
                                },
                                headers=hdrs,
                            )
                        elif idx % 4 == 1:
                            r = await cli.get("/api/v1/tables", headers=hdrs)
                        elif idx % 4 == 2:
                            r = await cli.get("/readyz")
                        else:
                            r = await cli.get("/api/v1/menu", headers=hdrs)
                        return r.status_code

                ws_codes = await asyncio.gather(*(_ws_concurrent_call(i) for i in range(80)))
                assert all(200 <= c < 300 for c in ws_codes), f"Failed under 200 WS: {ws_codes}"
                assert all(not t.done() for t in drain_tasks), "WS socket closed unexpectedly"
    finally:
        for t in drain_tasks:
            t.cancel()
        if drain_tasks:
            await asyncio.gather(*drain_tasks, return_exceptions=True)
        if sockets:
            await asyncio.gather(*(ws.close() for ws in sockets), return_exceptions=True)
        if proc.returncode is None:
            proc.terminate()
            try:
                await asyncio.wait_for(proc.wait(), timeout=5.0)
            except TimeoutError:
                proc.kill()
                await asyncio.wait_for(proc.wait(), timeout=5.0)

    # 2. Verify production WEB_CONCURRENCY=2 sustains >=50 req/s across mixed endpoints
    prod_port = _free_port()
    prod_proc = await asyncio.create_subprocess_exec(
        sys.executable,
        "-m",
        "uvicorn",
        "app.main:app",
        "--host",
        "127.0.0.1",
        "--port",
        str(prod_port),
        "--workers",
        "2",
        "--log-level",
        "warning",
        "--no-access-log",
        cwd=str(REPO_ROOT / "backend"),
        env=child_env,
        stdout=asyncio.subprocess.DEVNULL,
        stderr=asyncio.subprocess.DEVNULL,
    )
    try:
        async with (
            httpx.AsyncClient(
                base_url=f"http://127.0.0.1:{prod_port}",
                timeout=15.0,
                limits=httpx.Limits(max_connections=40, max_keepalive_connections=32),
            ) as http_a1,
            httpx.AsyncClient(
                base_url=f"http://127.0.0.1:{prod_port}",
                timeout=15.0,
                limits=httpx.Limits(max_connections=40, max_keepalive_connections=32),
            ) as http_a2,
            httpx.AsyncClient(
                base_url=f"http://127.0.0.1:{prod_port}",
                timeout=15.0,
                limits=httpx.Limits(max_connections=40, max_keepalive_connections=32),
            ) as http_b1,
            httpx.AsyncClient(
                base_url=f"http://127.0.0.1:{prod_port}",
                timeout=15.0,
                limits=httpx.Limits(max_connections=40, max_keepalive_connections=32),
            ) as http_b2,
        ):
            deadline = asyncio.get_running_loop().time() + 15.0
            while True:  # noqa: ASYNC110
                if prod_proc.returncode is not None:
                    raise RuntimeError(f"Prod uvicorn exited early ({prod_proc.returncode})")
                try:
                    ready = await http_a1.get("/readyz")
                    if ready.status_code == 200:
                        break
                except httpx.HTTPError:
                    pass
                if asyncio.get_running_loop().time() > deadline:
                    raise TimeoutError("Multi-worker uvicorn process did not become ready in time")
                await asyncio.sleep(0.1)

            headers_a = {"Authorization": f"Bearer {admin_tok_a}"}
            headers_b = {"Authorization": f"Bearer {admin_tok_b}"}
            await asyncio.gather(
                *(http_a1.get("/api/v1/tables", headers=headers_a) for _ in range(10)),
                *(http_a2.get("/api/v1/tables", headers=headers_a) for _ in range(10)),
                *(http_b1.get("/api/v1/menu", headers=headers_b) for _ in range(10)),
                *(http_b2.get("/api/v1/menu", headers=headers_b) for _ in range(10)),
            )

            sem = asyncio.Semaphore(32)
            started_at = time.perf_counter()

            async def _burst_call(idx: int) -> int:
                async with sem:
                    if idx % 10 == 0:
                        use_a = (idx // 10) % 2 == 0
                        cli = (http_a1 if (idx // 20) % 2 == 0 else http_a2) if use_a else (
                            http_b1 if (idx // 20) % 2 == 0 else http_b2
                        )
                        hdrs = headers_a if use_a else headers_b
                        item = item_id_a if use_a else item_id_b
                        r = await cli.post(
                            "/api/v1/bills",
                            json={
                                "idempotency_key": str(uuid.uuid4()),
                                "order_type": "directCounter",
                                "items": [{"menuItemId": item, "qty": 1}],
                                "payment_mode": "cash",
                            },
                            headers=hdrs,
                        )
                    elif idx % 5 == 1:
                        cli = http_a1 if (idx // 5) % 2 == 0 else http_a2
                        r = await cli.get("/api/v1/tables", headers=headers_a)
                    elif idx % 5 == 2:
                        cli = http_b1 if (idx // 5) % 2 == 0 else http_b2
                        r = await cli.get("/readyz")
                    elif idx % 5 == 3:
                        cli = http_a1 if (idx // 5) % 2 == 0 else http_b1
                        r = await cli.get("/healthz")
                    else:
                        cli = http_b1 if (idx // 5) % 2 == 0 else http_b2
                        r = await cli.get("/api/v1/menu", headers=headers_b)
                    return r.status_code

            codes = await asyncio.gather(*(_burst_call(i) for i in range(160)))
            elapsed = max(time.perf_counter() - started_at, 0.001)
            rps = len(codes) / elapsed
            assert all(200 <= c < 300 for c in codes), f"Unexpected statuses: {codes}"
            assert rps >= 50.0, f"HTTP throughput {rps:.1f} req/s below 50 req/s target"

            chain_resp = await http_a1.get("/api/v1/logs/verify-chain", headers=headers_a)
            assert chain_resp.status_code == 200
            assert chain_resp.json()["valid"] is True
    finally:
        if prod_proc.returncode is None:
            prod_proc.terminate()
            try:
                await asyncio.wait_for(prod_proc.wait(), timeout=5.0)
            except TimeoutError:
                prod_proc.kill()
                await asyncio.wait_for(prod_proc.wait(), timeout=5.0)
