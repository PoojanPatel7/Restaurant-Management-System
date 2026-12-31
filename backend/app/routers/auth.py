from __future__ import annotations

import uuid
from datetime import UTC, datetime
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query, Request, status
from sqlalchemy import func, select, update

from app.config import Settings, get_settings
from app.core.audit_chain import append_audit_log
from app.core.deps import (
    StaffPrincipal,
    effective_subscription_status,
    get_current_staff,
    get_session_maker,
    has_permission,
)
from app.core.rate_limit import extract_client_ip, rate_limiter
from app.core.security import (
    create_access_token,
    create_refresh_token,
    decode_refresh_token,
    hash_token_sha256,
    verify_dummy_secret_async,
    verify_secret_async,
)
from app.core.sync_helper import serialize_restaurant_public
from app.db.models import PairedDevice, RefreshToken, Restaurant, User
from app.db.session import with_public_lookup, with_tenant
from app.schemas.auth import (
    LogoutRequest,
    OwnerLoginRequest,
    PairRequest,
    PasswordLoginRequest,
    PinLoginRequest,
    RefreshRequest,
)
from app.ws.hub import ws_hub

router = APIRouter(prefix="/api/v1", tags=["auth"])


def _staff_directory_entry(user: User) -> dict[str, Any]:
    return {
        "id": str(user.id),
        "username": user.username,
        "display_name": user.display_name,
        "role": user.role,
    }


@router.post("/pair")
async def pair_terminal(
    body: PairRequest,
    request: Request,
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    client_ip = extract_client_ip(request.headers, request.client.host if request.client else None)
    retry_after = await rate_limiter.check_rate_limit(
        f"pair:{client_ip}", max_requests=15, window_seconds=300
    )
    if retry_after is not None:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail=f"Too many pairing attempts. Retry in {retry_after}s.",
            headers={"Retry-After": str(retry_after)},
        )

    code = body.pairing_code.strip().upper()
    session_maker = get_session_maker(request)
    async with with_public_lookup(session_maker) as pub_db:
        res = await pub_db.execute(
            select(Restaurant).where(func.upper(Restaurant.pairing_code) == code)
        )
        rest = res.scalar_one_or_none()

    if rest is None:
        raise HTTPException(status_code=404, detail="Invalid restaurant pairing code.")
    if (
        effective_subscription_status(
            rest.subscription_status, rest.subscription_expires_at, rest.grace_until
        )
        == "suspended"
    ):
        raise HTTPException(status_code=403, detail="Restaurant subscription is suspended.")

    device_id = body.device_id.strip() or f"dev-{uuid.uuid4()}"
    async with with_tenant(session_maker, rest.id) as db:
        dev_res = await db.execute(
            select(PairedDevice).where(
                PairedDevice.restaurant_id == rest.id,
                PairedDevice.device_id == device_id,
            )
        )
        device = dev_res.scalar_one_or_none()
        now = datetime.now(UTC)
        if device is None:
            device = PairedDevice(
                restaurant_id=rest.id,
                device_id=device_id,
                name=body.device_name.strip() or "POS Terminal",
                platform=body.platform.strip() or "unknown",
                last_seen_at=now,
            )
            db.add(device)
        else:
            if device.revoked_at is not None:
                raise HTTPException(
                    status_code=403,
                    detail="This terminal ID was revoked. Contact your administrator.",
                )
            device.name = body.device_name.strip() or device.name
            device.platform = body.platform.strip() or device.platform
            device.last_seen_at = now

        if rest.onboarding_step == "registered":
            rest_in_tx = (
                await db.execute(select(Restaurant).where(Restaurant.id == rest.id))
            ).scalar_one()
            rest_in_tx.onboarding_step = "device_paired"
            rest = rest_in_tx

        users_res = await db.execute(
            select(User).where(User.is_active.is_(True)).order_by(User.username.asc())
        )
        staff_list = [_staff_directory_entry(u) for u in users_res.scalars().all()]

        await append_audit_log(
            db,
            restaurant_id=rest.id,
            category="auth",
            action="DEVICE_PAIRED",
            message=f'Paired terminal "{device.name}" ({device.platform}).',
            device_id=device_id,
            metadata={"deviceId": device_id, "platform": device.platform, "ip": client_ip},
        )

    return {
        "restaurant_id": str(rest.id),
        "slug": rest.slug,
        "name": rest.name,
        "device_id": device_id,
        "restaurant": serialize_restaurant_public(rest, include_admin_fields=True),
        "staff_directory": staff_list,
    }


@router.get("/auth/login-info")
async def get_login_info(
    request: Request,
    restaurant_id: uuid.UUID = Query(...),
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    async with with_public_lookup(session_maker) as pub_db:
        rest_res = await pub_db.execute(
            select(Restaurant).where(Restaurant.id == restaurant_id)
        )
        rest = rest_res.scalar_one_or_none()
    if rest is None:
        raise HTTPException(status_code=404, detail="Restaurant not found.")

    async with with_tenant(session_maker, rest.id) as db:
        users_res = await db.execute(
            select(User).where(User.is_active.is_(True)).order_by(User.username.asc())
        )
        staff = [_staff_directory_entry(u) for u in users_res.scalars().all()]

    return {
        "restaurant_id": str(rest.id),
        "slug": rest.slug,
        "name": rest.name,
        "staff": staff,
    }


async def _issue_session_tokens(
    db: Any,
    *,
    rest: Restaurant,
    user: User,
    device_id: str,
    settings: Settings,
) -> dict[str, Any]:
    eff_device = device_id.strip() or f"dev-{uuid.uuid4().hex[:12]}"
    access_token, jti, access_exp = create_access_token(
        user_id=user.id,
        restaurant_id=rest.id,
        role=user.role,
        device_id=eff_device,
        settings=settings,
    )
    refresh_token, ref_jti, family_id, ref_exp = create_refresh_token(
        user_id=user.id,
        restaurant_id=rest.id,
        device_id=eff_device,
        settings=settings,
    )
    db.add(
        RefreshToken(
            jti=ref_jti,
            family_id=family_id,
            restaurant_id=rest.id,
            user_id=user.id,
            device_id=eff_device,
            token_hash=hash_token_sha256(refresh_token),
            expires_at=ref_exp,
        )
    )
    return {
        "ok": True,
        "access_token": access_token,
        "token": access_token,
        "refresh_token": refresh_token,
        "token_type": "bearer",
        "expires_at": access_exp.isoformat(),
        "refresh_expires_at": ref_exp.isoformat(),
        "restaurant_id": str(rest.id),
        "restaurant_slug": rest.slug,
        "user": {
            "id": str(user.id),
            "username": user.username,
            "display_name": user.display_name,
            "role": user.role,
            "is_active": user.is_active,
            "permissions": dict(user.permissions or {}),
        },
    }


@router.post("/auth/pin")
async def login_with_pin(
    body: PinLoginRequest,
    request: Request,
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    client_ip = extract_client_ip(request.headers, request.client.host if request.client else None)
    username = body.username.strip().lower() if body.username else ""
    throttle_keys = [f"pin_ip:{body.restaurant_id}:{client_ip}"]
    if username:
        throttle_keys.append(f"pin_acct:{body.restaurant_id}:{client_ip}:{username}")

    locked = await rate_limiter.check_staff_lockout(throttle_keys)
    if locked is not None:
        raise HTTPException(
            status_code=429,
            detail=f"Too many failed login attempts. Try again in {locked}s.",
            headers={"Retry-After": str(locked)},
        )

    session_maker = get_session_maker(request)
    async with with_public_lookup(session_maker) as pub_db:
        rest_res = await pub_db.execute(
            select(Restaurant).where(Restaurant.id == body.restaurant_id)
        )
        rest = rest_res.scalar_one_or_none()
    if rest is None:
        raise HTTPException(status_code=404, detail="Restaurant not found.")

    async with with_tenant(session_maker, rest.id) as db:
        if body.device_id.strip():
            dev_res = await db.execute(
                select(PairedDevice).where(PairedDevice.device_id == body.device_id.strip())
            )
            dev = dev_res.scalar_one_or_none()
            if dev is not None and dev.revoked_at is not None:
                raise HTTPException(status_code=403, detail="Terminal has been revoked.")

        matched: User | None = None
        if username:
            u_res = await db.execute(
                select(User).where(
                    User.is_active.is_(True), func.lower(User.username) == username
                )
            )
            candidate = u_res.scalar_one_or_none()
            if candidate is not None and await verify_secret_async(
                body.pin, candidate.pin_hash, settings
            ):
                matched = candidate
        else:
            u_res = await db.execute(select(User).where(User.is_active.is_(True)))
            for candidate in u_res.scalars().all():
                if await verify_secret_async(body.pin, candidate.pin_hash, settings):
                    matched = candidate
                    break

        auth_error: HTTPException | None = None
        token_bundle: dict[str, Any] = {}
        if matched is None:
            await append_audit_log(
                db,
                restaurant_id=rest.id,
                category="auth",
                severity="warning",
                action="LOGIN_FAILED",
                message=f"Failed staff PIN login attempt from {client_ip}.",
                device_id=body.device_id.strip() or "unknown",
                metadata={"ip": client_ip, "method": "pin"},
            )
            new_lock = await rate_limiter.record_staff_failure(
                throttle_keys,
                max_failures=settings.staff_auth_max_failures,
                window_seconds=settings.staff_auth_window_seconds,
            )
            if new_lock is not None:
                await append_audit_log(
                    db,
                    restaurant_id=rest.id,
                    category="auth",
                    severity="critical",
                    action="AUTH_LOCKOUT_TRIGGERED",
                    message=f"Brute-force lockout triggered for {client_ip} ({new_lock}s).",
                    metadata={"ip": client_ip, "retryAfterSeconds": new_lock},
                )
                auth_error = HTTPException(
                    status_code=429,
                    detail=f"Too many failed login attempts. Locked for {new_lock}s.",
                    headers={"Retry-After": str(new_lock)},
                )
            else:
                auth_error = HTTPException(status_code=401, detail="Invalid PIN credentials.")
        else:
            await rate_limiter.clear_staff_failures(throttle_keys)
            token_bundle = await _issue_session_tokens(
                db, rest=rest, user=matched, device_id=body.device_id, settings=settings
            )
            await append_audit_log(
                db,
                restaurant_id=rest.id,
                category="auth",
                action="LOGIN_PIN" if username else "LOGIN_QUICK_PIN",
                message=f"{matched.display_name} signed in via PIN.",
                user_id=str(matched.id),
                user_name=matched.display_name,
                user_role=matched.role,
                device_id=body.device_id.strip() or "cloud",
                metadata={"ip": client_ip},
            )

    if auth_error is not None:
        raise auth_error
    return token_bundle


@router.post("/auth/login")
async def login_with_password(
    body: PasswordLoginRequest,
    request: Request,
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    client_ip = extract_client_ip(request.headers, request.client.host if request.client else None)
    username = body.username.strip().lower()
    throttle_keys = [
        f"pw_ip:{body.restaurant_id}:{client_ip}",
        f"pw_acct:{body.restaurant_id}:{client_ip}:{username}",
    ]

    locked = await rate_limiter.check_staff_lockout(throttle_keys)
    if locked is not None:
        raise HTTPException(
            status_code=429,
            detail=f"Too many failed login attempts. Try again in {locked}s.",
            headers={"Retry-After": str(locked)},
        )

    session_maker = get_session_maker(request)
    async with with_public_lookup(session_maker) as pub_db:
        rest_res = await pub_db.execute(
            select(Restaurant).where(Restaurant.id == body.restaurant_id)
        )
        rest = rest_res.scalar_one_or_none()
    if rest is None:
        raise HTTPException(status_code=404, detail="Restaurant not found.")

    async with with_tenant(session_maker, rest.id) as db:
        u_res = await db.execute(
            select(User).where(
                User.is_active.is_(True), func.lower(User.username) == username
            )
        )
        candidate = u_res.scalar_one_or_none()
        pw_error: HTTPException | None = None
        token_bundle: dict[str, Any] = {}
        if candidate is None or not await verify_secret_async(
            body.password, candidate.password_hash, settings
        ):
            await append_audit_log(
                db,
                restaurant_id=rest.id,
                category="auth",
                severity="warning",
                action="LOGIN_FAILED",
                message=f"Failed password login attempt for {username} from {client_ip}.",
                device_id=body.device_id.strip() or "unknown",
                metadata={"ip": client_ip, "username": username},
            )
            new_lock = await rate_limiter.record_staff_failure(
                throttle_keys,
                max_failures=settings.staff_auth_max_failures,
                window_seconds=settings.staff_auth_window_seconds,
            )
            if new_lock is not None:
                await append_audit_log(
                    db,
                    restaurant_id=rest.id,
                    category="auth",
                    severity="critical",
                    action="AUTH_LOCKOUT_TRIGGERED",
                    message=f"Brute-force lockout triggered for {client_ip} ({new_lock}s).",
                    metadata={"ip": client_ip, "retryAfterSeconds": new_lock},
                )
                pw_error = HTTPException(
                    status_code=429,
                    detail=f"Too many failed login attempts. Locked for {new_lock}s.",
                    headers={"Retry-After": str(new_lock)},
                )
            else:
                pw_error = HTTPException(status_code=401, detail="Invalid username or password.")
        else:
            await rate_limiter.clear_staff_failures(throttle_keys)
            token_bundle = await _issue_session_tokens(
                db, rest=rest, user=candidate, device_id=body.device_id, settings=settings
            )
            await append_audit_log(
                db,
                restaurant_id=rest.id,
                category="auth",
                action="LOGIN_PASSWORD",
                message=f"{candidate.display_name} signed in via password.",
                user_id=str(candidate.id),
                user_name=candidate.display_name,
                user_role=candidate.role,
                device_id=body.device_id.strip() or "cloud",
                metadata={"ip": client_ip},
            )

    if pw_error is not None:
        raise pw_error
    return token_bundle


@router.post("/auth/owner-login")
async def login_owner_direct(
    body: OwnerLoginRequest,
    request: Request,
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    client_ip = extract_client_ip(request.headers, request.client.host if request.client else None)
    email_lower = body.email.strip().lower()
    throttle_keys = [
        f"owner_ip:{client_ip}",
        f"owner_acct:{client_ip}:{email_lower}",
    ]

    locked = await rate_limiter.check_staff_lockout(throttle_keys)
    if locked is not None:
        raise HTTPException(
            status_code=429,
            detail=f"Too many failed login attempts. Try again in {locked}s.",
            headers={"Retry-After": str(locked)},
        )

    session_maker = get_session_maker(request)
    async with with_public_lookup(session_maker) as pub_db:
        rest = (
            await pub_db.execute(
                select(Restaurant).where(func.lower(Restaurant.owner_email) == email_lower)
            )
        ).scalar_one_or_none()

    if rest is None:
        await verify_dummy_secret_async(body.password, settings)
        new_lock = await rate_limiter.record_staff_failure(
            throttle_keys,
            max_failures=settings.staff_auth_max_failures,
            window_seconds=settings.staff_auth_window_seconds,
        )
        if new_lock is not None:
            raise HTTPException(
                status_code=429,
                detail=f"Too many failed login attempts. Locked for {new_lock}s.",
                headers={"Retry-After": str(new_lock)},
            )
        raise HTTPException(status_code=401, detail="Invalid email or password.")

    eff_sub = effective_subscription_status(
        rest.subscription_status,
        rest.subscription_expires_at,
        rest.grace_until,
    )

    eff_device_id = body.device_id.strip() or f"dev-{uuid.uuid4()}"
    login_error: HTTPException | None = None
    result_bundle: dict[str, Any] = {}

    async with with_tenant(session_maker, rest.id) as db:
        owner = (
            await db.execute(
                select(User).where(
                    User.is_active.is_(True),
                    User.is_owner.is_(True),
                    func.lower(User.email) == email_lower,
                )
            )
        ).scalar_one_or_none()

        if owner is None or not await verify_secret_async(
            body.password, owner.password_hash, settings
        ):
            await append_audit_log(
                db,
                restaurant_id=rest.id,
                category="auth",
                severity="warning",
                action="OWNER_LOGIN_FAILED",
                message=f"Failed owner login attempt for {email_lower} from {client_ip}.",
                device_id=eff_device_id,
                metadata={"ip": client_ip, "email": email_lower},
            )
            new_lock = await rate_limiter.record_staff_failure(
                throttle_keys,
                max_failures=settings.staff_auth_max_failures,
                window_seconds=settings.staff_auth_window_seconds,
            )
            if new_lock is not None:
                await append_audit_log(
                    db,
                    restaurant_id=rest.id,
                    category="auth",
                    severity="critical",
                    action="AUTH_LOCKOUT_TRIGGERED",
                    message=f"Brute-force lockout triggered for {client_ip} ({new_lock}s).",
                    metadata={"ip": client_ip, "retryAfterSeconds": new_lock},
                )
                login_error = HTTPException(
                    status_code=429,
                    detail=f"Too many failed login attempts. Locked for {new_lock}s.",
                    headers={"Retry-After": str(new_lock)},
                )
            else:
                login_error = HTTPException(status_code=401, detail="Invalid email or password.")
        else:
            dev = (
                await db.execute(
                    select(PairedDevice).where(PairedDevice.device_id == eff_device_id)
                )
            ).scalar_one_or_none()
            now = datetime.now(UTC)
            if dev is None:
                dev = PairedDevice(
                    restaurant_id=rest.id,
                    device_id=eff_device_id,
                    name=body.device_name.strip() or "POS Terminal",
                    platform=body.platform.strip() or "unknown",
                    last_seen_at=now,
                )
                db.add(dev)
            else:
                if dev.revoked_at is not None:
                    raise HTTPException(
                        status_code=403,
                        detail="This terminal ID was revoked. Contact your administrator.",
                    )
                dev.name = body.device_name.strip() or dev.name
                dev.platform = body.platform.strip() or dev.platform
                dev.last_seen_at = now

            rest_tx = (
                await db.execute(select(Restaurant).where(Restaurant.id == rest.id))
            ).scalar_one()
            if rest_tx.onboarding_step == "registered":
                rest_tx.onboarding_step = "device_paired"

            await rate_limiter.clear_staff_failures(throttle_keys)
            token_bundle = await _issue_session_tokens(
                db, rest=rest_tx, user=owner, device_id=eff_device_id, settings=settings
            )
            users_res = await db.execute(
                select(User).where(User.is_active.is_(True)).order_by(User.username.asc())
            )
            staff_list = [_staff_directory_entry(u) for u in users_res.scalars().all()]

            await append_audit_log(
                db,
                restaurant_id=rest.id,
                category="auth",
                action="OWNER_LOGIN",
                message=f"Owner {owner.display_name} signed in and paired {dev.name}.",
                user_id=str(owner.id),
                user_name=owner.display_name,
                user_role=owner.role,
                device_id=eff_device_id,
                metadata={"ip": client_ip, "platform": dev.platform},
            )
            rest_payload = serialize_restaurant_public(rest_tx, include_admin_fields=True)
            rest_payload["subscription_status"] = eff_sub
            result_bundle = {
                **token_bundle,
                "device_id": eff_device_id,
                "pairing_code": rest_tx.pairing_code,
                "subscription_status": eff_sub,
                "restaurant": rest_payload,
                "staff_directory": staff_list,
            }

    if login_error is not None:
        raise login_error
    return result_bundle


@router.post("/auth/refresh")
async def refresh_access_token(
    body: RefreshRequest,
    request: Request,
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    claims = decode_refresh_token(body.refresh_token, settings)
    if claims is None:
        raise HTTPException(status_code=401, detail="Invalid or expired refresh token.")

    rid = uuid.UUID(str(claims["rid"]))
    uid = uuid.UUID(str(claims["sub"]))
    jti = uuid.UUID(str(claims["jti"]))
    fid = uuid.UUID(str(claims["fid"]))
    token_device = str(claims.get("did") or "")
    presented_hash = hash_token_sha256(body.refresh_token)
    session_maker = get_session_maker(request)
    reuse_detected = False

    async with with_tenant(session_maker, rid) as db:
        rt_res = await db.execute(
            select(RefreshToken).where(RefreshToken.jti == jti).with_for_update()
        )
        rt = rt_res.scalar_one_or_none()
        now = datetime.now(UTC)

        if rt is None or rt.token_hash != presented_hash:
            raise HTTPException(status_code=401, detail="Refresh token not recognized.")

        if rt.used_at is not None or rt.revoked_at is not None:
            # Refresh token reuse detection -> revoke entire token family!
            reuse_detected = True
            await db.execute(
                update(RefreshToken)
                .where(RefreshToken.family_id == fid, RefreshToken.revoked_at.is_(None))
                .values(revoked_at=now)
            )
            await append_audit_log(
                db,
                restaurant_id=rid,
                category="auth",
                severity="critical",
                action="REFRESH_TOKEN_REUSE_DETECTED",
                message="Detected refresh token reuse; revoked entire token family.",
                user_id=str(uid),
                metadata={"familyId": str(fid)},
            )
        elif rt.expires_at <= now:
            raise HTTPException(status_code=401, detail="Refresh token expired.")
        else:
            rest_res = await db.execute(select(Restaurant).where(Restaurant.id == rid))
            rest = rest_res.scalar_one_or_none()
            u_res = await db.execute(select(User).where(User.id == uid))
            user = u_res.scalar_one_or_none()
            if (
                rest is None
                or effective_subscription_status(
                    rest.subscription_status,
                    rest.subscription_expires_at,
                    rest.grace_until,
                )
                == "suspended"
                or user is None
                or not user.is_active
            ):
                raise HTTPException(status_code=401, detail="User or restaurant is inactive.")

            rt.used_at = now
            eff_device = (body.device_id or token_device or "cloud").strip()
            access_token, _, access_exp = create_access_token(
                user_id=user.id,
                restaurant_id=rid,
                role=user.role,
                device_id=eff_device,
                settings=settings,
            )
            next_refresh, next_jti, _, next_ref_exp = create_refresh_token(
                user_id=user.id,
                restaurant_id=rid,
                device_id=eff_device,
                family_id=fid,
                settings=settings,
            )
            db.add(
                RefreshToken(
                    jti=next_jti,
                    family_id=fid,
                    restaurant_id=rid,
                    user_id=user.id,
                    device_id=eff_device,
                    token_hash=hash_token_sha256(next_refresh),
                    expires_at=next_ref_exp,
                )
            )
            result = {
                "ok": True,
                "access_token": access_token,
                "token": access_token,
                "refresh_token": next_refresh,
                "token_type": "bearer",
                "expires_at": access_exp.isoformat(),
                "refresh_expires_at": next_ref_exp.isoformat(),
            }

    if reuse_detected:
        await ws_hub.disconnect_staff_by_user(rid, uid, code=4003, reason="Refresh token reuse")
        raise HTTPException(status_code=401, detail="Token reuse detected; session revoked.")

    return result


@router.post("/auth/logout")
async def logout(
    request: Request,
    body: LogoutRequest | None = None,
    staff: StaffPrincipal = Depends(get_current_staff),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    await rate_limiter.revoke_jti(
        staff.jti, ttl_seconds=settings.access_token_minutes * 60 + 120
    )
    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        now = datetime.now(UTC)
        if body and body.refresh_token:
            claims = decode_refresh_token(body.refresh_token, settings)
            if claims and claims.get("rid") == str(staff.restaurant_id):
                await db.execute(
                    update(RefreshToken)
                    .where(
                        RefreshToken.family_id == uuid.UUID(str(claims["fid"])),
                        RefreshToken.revoked_at.is_(None),
                    )
                    .values(revoked_at=now)
                )
        elif staff.device_id:
            await db.execute(
                update(RefreshToken)
                .where(
                    RefreshToken.user_id == staff.user_id,
                    RefreshToken.device_id == staff.device_id,
                    RefreshToken.revoked_at.is_(None),
                )
                .values(revoked_at=now)
            )
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="auth",
            action="LOGOUT",
            message=f"{staff.display_name} signed out.",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            device_id=staff.device_id or "cloud",
        )

    await ws_hub.disconnect_staff_by_jti(
        staff.restaurant_id, staff.jti, code=4003, reason="Signed out"
    )
    return {"ok": True}


@router.get("/auth/sessions")
async def list_staff_sessions(
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> list[dict[str, Any]]:
    if staff.role != "admin" and not has_permission(staff, "canManageLanAndBackups"):
        raise HTTPException(status_code=403, detail="Insufficient permissions.")
    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        now = datetime.now(UTC)
        res = await db.execute(
            select(RefreshToken, User)
            .join(User, User.id == RefreshToken.user_id)
            .where(
                RefreshToken.revoked_at.is_(None),
                RefreshToken.used_at.is_(None),
                RefreshToken.expires_at > now,
            )
            .order_by(RefreshToken.created_at.desc())
        )
        return [
            {
                "jti": str(rt.jti),
                "user_id": str(rt.user_id),
                "username": user.username,
                "display_name": user.display_name,
                "role": user.role,
                "device_id": rt.device_id,
                "created_at": rt.created_at.astimezone(UTC).isoformat(),
                "expires_at": rt.expires_at.astimezone(UTC).isoformat(),
            }
            for rt, user in res.all()
        ]


@router.delete("/auth/sessions/{jti}")
async def revoke_staff_session(
    jti: uuid.UUID,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    if staff.role != "admin" and not has_permission(staff, "canManageLanAndBackups"):
        raise HTTPException(status_code=403, detail="Insufficient permissions.")
    session_maker = get_session_maker(request)
    target_user_id: uuid.UUID | None = None
    target_device_id: str | None = None

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        rt_res = await db.execute(select(RefreshToken).where(RefreshToken.jti == jti))
        rt = rt_res.scalar_one_or_none()
        if rt is None:
            raise HTTPException(status_code=404, detail="Session not found.")
        now = datetime.now(UTC)
        await db.execute(
            update(RefreshToken)
            .where(RefreshToken.family_id == rt.family_id, RefreshToken.revoked_at.is_(None))
            .values(revoked_at=now)
        )
        u_res = await db.execute(select(User).where(User.id == rt.user_id))
        target_user = u_res.scalar_one_or_none()
        if target_user is not None:
            target_user.token_revoked_after = now
            target_user_id = target_user.id
        target_device_id = rt.device_id
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="auth",
            severity="warning",
            action="STAFF_SESSION_REVOKED",
            message=f"{staff.display_name} revoked session {jti}.",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"revokedJti": str(jti), "targetUserId": str(rt.user_id)},
        )

    await rate_limiter.revoke_jti(str(jti), ttl_seconds=3600)
    if target_device_id:
        await ws_hub.disconnect_staff_by_device(
            staff.restaurant_id, target_device_id, code=4003, reason="Session revoked"
        )
    elif target_user_id:
        await ws_hub.disconnect_staff_by_user(
            staff.restaurant_id, target_user_id, code=4003, reason="Session revoked"
        )
    return {"revoked_jti": str(jti)}
