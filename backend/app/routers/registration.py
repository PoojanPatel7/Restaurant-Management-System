from __future__ import annotations

import re
import secrets
import uuid
from datetime import UTC, datetime, timedelta
from decimal import Decimal
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Request, status
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError

from app.config import Settings, get_settings
from app.core.audit_chain import append_audit_log
from app.core.deps import get_session_maker
from app.core.rate_limit import extract_client_ip, rate_limiter
from app.core.security import (
    WEAK_TABLE_PINS,
    default_permissions_for_role,
    generate_secret_key,
    hash_secret_async,
)
from app.core.sync_helper import serialize_restaurant_public, serialize_user_public
from app.core.turnstile import verify_turnstile_if_required
from app.db.models import (
    MenuCategory,
    PairedDevice,
    Restaurant,
    RestaurantCounter,
    RestaurantTable,
    TenantSubscription,
    User,
)
from app.db.session import with_public_lookup, with_tenant
from app.routers.auth import _issue_session_tokens
from app.schemas.auth import PublicRegisterRequest

router = APIRouter(prefix="/api/v1/public", tags=["registration"])

_EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
_GSTIN_RE = re.compile(r"^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$")
_CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"


def _slugify_name(name: str) -> str:
    slug = re.sub(r"[^a-z0-9]+", "-", name.strip().lower()).strip("-")
    slug = slug[:40].strip("-")
    return slug or "restaurant"


def _city_prefix(city: str) -> str:
    letters = re.sub(r"[^A-Za-z]", "", city.strip()).upper()
    if len(letters) >= 3:
        return letters[:3]
    return (letters + "IND")[:3]


def _random_code_suffix(length: int = 4) -> str:
    return "".join(secrets.choice(_CODE_ALPHABET) for _ in range(length))


async def _allocate_unique_slug_and_code(
    session_maker: Any,
    *,
    restaurant_name: str,
    city: str,
) -> tuple[str, str]:
    base_slug = _slugify_name(restaurant_name)
    prefix = _city_prefix(city)

    async with with_public_lookup(session_maker) as pub_db:
        slug_candidate = base_slug
        for attempt in range(10):
            exists = (
                await pub_db.execute(
                    select(Restaurant.id).where(
                        func.lower(Restaurant.slug) == slug_candidate.lower()
                    )
                )
            ).scalar_one_or_none()
            if exists is None:
                break
            slug_candidate = f"{base_slug}-{secrets.token_hex(2)}"
            if attempt == 9:
                slug_candidate = f"{base_slug}-{uuid.uuid4().hex[:6]}"

        pairing_candidate = f"PG-{prefix}-{_random_code_suffix(4)}"
        for attempt in range(10):
            exists_code = (
                await pub_db.execute(
                    select(Restaurant.id).where(
                        func.upper(Restaurant.pairing_code) == pairing_candidate.upper()
                    )
                )
            ).scalar_one_or_none()
            if exists_code is None:
                break
            pairing_candidate = f"PG-{prefix}-{_random_code_suffix(4 if attempt < 6 else 5)}"

    return slug_candidate, pairing_candidate


@router.post("/register", status_code=201)
async def register_restaurant(
    body: PublicRegisterRequest,
    request: Request,
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    client_ip = extract_client_ip(request.headers, request.client.host if request.client else None)
    retry_after = await rate_limiter.check_rate_limit(
        f"register:{client_ip}", max_requests=5, window_seconds=3600
    )
    if retry_after is not None:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail=f"Too many registrations from this network. Retry in {retry_after}s.",
            headers={"Retry-After": str(retry_after)},
        )

    await verify_turnstile_if_required(
        body.turnstile_token,
        client_ip,
        settings,
        missing_detail="Human verification check is required for registration.",
    )

    email_norm = body.email.strip().lower()
    if not _EMAIL_RE.match(email_norm):
        raise HTTPException(status_code=422, detail="Please enter a valid email address.")

    pin_clean = body.pin.strip()
    if pin_clean in WEAK_TABLE_PINS:
        raise HTTPException(
            status_code=422,
            detail=(
                "Please choose a stronger staff PIN "
                "(avoid sequential or repeated digits like 1234)."
            ),
        )

    gstin_clean = body.gstin.strip().upper()
    if gstin_clean and not _GSTIN_RE.match(gstin_clean):
        raise HTTPException(
            status_code=422,
            detail="Invalid Indian GSTIN format (expected 15-character GSTIN).",
        )

    city_clean = body.city.strip() or "Ahmedabad"
    state_code_clean = (
        body.state_code.strip().upper()
        if body.state_code
        else (gstin_clean[:2] if gstin_clean else "24")
    )
    phone_clean = body.phone.strip()
    rest_name = body.restaurant_name.strip()
    owner_name = body.owner_name.strip()

    session_maker = get_session_maker(request)
    async with with_public_lookup(session_maker) as pub_db:
        existing_email = (
            await pub_db.execute(
                select(Restaurant.id).where(func.lower(Restaurant.owner_email) == email_norm)
            )
        ).scalar_one_or_none()
        if existing_email is not None:
            raise HTTPException(
                status_code=409,
                detail="An account with this email is already registered.",
            )

    slug, pairing_code = await _allocate_unique_slug_and_code(
        session_maker, restaurant_name=rest_name, city=city_clean
    )

    now = datetime.now(UTC)
    trial_expires = now + timedelta(days=14)
    grace_until = now + timedelta(days=21)
    rest_id = uuid.uuid4()
    eff_device_id = body.device_id.strip() or f"web-{uuid.uuid4().hex[:12]}"

    try:
        async with with_tenant(session_maker, rest_id) as db:
            rest = Restaurant(
                id=rest_id,
                slug=slug,
                pairing_code=pairing_code,
                name=rest_name,
                owner_name=owner_name,
                email=email_norm,
                phone=phone_clean,
                gstin=gstin_clean,
                owner_email=email_norm,
                owner_phone=phone_clean,
                city=city_clean,
                state_code=state_code_clean,
                qr_signing_secret=generate_secret_key(32),
                qr_key_version=1,
                subscription_status="trial",
                subscription_expires_at=trial_expires,
                grace_until=grace_until,
                plan_tier="trial",
                onboarding_step="registered",
                menu_url_mode="platform_default",
                allowed_menu_origins=[],
            )
            db.add(rest)
            db.add(RestaurantCounter(restaurant_id=rest_id))
            await db.flush()

            owner = User(
                id=uuid.uuid4(),
                restaurant_id=rest_id,
                username="admin",
                display_name=owner_name,
                role="admin",
                email=email_norm,
                is_owner=True,
                pin_hash=await hash_secret_async(pin_clean, settings),
                password_hash=await hash_secret_async(body.password, settings),
                permissions=default_permissions_for_role("admin"),
                is_active=True,
            )
            db.add(owner)

            db.add(
                TenantSubscription(
                    id=uuid.uuid4(),
                    restaurant_id=rest_id,
                    plan_code="free_trial",
                    status="active",
                    payment_provider="trial",
                    provider_ref="",
                    amount_inr=Decimal("0.00"),
                    starts_at=now,
                    ends_at=trial_expires,
                    notes="14-day self-serve trial",
                )
            )

            if body.device_id.strip():
                db.add(
                    PairedDevice(
                        restaurant_id=rest_id,
                        device_id=eff_device_id,
                        name=body.device_name.strip() or "Web Owner Dashboard",
                        platform=body.platform.strip() or "web",
                        last_seen_at=now,
                    )
                )

            db.add(
                MenuCategory(
                    id=uuid.uuid4(),
                    restaurant_id=rest_id,
                    name="Starters",
                    sort_order=1,
                    is_active=True,
                )
            )

            for idx in range(1, 5):
                code = f"T0{idx}"
                db.add(
                    RestaurantTable(
                        id=uuid.uuid4(),
                        restaurant_id=rest_id,
                        code=code,
                        name=f"Table 0{idx}",
                        zone="Main Hall",
                        capacity=4,
                        qr_headline=f"Scan to Order · {code}",
                    )
                )

            await db.flush()
            token_bundle = await _issue_session_tokens(
                db,
                rest=rest,
                user=owner,
                device_id=eff_device_id,
                settings=settings,
            )
            await append_audit_log(
                db,
                restaurant_id=rest_id,
                category="auth",
                action="RESTAURANT_REGISTERED",
                message=f'Registered restaurant "{rest.name}" ({rest.slug}) for {email_norm}.',
                user_id=str(owner.id),
                user_name=owner.display_name,
                user_role=owner.role,
                device_id=eff_device_id,
                metadata={"slug": rest.slug, "city": rest.city, "ip": client_ip},
            )
            rest_payload = serialize_restaurant_public(rest, include_admin_fields=True)
            owner_payload = serialize_user_public(owner)
    except IntegrityError as exc:
        raise HTTPException(
            status_code=409,
            detail="An account with this email is already registered.",
        ) from exc

    return {
        "ok": True,
        "restaurant": rest_payload,
        "pairing_code": rest_payload["pairing_code"],
        "owner": owner_payload,
        "device_id": eff_device_id,
        "access_token": token_bundle["access_token"],
        "token": token_bundle["token"],
        "refresh_token": token_bundle["refresh_token"],
        "token_type": token_bundle["token_type"],
        "expires_at": token_bundle["expires_at"],
        "refresh_expires_at": token_bundle["refresh_expires_at"],
    }
