from __future__ import annotations

import hashlib
import json
import uuid
from datetime import UTC, datetime
from typing import Any

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import AuditLog, RestaurantCounter
from app.logging_config import redact_sensitive_map

GENESIS_HASH = "0" * 64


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


async def append_audit_log(
    db: AsyncSession,
    *,
    restaurant_id: uuid.UUID,
    category: str,
    action: str,
    message: str,
    severity: str = "info",
    user_id: str = "system",
    user_name: str = "System",
    user_role: str = "system",
    device_id: str = "cloud",
    metadata: dict[str, Any] | None = None,
) -> AuditLog:
    """Append a hash-chained audit entry inside the active tenant transaction."""
    counter_res = await db.execute(
        select(RestaurantCounter)
        .where(RestaurantCounter.restaurant_id == restaurant_id)
        .with_for_update()
    )
    counter = counter_res.scalar_one_or_none()
    if counter is None:
        counter = RestaurantCounter(restaurant_id=restaurant_id, next_audit_seq=1)
        db.add(counter)
        await db.flush()
        counter_res = await db.execute(
            select(RestaurantCounter)
            .where(RestaurantCounter.restaurant_id == restaurant_id)
            .with_for_update()
        )
        counter = counter_res.scalar_one()

    seq = int(counter.next_audit_seq)
    counter.next_audit_seq = seq + 1

    prev_hash = GENESIS_HASH
    if seq > 1:
        prev_res = await db.execute(
            select(AuditLog.entry_hash).where(
                AuditLog.restaurant_id == restaurant_id,
                AuditLog.audit_seq == seq - 1,
            )
        )
        prev_hash = prev_res.scalar_one_or_none() or GENESIS_HASH

    now = datetime.now(UTC)
    clean_meta = redact_sensitive_map(metadata or {})
    entry_hash = compute_audit_entry_hash(
        restaurant_id=restaurant_id,
        audit_seq=seq,
        timestamp=now,
        category=category,
        severity=severity,
        action=action,
        message=message,
        user_id=user_id,
        user_name=user_name,
        user_role=user_role,
        device_id=device_id,
        metadata=clean_meta,
        prev_hash=prev_hash,
    )

    log = AuditLog(
        id=uuid.uuid4(),
        restaurant_id=restaurant_id,
        audit_seq=seq,
        timestamp=now,
        category=category,
        severity=severity,
        action=action,
        message=message,
        user_id=user_id,
        user_name=user_name,
        user_role=user_role,
        device_id=device_id,
        metadata_json=clean_meta,
        prev_hash=prev_hash,
        entry_hash=entry_hash,
    )
    db.add(log)
    await db.flush()
    return log


async def verify_audit_chain(db: AsyncSession, restaurant_id: uuid.UUID) -> dict[str, Any]:
    res = await db.execute(
        select(AuditLog)
        .where(AuditLog.restaurant_id == restaurant_id)
        .order_by(AuditLog.audit_seq.asc())
    )
    rows = res.scalars().all()
    expected_prev = GENESIS_HASH
    for idx, row in enumerate(rows, start=1):
        if row.audit_seq != idx:
            return {
                "valid": False,
                "checkedCount": idx - 1,
                "brokenAtSeq": idx,
                "error": f"Sequence gap: expected {idx}, got {row.audit_seq}",
            }
        if row.prev_hash != expected_prev:
            return {
                "valid": False,
                "checkedCount": idx - 1,
                "brokenAtSeq": row.audit_seq,
                "error": "prev_hash linkage mismatch",
            }
        recomputed = compute_audit_entry_hash(
            restaurant_id=row.restaurant_id,
            audit_seq=row.audit_seq,
            timestamp=row.timestamp,
            category=row.category,
            severity=row.severity,
            action=row.action,
            message=row.message,
            user_id=row.user_id,
            user_name=row.user_name,
            user_role=row.user_role,
            device_id=row.device_id,
            metadata=row.metadata_json,
            prev_hash=row.prev_hash,
        )
        if row.entry_hash != recomputed:
            return {
                "valid": False,
                "checkedCount": idx - 1,
                "brokenAtSeq": row.audit_seq,
                "error": "entry_hash digest mismatch (tampered record)",
            }
        expected_prev = row.entry_hash

    return {
        "valid": True,
        "checkedCount": len(rows),
        "brokenAtSeq": None,
        "headHash": expected_prev if rows else None,
        "error": None,
    }
