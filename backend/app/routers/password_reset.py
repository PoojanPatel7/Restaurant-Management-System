from __future__ import annotations

import re
import secrets
import uuid
from datetime import UTC, datetime, timedelta
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Request, status
from sqlalchemy import func, select, update

from app.config import Settings, get_settings
from app.core.audit_chain import append_audit_log
from app.core.deps import get_session_maker
from app.core.email_sender import email_sender
from app.core.rate_limit import extract_client_ip, rate_limiter
from app.core.security import hash_secret_async, verify_dummy_secret_async, verify_secret_async
from app.core.turnstile import verify_turnstile_if_required
from app.db.models import RefreshToken, Restaurant, SignupVerification, User
from app.db.session import with_public_lookup, with_tenant
from app.schemas.auth import PasswordResetConfirmRequest, PasswordResetRequest
from app.ws.hub import ws_hub

router = APIRouter(prefix="/api/v1/public/password-reset", tags=["password_reset"])

_EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
_GENERIC_REQUEST_RESPONSE = {
    "ok": True,
    "message": "If an owner account exists, a reset code has been sent.",
}


@router.post("/request")
async def request_password_reset(
    body: PasswordResetRequest,
    request: Request,
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    client_ip = extract_client_ip(request.headers, request.client.host if request.client else None)
    email_norm = body.email.strip().lower()

    ip_retry = await rate_limiter.check_rate_limit(
        f"pw_reset_ip:{client_ip}", max_requests=3, window_seconds=900
    )
    if ip_retry is not None:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail=f"Too many password reset requests. Retry in {ip_retry}s.",
            headers={"Retry-After": str(ip_retry)},
        )

    if not _EMAIL_RE.match(email_norm):
        raise HTTPException(status_code=422, detail="Please enter a valid email address.")

    email_retry = await rate_limiter.check_rate_limit(
        f"pw_reset_email:{email_norm}", max_requests=3, window_seconds=900
    )
    if email_retry is not None:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail=f"Too many password reset requests for this email. Retry in {email_retry}s.",
            headers={"Retry-After": str(email_retry)},
        )

    await verify_turnstile_if_required(
        body.turnstile_token,
        client_ip,
        settings,
        missing_detail="Human verification check is required for password reset.",
    )

    session_maker = get_session_maker(request)
    async with with_public_lookup(session_maker) as pub_db:
        rest = (
            await pub_db.execute(
                select(Restaurant).where(func.lower(Restaurant.owner_email) == email_norm)
            )
        ).scalar_one_or_none()

    if rest is None:
        await verify_dummy_secret_async("dummy-reset-request", settings)
        return dict(_GENERIC_REQUEST_RESPONSE)

    owner_found = False
    async with with_tenant(session_maker, rest.id) as db:
        owner = (
            await db.execute(
                select(User).where(
                    User.is_active.is_(True),
                    User.is_owner.is_(True),
                    func.lower(User.email) == email_norm,
                )
            )
        ).scalar_one_or_none()
        if owner is not None:
            owner_found = True

    if not owner_found:
        await verify_dummy_secret_async("dummy-reset-request", settings)
        return dict(_GENERIC_REQUEST_RESPONSE)

    otp = f"{secrets.randbelow(1_000_000):06d}"
    otp_hash = await hash_secret_async(otp, settings)
    now = datetime.now(UTC)
    expires_at = now + timedelta(minutes=15)

    async with with_public_lookup(session_maker) as pub_db:
        await pub_db.execute(
            update(SignupVerification)
            .where(
                func.lower(SignupVerification.email) == email_norm,
                SignupVerification.purpose == "reset_password",
                SignupVerification.verified_at.is_(None),
                SignupVerification.expires_at > now,
            )
            .values(expires_at=now)
        )
        pub_db.add(
            SignupVerification(
                id=uuid.uuid4(),
                email=email_norm,
                phone=rest.owner_phone or "",
                otp_hash=otp_hash,
                purpose="reset_password",
                attempts=0,
                ip_address=client_ip,
                expires_at=expires_at,
                created_at=now,
            )
        )

    await email_sender.send_password_reset_otp(
        to_email=email_norm,
        otp=otp,
        restaurant_name=rest.name,
        settings=settings,
    )
    return dict(_GENERIC_REQUEST_RESPONSE)


@router.post("/confirm")
async def confirm_password_reset(
    body: PasswordResetConfirmRequest,
    request: Request,
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    client_ip = extract_client_ip(request.headers, request.client.host if request.client else None)
    email_norm = body.email.strip().lower()
    if not _EMAIL_RE.match(email_norm):
        raise HTTPException(status_code=422, detail="Please enter a valid email address.")

    session_maker = get_session_maker(request)
    now = datetime.now(UTC)
    verify_error: HTTPException | None = None

    async with with_public_lookup(session_maker) as pub_db:
        row = (
            await pub_db.execute(
                select(SignupVerification)
                .where(
                    func.lower(SignupVerification.email) == email_norm,
                    SignupVerification.purpose == "reset_password",
                    SignupVerification.verified_at.is_(None),
                )
                .order_by(SignupVerification.created_at.desc())
                .limit(1)
                .with_for_update()
            )
        ).scalar_one_or_none()

        if row is None or row.expires_at <= now:
            await verify_dummy_secret_async(body.otp, settings)
            verify_error = HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Invalid or expired reset code.",
            )
        elif int(row.attempts) >= 5:
            verify_error = HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="Too many incorrect verification attempts. Please request a new reset code.",
            )
        elif not await verify_secret_async(body.otp, row.otp_hash, settings):
            row.attempts = int(row.attempts) + 1
            if row.attempts >= 5:
                verify_error = HTTPException(
                    status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                    detail=(
                        "Too many incorrect verification attempts. "
                        "Please request a new reset code."
                    ),
                )
            else:
                verify_error = HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="Invalid or expired reset code.",
                )
        else:
            row.verified_at = now

    if verify_error is not None:
        raise verify_error

    async with with_public_lookup(session_maker) as pub_db:
        rest = (
            await pub_db.execute(
                select(Restaurant).where(func.lower(Restaurant.owner_email) == email_norm)
            )
        ).scalar_one_or_none()

    if rest is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid or expired reset code.",
        )

    owner_id: uuid.UUID | None = None
    new_hash = await hash_secret_async(body.new_password, settings)
    async with with_tenant(session_maker, rest.id) as db:
        owner = (
            await db.execute(
                select(User)
                .where(
                    User.is_active.is_(True),
                    User.is_owner.is_(True),
                    func.lower(User.email) == email_norm,
                )
                .with_for_update()
            )
        ).scalar_one_or_none()
        if owner is None:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Invalid or expired reset code.",
            )

        owner_id = owner.id
        owner.password_hash = new_hash
        owner.token_revoked_after = now
        await db.execute(
            update(RefreshToken)
            .where(
                RefreshToken.user_id == owner.id,
                RefreshToken.revoked_at.is_(None),
            )
            .values(revoked_at=now)
        )
        await append_audit_log(
            db,
            restaurant_id=rest.id,
            category="auth",
            severity="warning",
            action="PASSWORD_RESET_COMPLETED",
            message=f"Owner {owner.display_name} completed password reset via OTP.",
            user_id=str(owner.id),
            user_name=owner.display_name,
            user_role=owner.role,
            device_id="web-portal",
            metadata={"email": email_norm, "ip": client_ip},
        )

    if owner_id is not None:
        await ws_hub.disconnect_staff_by_user(
            rest.id,
            owner_id,
            code=4003,
            reason="Password reset completed",
        )

    return {"ok": True, "message": "Password has been reset. You can now sign in."}
