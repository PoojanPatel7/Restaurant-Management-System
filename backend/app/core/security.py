from __future__ import annotations

import asyncio
import base64
import hashlib
import hmac
import os
import secrets
import uuid
from datetime import UTC, datetime, timedelta
from typing import Any
from weakref import WeakKeyDictionary

import jwt
from argon2 import PasswordHasher, Type
from argon2.exceptions import InvalidHashError, VerificationError
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF

from app.config import Settings, get_settings

WEAK_TABLE_PINS: frozenset[str] = frozenset(
    {f"{d}" * 4 for d in range(10)}
    | {
        "1234",
        "4321",
        "0123",
        "3210",
        "2345",
        "5432",
        "3456",
        "6543",
        "4567",
        "7654",
        "5678",
        "8765",
        "6789",
        "9876",
        "2580",
        "0852",
    }
)


def default_permissions_for_role(role: str) -> dict[str, Any]:
    if role == "admin":
        return {
            "canMakeDirectBill": True,
            "canApplyDiscount": True,
            "maxDiscountPercent": 100.0,
            "canVoidItem": True,
            "canEditMenu": True,
            "canManageTables": True,
            "canVerifyCustomerSession": True,
            "canCloseSession": True,
            "canAccessReports": True,
            "canManageLanAndBackups": True,
            "canManageAccounts": True,
        }
    if role == "manager":
        return {
            "canMakeDirectBill": True,
            "canApplyDiscount": True,
            "maxDiscountPercent": 25.0,
            "canVoidItem": True,
            "canEditMenu": True,
            "canManageTables": True,
            "canVerifyCustomerSession": True,
            "canCloseSession": True,
            "canAccessReports": True,
            "canManageLanAndBackups": True,
            "canManageAccounts": False,
        }
    if role == "cashier":
        return {
            "canMakeDirectBill": True,
            "canApplyDiscount": True,
            "maxDiscountPercent": 10.0,
            "canVoidItem": False,
            "canEditMenu": False,
            "canManageTables": False,
            "canVerifyCustomerSession": True,
            "canCloseSession": True,
            "canAccessReports": False,
            "canManageLanAndBackups": False,
            "canManageAccounts": False,
        }
    if role == "waiter":
        return {
            "canMakeDirectBill": False,
            "canApplyDiscount": False,
            "maxDiscountPercent": 0.0,
            "canVoidItem": False,
            "canEditMenu": False,
            "canManageTables": False,
            "canVerifyCustomerSession": True,
            "canCloseSession": False,
            "canAccessReports": False,
            "canManageLanAndBackups": False,
            "canManageAccounts": False,
        }
    return {
        "canMakeDirectBill": False,
        "canApplyDiscount": False,
        "maxDiscountPercent": 0.0,
        "canVoidItem": False,
        "canEditMenu": False,
        "canManageTables": False,
        "canVerifyCustomerSession": False,
        "canCloseSession": False,
        "canAccessReports": False,
        "canManageLanAndBackups": False,
        "canManageAccounts": False,
    }


def _get_password_hasher(settings: Settings | None = None) -> PasswordHasher:
    cfg = settings or get_settings()
    return PasswordHasher(
        time_cost=cfg.argon2_time_cost,
        memory_cost=cfg.argon2_memory_cost,
        parallelism=cfg.argon2_parallelism,
        hash_len=32,
        salt_len=16,
        type=Type.ID,
    )


_argon2_semaphores_by_loop: WeakKeyDictionary[asyncio.AbstractEventLoop, asyncio.Semaphore] = (
    WeakKeyDictionary()
)
_DUMMY_TIMING_HASH: str | None = None


def _get_argon2_semaphore() -> asyncio.Semaphore:
    loop = asyncio.get_running_loop()
    sem = _argon2_semaphores_by_loop.get(loop)
    if sem is None:
        sem = asyncio.Semaphore(2)
        _argon2_semaphores_by_loop[loop] = sem
    return sem


def hash_secret(plain: str, settings: Settings | None = None) -> str:
    return _get_password_hasher(settings).hash(plain)


def verify_secret(plain: str, hashed: str, settings: Settings | None = None) -> bool:
    if not plain or not hashed:
        return False
    try:
        return _get_password_hasher(settings).verify(hashed, plain)
    except (VerificationError, InvalidHashError):
        return False


async def hash_secret_async(plain: str, settings: Settings | None = None) -> str:
    async with _get_argon2_semaphore():
        return await asyncio.to_thread(hash_secret, plain, settings)


async def verify_secret_async(
    plain: str, hashed: str, settings: Settings | None = None
) -> bool:
    if not plain or not hashed:
        return False
    async with _get_argon2_semaphore():
        return await asyncio.to_thread(verify_secret, plain, hashed, settings)


async def verify_dummy_secret_async(
    plain: str, settings: Settings | None = None
) -> None:
    """Run constant-work Argon2id verification against a cached dummy hash."""
    global _DUMMY_TIMING_HASH
    if _DUMMY_TIMING_HASH is None:
        _DUMMY_TIMING_HASH = await hash_secret_async("timing-guard-placeholder", settings)
    await verify_secret_async(plain or "x", _DUMMY_TIMING_HASH, settings)


def generate_secret_key(byte_length: int = 32) -> str:
    return base64.urlsafe_b64encode(secrets.token_bytes(byte_length)).decode("ascii").rstrip("=")


def hmac_sha256_b64url(secret: str, message: str, truncate_bytes: int | None = None) -> str:
    digest = hmac.new(
        secret.encode("utf-8"),
        message.encode("utf-8"),
        hashlib.sha256,
    ).digest()
    if truncate_bytes is not None and 0 < truncate_bytes < len(digest):
        digest = digest[:truncate_bytes]
    return base64.urlsafe_b64encode(digest).decode("ascii").rstrip("=")


def hmac_sha256_hex(secret: str, message: str) -> str:
    return hmac.new(
        secret.encode("utf-8"),
        message.encode("utf-8"),
        hashlib.sha256,
    ).hexdigest()


def sign_table_qr(secret: str, table_id: uuid.UUID | str, key_version: int) -> str:
    normalized_id = str(table_id).strip().lower()
    return hmac_sha256_b64url(
        secret,
        f"pg-table-qr::v{key_version}::{normalized_id}",
        truncate_bytes=16,
    )


def verify_table_qr(
    secret: str, table_id: uuid.UUID | str, key_version: int, signature: str
) -> bool:
    if not secret.strip() or not str(table_id).strip() or not signature.strip():
        return False
    expected = sign_table_qr(secret, table_id, key_version)
    return hmac.compare_digest(expected, signature.strip())


def compute_session_pin_hmac(
    pepper: str,
    restaurant_id: uuid.UUID | str,
    session_id: uuid.UUID | str,
    pin: str,
) -> str:
    return hmac_sha256_hex(pepper, f"{str(restaurant_id).lower()}:{str(session_id).lower()}:{pin}")


def compute_table_pin_hmac(
    pepper: str,
    restaurant_id: uuid.UUID | str,
    table_id: uuid.UUID | str,
    pin: str,
) -> str:
    return hmac_sha256_hex(
        pepper, f"tbl:{str(restaurant_id).lower()}:{str(table_id).lower()}:{pin}"
    )


def verify_session_pin(
    pepper: str,
    restaurant_id: uuid.UUID | str,
    session_id: uuid.UUID | str,
    pin: str,
    expected_hmac: str | None,
) -> bool:
    if not expected_hmac or len(pin) != 4 or not pin.isdigit():
        return False
    actual = compute_session_pin_hmac(pepper, restaurant_id, session_id, pin)
    return hmac.compare_digest(actual, expected_hmac)


def generate_table_pin(
    *,
    pepper: str,
    restaurant_id: uuid.UUID | str,
    table_id: uuid.UUID | str,
    session_id: uuid.UUID | str,
    forbidden_table_hmacs: set[str] | None = None,
    forbidden_session_hmacs: set[str] | None = None,
) -> tuple[str, str, str]:
    """Generate a CSPRNG 4-digit table PIN rejecting weak sequences and recent table PINs."""
    tbl_forbidden = {h for h in (forbidden_table_hmacs or set()) if h}
    ses_forbidden = {h for h in (forbidden_session_hmacs or set()) if h}

    for _ in range(256):
        candidate = f"{secrets.randbelow(10000):04d}"
        if candidate in WEAK_TABLE_PINS:
            continue
        tbl_hmac = compute_table_pin_hmac(pepper, restaurant_id, table_id, candidate)
        if tbl_hmac in tbl_forbidden:
            continue
        ses_hmac = compute_session_pin_hmac(pepper, restaurant_id, session_id, candidate)
        if ses_hmac in ses_forbidden:
            continue
        return candidate, ses_hmac, tbl_hmac

    raise RuntimeError("Unable to allocate a unique non-trivial 4-digit table PIN.")


def _derive_aes_key(master_key: str) -> bytes:
    kdf = HKDF(
        algorithm=hashes.SHA256(),
        length=32,
        salt=b"plategrid-table-pin-v2",
        info=b"aes-256-gcm",
    )
    return kdf.derive(master_key.encode("utf-8"))


def encrypt_table_pin(
    pin: str,
    restaurant_id: uuid.UUID | str,
    session_id: uuid.UUID | str,
    settings: Settings | None = None,
) -> str:
    cfg = settings or get_settings()
    key = _derive_aes_key(cfg.pin_encryption_key)
    nonce = os.urandom(12)
    aad = f"{str(restaurant_id).lower()}:{str(session_id).lower()}".encode()
    ct = AESGCM(key).encrypt(nonce, pin.encode("utf-8"), aad)
    return base64.urlsafe_b64encode(nonce + ct).decode("ascii").rstrip("=")


def decrypt_table_pin(
    cipher_b64: str | None,
    restaurant_id: uuid.UUID | str,
    session_id: uuid.UUID | str,
    settings: Settings | None = None,
) -> str | None:
    if not cipher_b64:
        return None
    cfg = settings or get_settings()
    key = _derive_aes_key(cfg.pin_encryption_key)
    padded = cipher_b64 + ("=" * (-len(cipher_b64) % 4))
    raw = base64.urlsafe_b64decode(padded.encode("ascii"))
    if len(raw) <= 12:
        return None
    nonce, ct = raw[:12], raw[12:]
    aad = f"{str(restaurant_id).lower()}:{str(session_id).lower()}".encode()
    try:
        plain = AESGCM(key).decrypt(nonce, ct, aad)
        return plain.decode("utf-8")
    except Exception:
        return None


def create_access_token(
    *,
    user_id: uuid.UUID | str,
    restaurant_id: uuid.UUID | str,
    role: str,
    device_id: str,
    jti: uuid.UUID | str | None = None,
    settings: Settings | None = None,
) -> tuple[str, str, datetime]:
    cfg = settings or get_settings()
    now = datetime.now(UTC)
    exp = now + timedelta(minutes=cfg.access_token_minutes)
    token_jti = str(jti or uuid.uuid4())
    payload = {
        "typ": "access",
        "sub": str(user_id),
        "rid": str(restaurant_id),
        "role": role,
        "did": device_id,
        "jti": token_jti,
        "iat": int(now.timestamp()),
        "iat_us": int(now.timestamp() * 1_000_000),
        "exp": int(exp.timestamp()),
    }
    encoded = jwt.encode(payload, cfg.jwt_secret_key, algorithm="HS256")
    return encoded, token_jti, exp


def decode_access_token(
    token: str, settings: Settings | None = None
) -> dict[str, Any] | None:
    cfg = settings or get_settings()
    try:
        claims = jwt.decode(token, cfg.jwt_secret_key, algorithms=["HS256"])
    except jwt.PyJWTError:
        return None
    if claims.get("typ") != "access":
        return None
    if not claims.get("sub") or not claims.get("rid") or not claims.get("jti"):
        return None
    return claims


def create_refresh_token(
    *,
    user_id: uuid.UUID | str,
    restaurant_id: uuid.UUID | str,
    device_id: str,
    family_id: uuid.UUID | str | None = None,
    jti: uuid.UUID | str | None = None,
    settings: Settings | None = None,
) -> tuple[str, uuid.UUID, uuid.UUID, datetime]:
    cfg = settings or get_settings()
    now = datetime.now(UTC)
    exp = now + timedelta(days=cfg.refresh_token_days)
    tok_jti = uuid.UUID(str(jti)) if jti else uuid.uuid4()
    tok_fid = uuid.UUID(str(family_id)) if family_id else uuid.uuid4()
    payload = {
        "typ": "refresh",
        "sub": str(user_id),
        "rid": str(restaurant_id),
        "did": device_id,
        "jti": str(tok_jti),
        "fid": str(tok_fid),
        "iat": int(now.timestamp()),
        "exp": int(exp.timestamp()),
    }
    encoded = jwt.encode(payload, cfg.jwt_secret_key, algorithm="HS256")
    return encoded, tok_jti, tok_fid, exp


def decode_refresh_token(
    token: str, settings: Settings | None = None
) -> dict[str, Any] | None:
    cfg = settings or get_settings()
    try:
        claims = jwt.decode(token, cfg.jwt_secret_key, algorithms=["HS256"])
    except jwt.PyJWTError:
        return None
    if claims.get("typ") != "refresh":
        return None
    if (
        not claims.get("sub")
        or not claims.get("rid")
        or not claims.get("jti")
        or not claims.get("fid")
    ):
        return None
    return claims


def hash_token_sha256(raw_token: str) -> str:
    return hashlib.sha256(raw_token.encode("utf-8")).hexdigest()


def create_guest_cookie_token(
    *,
    restaurant_id: uuid.UUID | str,
    table_id: uuid.UUID | str,
    session_id: uuid.UUID | str,
    token_version: int,
    settings: Settings | None = None,
) -> str:
    cfg = settings or get_settings()
    now = datetime.now(UTC)
    exp = now + timedelta(hours=cfg.guest_cookie_hours)
    payload = {
        "typ": "guest",
        "rid": str(restaurant_id),
        "tid": str(table_id),
        "sid": str(session_id),
        "tv": int(token_version),
        "iat": int(now.timestamp()),
        "exp": int(exp.timestamp()),
    }
    return jwt.encode(payload, cfg.guest_cookie_secret, algorithm="HS256")


def decode_guest_cookie_token(
    token: str | None, settings: Settings | None = None
) -> dict[str, Any] | None:
    if not token:
        return None
    cfg = settings or get_settings()
    try:
        claims = jwt.decode(token, cfg.guest_cookie_secret, algorithms=["HS256"])
    except jwt.PyJWTError:
        return None
    if claims.get("typ") != "guest":
        return None
    if not claims.get("rid") or not claims.get("sid") or claims.get("tv") is None:
        return None
    return claims


def create_table_ctx_cookie(
    *,
    restaurant_id: uuid.UUID | str,
    table_id: uuid.UUID | str,
    table_code: str,
    sig: str,
    settings: Settings | None = None,
) -> str:
    cfg = settings or get_settings()
    now = datetime.now(UTC)
    payload = {
        "typ": "tbl_ctx",
        "rid": str(restaurant_id),
        "tid": str(table_id),
        "code": table_code,
        "sig": sig,
        "exp": int((now + timedelta(hours=24)).timestamp()),
    }
    return jwt.encode(payload, cfg.guest_cookie_secret, algorithm="HS256")


def decode_table_ctx_cookie(
    token: str | None, settings: Settings | None = None
) -> dict[str, Any] | None:
    if not token:
        return None
    cfg = settings or get_settings()
    try:
        claims = jwt.decode(token, cfg.guest_cookie_secret, algorithms=["HS256"])
    except jwt.PyJWTError:
        return None
    if claims.get("typ") != "tbl_ctx":
        return None
    return claims
