from __future__ import annotations

from datetime import UTC, datetime
from typing import Any

from fastapi import APIRouter, Depends, Request, Response
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import text

from app.config import Settings, get_settings
from app.core.deps import get_current_staff, get_session_maker
from app.db.session import with_public_lookup

router = APIRouter(tags=["health"])
_opt_bearer = HTTPBearer(auto_error=False)


@router.get("/healthz")
async def healthz() -> dict[str, Any]:
    return {"ok": True, "service": "plategrid-cloud", "timestamp": datetime.now(UTC).isoformat()}


@router.get("/readyz")
async def readyz(request: Request, response: Response) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    db_ok = False
    redis_ok = True
    try:
        async with with_public_lookup(session_maker) as db:
            await db.execute(text("SELECT 1"))
            db_ok = True
    except Exception:
        db_ok = False

    redis_client = getattr(request.app.state, "redis", None)
    if redis_client is not None:
        try:
            await redis_client.ping()
        except Exception:
            redis_ok = False

    ok = db_ok and redis_ok
    if not ok:
        response.status_code = 503
    return {
        "ok": ok,
        "postgres": db_ok,
        "redis": redis_ok if redis_client is not None else "disabled",
        "timestamp": datetime.now(UTC).isoformat(),
    }


@router.get("/api/v1/health")
async def api_health(
    request: Request,
    creds: HTTPAuthorizationCredentials | None = Depends(_opt_bearer),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    now = datetime.now(UTC).isoformat()
    if creds is None:
        return {
            "ok": True,
            "service": "plategrid-cloud",
            "auth_required": True,
            "timestamp": now,
        }
    staff = await get_current_staff(request, creds=creds, settings=settings)
    return {
        "ok": True,
        "service": "plategrid-cloud",
        "restaurant_id": str(staff.restaurant_id),
        "user_id": str(staff.user_id),
        "role": staff.role,
        "timestamp": now,
    }
