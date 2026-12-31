from __future__ import annotations

import uuid
from collections.abc import AsyncIterator
from dataclasses import dataclass
from datetime import UTC, datetime
from typing import Any

from fastapi import Depends, HTTPException, Request, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import select, update
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.config import Settings, get_settings
from app.core.rate_limit import rate_limiter
from app.core.security import decode_access_token, decode_guest_cookie_token
from app.db.models import PairedDevice, Restaurant, TableSession, User
from app.db.session import with_tenant
from app.logging_config import restaurant_id_ctx, user_id_ctx

_bearer_scheme = HTTPBearer(auto_error=False)


@dataclass(frozen=True)
class StaffPrincipal:
    user_id: uuid.UUID
    restaurant_id: uuid.UUID
    username: str
    display_name: str
    role: str
    permissions: dict[str, Any]
    jti: str
    device_id: str
    subscription_status: str


@dataclass(frozen=True)
class GuestPrincipal:
    restaurant_id: uuid.UUID
    table_id: uuid.UUID
    session_id: uuid.UUID
    token_version: int


def get_session_maker(request: Request) -> async_sessionmaker[AsyncSession]:
    return request.app.state.session_maker


def has_permission(user: StaffPrincipal, perm: str) -> bool:
    if user.role == "admin":
        return True
    return bool(user.permissions.get(perm, False))


def can_use_custom_items(user: StaffPrincipal) -> bool:
    return (
        user.role in {"admin", "manager"}
        or has_permission(user, "canMakeDirectBill")
    )


def _utc_dt(value: datetime | None) -> datetime | None:
    if value is None:
        return None
    return value.astimezone(UTC) if value.tzinfo is not None else value.replace(tzinfo=UTC)


def effective_subscription_status(
    status_value: str,
    subscription_expires_at: datetime | None,
    grace_until: datetime | None,
    now: datetime | None = None,
) -> str:
    """Compute effective tenant status after evaluating expiry and grace period."""
    if status_value == "suspended":
        return "suspended"
    current = now or datetime.now(UTC)
    exp = _utc_dt(subscription_expires_at)
    grace = _utc_dt(grace_until)
    if grace is not None and current > grace:
        return "suspended"
    if grace is None and exp is not None and current > exp:
        return "suspended"
    if exp is not None and current > exp:
        return "grace"
    return status_value


async def _parse_staff_claims(
    creds: HTTPAuthorizationCredentials | None,
    settings: Settings,
) -> tuple[uuid.UUID, uuid.UUID, str, str, int, int | None, str]:
    if creds is None or not creds.credentials:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authentication required.",
        )

    claims = decode_access_token(creds.credentials, settings)
    if claims is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired access token.",
        )

    jti = str(claims["jti"])
    if await rate_limiter.is_jti_revoked(jti):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Session token has been revoked.",
        )

    try:
        rid = uuid.UUID(str(claims["rid"]))
        uid = uuid.UUID(str(claims["sub"]))
    except ValueError as exc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Malformed token claims.",
        ) from exc

    device_id = str(claims.get("did") or "")
    iat = int(claims.get("iat") or 0)
    raw_iat_us = claims.get("iat_us")
    iat_us = int(raw_iat_us) if raw_iat_us is not None else None
    role_claim = str(claims.get("role"))
    return rid, uid, device_id, jti, iat, iat_us, role_claim


async def _resolve_staff_in_tx(
    db: AsyncSession,
    *,
    rid: uuid.UUID,
    uid: uuid.UUID,
    device_id: str,
    jti: str,
    iat: int,
    iat_us: int | None,
    role_claim: str,
    allow_suspended: bool,
) -> StaffPrincipal:
    stmt = (
        select(
            Restaurant.subscription_status,
            Restaurant.subscription_expires_at,
            Restaurant.grace_until,
            User.username,
            User.display_name,
            User.role,
            User.permissions,
            User.is_active,
            User.token_revoked_after,
            PairedDevice.id.label("device_pk"),
            PairedDevice.revoked_at,
            PairedDevice.last_seen_at,
        )
        .join(User, User.restaurant_id == Restaurant.id)
        .outerjoin(
            PairedDevice,
            (PairedDevice.restaurant_id == Restaurant.id)
            & (PairedDevice.device_id == device_id),
        )
        .where(Restaurant.id == rid, User.id == uid)
    )
    row = (await db.execute(stmt)).first()
    if row is None:
        rest_exists = (
            await db.execute(select(Restaurant.id).where(Restaurant.id == rid))
        ).scalar_one_or_none()
        if rest_exists is None:
            raise HTTPException(status_code=401, detail="Restaurant not found.")
        raise HTTPException(status_code=401, detail="Staff account is inactive.")

    eff_status = effective_subscription_status(
        row.subscription_status,
        row.subscription_expires_at,
        row.grace_until,
    )
    if not allow_suspended and eff_status == "suspended":
        raise HTTPException(
            status_code=403,
            detail="Subscription suspended. Export archive or renew subscription.",
        )
    if not row.is_active:
        raise HTTPException(status_code=401, detail="Staff account is inactive.")
    if row.role != role_claim:
        raise HTTPException(status_code=401, detail="Role changed; please sign in again.")
    if row.token_revoked_after is not None:
        revoked_dt = row.token_revoked_after.astimezone(UTC)
        is_revoked = (
            iat_us < int(revoked_dt.timestamp() * 1_000_000)
            if iat_us is not None
            else iat < int(revoked_dt.timestamp())
        )
        if is_revoked:
            raise HTTPException(
                status_code=401,
                detail="Credentials updated; please sign in again.",
            )

    if device_id and row.device_pk is not None:
        if row.revoked_at is not None:
            raise HTTPException(
                status_code=401,
                detail="This terminal has been revoked by an administrator.",
            )
        now = datetime.now(UTC)
        last_seen = row.last_seen_at
        if last_seen is None or (now - last_seen).total_seconds() >= 60.0:
            await db.execute(
                update(PairedDevice)
                .where(PairedDevice.id == row.device_pk)
                .values(last_seen_at=now)
            )

    restaurant_id_ctx.set(str(rid))
    user_id_ctx.set(str(uid))

    return StaffPrincipal(
        user_id=uid,
        restaurant_id=rid,
        username=row.username,
        display_name=row.display_name,
        role=row.role,
        permissions=dict(row.permissions or {}),
        jti=jti,
        device_id=device_id,
        subscription_status=eff_status,
    )


async def get_staff_with_db(
    request: Request,
    creds: HTTPAuthorizationCredentials | None = Depends(_bearer_scheme),
    settings: Settings = Depends(get_settings),
) -> AsyncIterator[tuple[StaffPrincipal, AsyncSession]]:
    """Verify JWT/revocation and yield `(StaffPrincipal, AsyncSession)` sharing one RLS tx."""
    rid, uid, device_id, jti, iat, iat_us, role_claim = await _parse_staff_claims(
        creds, settings
    )
    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, rid) as db:
        principal = await _resolve_staff_in_tx(
            db,
            rid=rid,
            uid=uid,
            device_id=device_id,
            jti=jti,
            iat=iat,
            iat_us=iat_us,
            role_claim=role_claim,
            allow_suspended=False,
        )
        yield principal, db


async def get_current_staff(
    request: Request,
    creds: HTTPAuthorizationCredentials | None = Depends(_bearer_scheme),
    settings: Settings = Depends(get_settings),
    allow_suspended: bool = False,
) -> StaffPrincipal:
    rid, uid, device_id, jti, iat, iat_us, role_claim = await _parse_staff_claims(
        creds, settings
    )
    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, rid) as db:
        return await _resolve_staff_in_tx(
            db,
            rid=rid,
            uid=uid,
            device_id=device_id,
            jti=jti,
            iat=iat,
            iat_us=iat_us,
            role_claim=role_claim,
            allow_suspended=allow_suspended,
        )


async def get_current_staff_allow_suspended(
    request: Request,
    creds: HTTPAuthorizationCredentials | None = Depends(_bearer_scheme),
    settings: Settings = Depends(get_settings),
) -> StaffPrincipal:
    return await get_current_staff(
        request, creds=creds, settings=settings, allow_suspended=True
    )


def extract_guest_token_from_request(
    request: Request,
    settings: Settings | None = None,
) -> str | None:
    """Read guest session JWT from `Authorization: Bearer` header or `pg_guest_session` cookie.

    Prefers `Authorization: Bearer <token>` over the cookie, falling back to the cookie if
    the Bearer token is missing or invalid (when `settings` is provided).
    """
    raw_cookie = (request.cookies.get("pg_guest_session") or "").strip() or None
    auth_hdr = request.headers.get("authorization", "")
    bearer_tok = auth_hdr[7:].strip() if auth_hdr.lower().startswith("bearer ") else ""
    if bearer_tok:
        if settings is None:
            return bearer_tok
        claims = None
        try:
            claims = decode_guest_cookie_token(bearer_tok, settings)
        except Exception:
            claims = None
        if claims is not None:
            return bearer_tok
        if raw_cookie:
            return raw_cookie
        return bearer_tok
    return raw_cookie


async def get_current_guest(
    request: Request,
    settings: Settings = Depends(get_settings),
) -> GuestPrincipal:
    raw_token = extract_guest_token_from_request(request, settings)
    claims = decode_guest_cookie_token(raw_token, settings)
    if claims is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Valid table guest session is required. Please enter the 4-digit table PIN.",
        )
    try:
        rid = uuid.UUID(str(claims["rid"]))
        tid = uuid.UUID(str(claims["tid"]))
        sid = uuid.UUID(str(claims["sid"]))
        tv = int(claims["tv"])
    except (ValueError, TypeError) as exc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid guest session token.",
        ) from exc

    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, rid) as db:
        sess = (
            await db.execute(
                select(TableSession).where(
                    TableSession.session_id == sid,
                    TableSession.table_id == tid,
                )
            )
        ).scalar_one_or_none()
        if sess is None or sess.status == "closed" or sess.token_version != tv:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="This table session has ended or guest access was revoked.",
            )

    restaurant_id_ctx.set(str(rid))
    return GuestPrincipal(
        restaurant_id=rid,
        table_id=tid,
        session_id=sid,
        token_version=tv,
    )
