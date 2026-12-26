from __future__ import annotations

import contextvars
import json
import logging
from datetime import UTC, datetime
from typing import Any

request_id_ctx: contextvars.ContextVar[str | None] = contextvars.ContextVar(
    "request_id", default=None
)
restaurant_id_ctx: contextvars.ContextVar[str | None] = contextvars.ContextVar(
    "restaurant_id", default=None
)
user_id_ctx: contextvars.ContextVar[str | None] = contextvars.ContextVar(
    "user_id", default=None
)

_SAFE_CHECKSUM_KEYS: frozenset[str] = frozenset(
    {
        "checksumsha256",
        "checksum_sha256",
        "restoredchecksum",
        "restored_checksum",
        "integrityhmacsha256",
        "hmackind",
        "serverkeyid",
        "prev_hash",
        "entry_hash",
    }
)

_SENSITIVE_SUBSTRINGS: tuple[str, ...] = (
    "token",
    "secret",
    "password",
    "passphrase",
    "authorization",
    "cookie",
    "pin_hash",
    "pinhash",
    "pin_salt",
    "pinsalt",
    "table_pin",
    "tablepin",
    "boundclientip",
    "bounddevicefingerprint",
    "salt",
    "hash",
)


def is_sensitive_key(key: str) -> bool:
    lower = key.strip().lower()
    if lower in _SAFE_CHECKSUM_KEYS:
        return False
    if lower in {"pin", "sig", "signature"}:
        return True
    return any(sub in lower for sub in _SENSITIVE_SUBSTRINGS)


def redact_sensitive_value(value: Any) -> Any:
    if isinstance(value, dict):
        return redact_sensitive_map(value)
    if isinstance(value, list):
        return [redact_sensitive_value(item) for item in value]
    return value


def redact_sensitive_map(data: dict[str, Any] | None) -> dict[str, Any]:
    if not data:
        return {}
    out: dict[str, Any] = {}
    for k, v in data.items():
        key_str = str(k)
        if is_sensitive_key(key_str):
            out[key_str] = "[REDACTED]"
        else:
            out[key_str] = redact_sensitive_value(v)
    return out


class StructuredJsonFormatter(logging.Formatter):
    """Structured JSON formatter with automatic tenant context and secret redaction."""

    def format(self, record: logging.LogRecord) -> str:
        payload: dict[str, Any] = {
            "timestamp": datetime.now(UTC).isoformat(),
            "level": record.levelname,
            "logger": record.name,
            "message": record.getMessage(),
        }
        req_id = request_id_ctx.get()
        if req_id:
            payload["request_id"] = req_id
        rid = restaurant_id_ctx.get()
        if rid:
            payload["restaurant_id"] = rid
        uid = user_id_ctx.get()
        if uid:
            payload["user_id"] = uid

        extra_fields = getattr(record, "extra_fields", None)
        if isinstance(extra_fields, dict):
            payload.update(redact_sensitive_map(extra_fields))

        if record.exc_info:
            payload["exc_type"] = record.exc_info[0].__name__ if record.exc_info[0] else "Exception"
        return json.dumps(payload, default=str)


def configure_logging(level: int = logging.INFO) -> None:
    handler = logging.StreamHandler()
    handler.setFormatter(StructuredJsonFormatter())
    root = logging.getLogger()
    root.handlers.clear()
    root.addHandler(handler)
    root.setLevel(level)
    for noisy in ("uvicorn.access", "sqlalchemy.engine"):
        logging.getLogger(noisy).setLevel(logging.WARNING)
