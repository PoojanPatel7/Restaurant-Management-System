from __future__ import annotations

import asyncio
import json
import logging
from datetime import UTC, datetime, timedelta
from typing import Any, cast

from sqlalchemy import delete, or_, select
from sqlalchemy.engine import CursorResult
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.config import Settings, get_settings
from app.db.models import (
    PendingQrOrder,
    RefreshToken,
    Restaurant,
    SignupVerification,
    SyncEvent,
)
from app.db.session import create_engine_and_sessionmaker, with_public_lookup, with_tenant

logger = logging.getLogger(__name__)


async def prune_expired_records(
    session_maker: async_sessionmaker[AsyncSession],
    settings: Settings,
    *,
    now: datetime | None = None,
) -> dict[str, int]:
    """Prune expired ephemeral rows while preserving financial bills, KOTs, and audit logs."""
    current = now or datetime.now(UTC)
    sync_cutoff = current - timedelta(days=int(settings.sync_event_retention_days))
    refresh_cutoff = current - timedelta(days=14)
    qr_cutoff = current - timedelta(days=7)
    signup_cutoff = current - timedelta(days=2)

    counts: dict[str, int] = {
        "sync_events": 0,
        "refresh_tokens": 0,
        "pending_qr_orders": 0,
        "signup_verifications": 0,
    }

    async with with_public_lookup(session_maker) as pub_db:
        res_signup = cast(
            CursorResult[Any],
            await pub_db.execute(
                delete(SignupVerification).where(SignupVerification.expires_at < signup_cutoff)
            ),
        )
        counts["signup_verifications"] = int(res_signup.rowcount or 0)
        restaurant_ids = list((await pub_db.execute(select(Restaurant.id))).scalars().all())

    for rid in restaurant_ids:
        async with with_tenant(session_maker, rid) as db:
            res_sync = cast(
                CursorResult[Any],
                await db.execute(
                    delete(SyncEvent).where(SyncEvent.created_at < sync_cutoff)
                ),
            )
            counts["sync_events"] += int(res_sync.rowcount or 0)

            res_rt = cast(
                CursorResult[Any],
                await db.execute(
                    delete(RefreshToken).where(
                        or_(
                            RefreshToken.expires_at < refresh_cutoff,
                            (
                                RefreshToken.revoked_at.is_not(None)
                                & (RefreshToken.revoked_at < refresh_cutoff)
                            ),
                        )
                    )
                ),
            )
            counts["refresh_tokens"] += int(res_rt.rowcount or 0)

            res_qr = cast(
                CursorResult[Any],
                await db.execute(
                    delete(PendingQrOrder).where(PendingQrOrder.expires_at < qr_cutoff)
                ),
            )
            counts["pending_qr_orders"] += int(res_qr.rowcount or 0)

    return counts


async def run_cli() -> dict[str, Any]:
    settings = get_settings()
    engine, session_maker = create_engine_and_sessionmaker(
        settings.database_url,
        pooler_mode=settings.db_pooler_mode,
        pool_size=2,
        max_overflow=2,
    )
    try:
        deleted = await prune_expired_records(session_maker, settings)
        summary: dict[str, Any] = {
            "ok": True,
            "pruned_at": datetime.now(UTC).isoformat(),
            "deleted": deleted,
        }
        return summary
    finally:
        await engine.dispose()


def main() -> int:
    result = asyncio.run(run_cli())
    print(json.dumps(result))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
