from __future__ import annotations

import hmac
import logging
import uuid
from datetime import UTC, datetime, timedelta
from decimal import Decimal
from typing import Any, Literal

from fastapi import APIRouter, Depends, HTTPException, Request, status
from pydantic import AliasChoices, BaseModel, ConfigDict, Field
from sqlalchemy import select, update

from app.config import Settings, get_settings
from app.core.audit_chain import append_audit_log
from app.core.cors_cache import dynamic_cors_cache
from app.core.deps import get_session_maker
from app.core.sync_helper import record_sync_event, serialize_restaurant_public
from app.core.url_validation import extract_origin, validate_custom_menu_url
from app.db.models import Restaurant, TenantSubscription
from app.db.session import with_public_lookup, with_tenant
from app.ws.hub import ws_hub


async def require_platform_admin(
    request: Request,
    settings: Settings = Depends(get_settings),
) -> None:
    expected = settings.platform_admin_api_key.strip()
    if not expected:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Platform admin API is disabled.",
        )
    provided = request.headers.get("x-platform-admin-key", "").strip()
    if not provided or not hmac.compare_digest(provided.encode("utf-8"), expected.encode("utf-8")):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Invalid platform admin credentials.",
        )


router = APIRouter(
    prefix="/api/v1/platform",
    tags=["platform_admin"],
    dependencies=[Depends(require_platform_admin)],
)


class PlatformMenuUrlUpdateRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    custom_menu_url: str | None = Field(
        default=None,
        max_length=300,
        validation_alias=AliasChoices("custom_menu_url", "customMenuUrl"),
    )
    menu_url_mode: str | None = Field(
        default=None,
        pattern=r"^(platform_default|custom_cloudflare)$",
        validation_alias=AliasChoices("menu_url_mode", "menuUrlMode"),
    )
    onboarding_step: str | None = Field(
        default=None,
        pattern=r"^(registered|device_paired|menu_linked|live)$",
        validation_alias=AliasChoices("onboarding_step", "onboardingStep"),
    )


class PlatformSubscriptionRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    plan_code: str = Field(
        min_length=2,
        max_length=64,
        validation_alias=AliasChoices("plan_code", "planCode"),
    )
    plan_tier: str | None = Field(
        default=None,
        pattern=r"^(trial|starter|pro|enterprise)$",
        validation_alias=AliasChoices("plan_tier", "planTier"),
    )
    payment_provider: str = Field(
        default="manual_upi",
        min_length=2,
        max_length=32,
        validation_alias=AliasChoices("payment_provider", "paymentProvider"),
    )
    provider_ref: str = Field(
        default="",
        max_length=128,
        validation_alias=AliasChoices("provider_ref", "providerRef"),
    )
    amount_inr: Decimal = Field(
        default=Decimal("0.00"),
        ge=0,
        le=10000000,
        validation_alias=AliasChoices("amount_inr", "amountInr"),
    )
    ends_at: datetime = Field(validation_alias=AliasChoices("ends_at", "endsAt"))
    grace_days: int = Field(default=7, ge=0, le=90)
    notes: str = Field(default="", max_length=300)


class PlatformStatusUpdateRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    status: Literal["active", "grace", "suspended"]
    grace_days: int | None = Field(
        default=None,
        ge=0,
        le=90,
        validation_alias=AliasChoices("grace_days", "graceDays"),
    )
    notes: str = Field(default="", max_length=300)


def _serialize_platform_restaurant(rest: Restaurant) -> dict[str, Any]:
    out = serialize_restaurant_public(rest, include_admin_fields=True)
    out["owner_phone"] = rest.owner_phone
    out["allowed_menu_origins"] = list(rest.allowed_menu_origins or [])
    out["subscription_expires_at"] = (
        rest.subscription_expires_at.astimezone(UTC).isoformat()
        if rest.subscription_expires_at
        else None
    )
    out["grace_until"] = (
        rest.grace_until.astimezone(UTC).isoformat() if rest.grace_until else None
    )
    out["created_at"] = rest.created_at.astimezone(UTC).isoformat()
    return out


def _infer_plan_tier(plan_code: str) -> str:
    lowered = plan_code.strip().lower()
    if "enterprise" in lowered:
        return "enterprise"
    if "pro" in lowered:
        return "pro"
    if "starter" in lowered:
        return "starter"
    return "trial"


@router.get("/restaurants")
async def list_platform_restaurants(request: Request) -> list[dict[str, Any]]:
    session_maker = get_session_maker(request)
    async with with_public_lookup(session_maker) as pub_db:
        rows = (
            await pub_db.execute(select(Restaurant).order_by(Restaurant.created_at.desc()))
        ).scalars().all()
        return [_serialize_platform_restaurant(r) for r in rows]


@router.get("/restaurants/{restaurant_id}")
async def get_platform_restaurant(
    restaurant_id: uuid.UUID,
    request: Request,
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, restaurant_id) as db:
        rest = (
            await db.execute(select(Restaurant).where(Restaurant.id == restaurant_id))
        ).scalar_one_or_none()
        if rest is None:
            raise HTTPException(status_code=404, detail="Restaurant not found.")
        return _serialize_platform_restaurant(rest)


@router.patch("/restaurants/{restaurant_id}/status")
async def update_restaurant_status(
    restaurant_id: uuid.UUID,
    body: PlatformStatusUpdateRequest,
    request: Request,
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    now = datetime.now(UTC)
    ev_seq: int | None = None
    async with with_tenant(session_maker, restaurant_id) as db:
        rest = (
            await db.execute(
                select(Restaurant).where(Restaurant.id == restaurant_id).with_for_update()
            )
        ).scalar_one_or_none()
        if rest is None:
            raise HTTPException(status_code=404, detail="Restaurant not found.")

        prev_status = rest.subscription_status
        rest.subscription_status = body.status
        if body.grace_days is not None:
            rest.grace_until = now + timedelta(days=body.grace_days)
        elif body.status == "grace" and (rest.grace_until is None or rest.grace_until <= now):
            rest.grace_until = now + timedelta(days=7)

        await db.flush()
        await append_audit_log(
            db,
            restaurant_id=restaurant_id,
            category="lanServer",
            action="PLATFORM_STATUS_UPDATED",
            message=f"Platform admin updated subscription status {prev_status} -> {body.status}.",
            user_id="platform-admin",
            user_name="Platform Admin",
            user_role="platform",
            metadata={"previousStatus": prev_status, "status": body.status, "notes": body.notes},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=restaurant_id,
            event_type="FULL_RELOAD",
            audience="all_tenant",
            payload={},
        )
        ev_seq = ev.event_seq
        out = _serialize_platform_restaurant(rest)

    if ev_seq is not None:
        await ws_hub.publish_tenant_event(
            restaurant_id=restaurant_id,
            event_type="FULL_RELOAD",
            payload={},
            audience="all_tenant",
            event_seq=ev_seq,
        )
    return out


@router.patch("/restaurants/{restaurant_id}/menu-url")
async def set_restaurant_menu_url(
    restaurant_id: uuid.UUID,
    body: PlatformMenuUrlUpdateRequest,
    request: Request,
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    ev_seq: int | None = None
    async with with_tenant(session_maker, restaurant_id) as db:
        rest = (
            await db.execute(
                select(Restaurant).where(Restaurant.id == restaurant_id).with_for_update()
            )
        ).scalar_one_or_none()
        if rest is None:
            raise HTTPException(status_code=404, detail="Restaurant not found.")

        prev_custom_url = rest.custom_menu_url
        prev_menu_mode = rest.menu_url_mode

        pub_origins: list[str] = []
        if settings.public_order_base_url.strip():
            try:
                pub_origins.append(extract_origin(settings.public_order_base_url))
            except ValueError:
                logging.getLogger(__name__).debug("Skipping invalid public_order_base_url")

        if body.custom_menu_url is not None:
            raw = body.custom_menu_url.strip()
            if raw == "":
                rest.custom_menu_url = None
                rest.allowed_menu_origins = pub_origins
                if body.menu_url_mode is None:
                    rest.menu_url_mode = "platform_default"
            else:
                try:
                    normalized_url, custom_origin = validate_custom_menu_url(raw)
                except ValueError as exc:
                    raise HTTPException(status_code=422, detail=str(exc)) from exc
                rest.custom_menu_url = normalized_url
                rest.allowed_menu_origins = list(dict.fromkeys([custom_origin, *pub_origins]))
                if body.menu_url_mode is None:
                    rest.menu_url_mode = "custom_cloudflare"

        if body.menu_url_mode is not None:
            if (
                body.menu_url_mode == "custom_cloudflare"
                and not (rest.custom_menu_url or "").strip()
            ):
                raise HTTPException(
                    status_code=422,
                    detail="custom_menu_url is required when enabling custom_cloudflare mode.",
                )
            rest.menu_url_mode = body.menu_url_mode

        if body.onboarding_step is not None:
            rest.onboarding_step = body.onboarding_step
        elif (
            rest.custom_menu_url
            and rest.menu_url_mode == "custom_cloudflare"
            and rest.onboarding_step in {"registered", "device_paired"}
        ):
            rest.onboarding_step = "menu_linked"

        await db.flush()
        await append_audit_log(
            db,
            restaurant_id=restaurant_id,
            category="lanServer",
            action="PLATFORM_MENU_URL_UPDATED",
            message=f"Platform admin updated menu URL mode to {rest.menu_url_mode}.",
            user_id="platform-admin",
            user_name="Platform Admin",
            user_role="platform",
            metadata={"menuUrlMode": rest.menu_url_mode, "customMenuUrl": rest.custom_menu_url},
        )
        if rest.custom_menu_url != prev_custom_url or rest.menu_url_mode != prev_menu_mode:
            ev = await record_sync_event(
                db,
                restaurant_id=restaurant_id,
                event_type="FULL_RELOAD",
                audience="all_tenant",
                payload={},
            )
            ev_seq = ev.event_seq
        out = _serialize_platform_restaurant(rest)

    await dynamic_cors_cache.invalidate_all()
    if ev_seq is not None:
        await ws_hub.publish_tenant_event(
            restaurant_id=restaurant_id,
            event_type="FULL_RELOAD",
            payload={},
            audience="all_tenant",
            event_seq=ev_seq,
        )
    return out


@router.post("/restaurants/{restaurant_id}/subscription")
async def activate_restaurant_subscription(
    restaurant_id: uuid.UUID,
    body: PlatformSubscriptionRequest,
    request: Request,
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    now = datetime.now(UTC)
    ends_at = (
        body.ends_at.astimezone(UTC)
        if body.ends_at.tzinfo is not None
        else body.ends_at.replace(tzinfo=UTC)
    )
    if ends_at <= now:
        raise HTTPException(status_code=422, detail="Subscription ends_at must be in the future.")

    tier = body.plan_tier or _infer_plan_tier(body.plan_code)
    grace_until = ends_at + timedelta(days=body.grace_days)

    async with with_tenant(session_maker, restaurant_id) as db:
        rest = (
            await db.execute(
                select(Restaurant).where(Restaurant.id == restaurant_id).with_for_update()
            )
        ).scalar_one_or_none()
        if rest is None:
            raise HTTPException(status_code=404, detail="Restaurant not found.")

        await db.execute(
            update(TenantSubscription)
            .where(TenantSubscription.status == "active")
            .values(status="expired")
        )

        sub = TenantSubscription(
            id=uuid.uuid4(),
            restaurant_id=restaurant_id,
            plan_code=body.plan_code.strip(),
            status="active",
            payment_provider=body.payment_provider.strip(),
            provider_ref=body.provider_ref.strip(),
            amount_inr=body.amount_inr,
            starts_at=now,
            ends_at=ends_at,
            notes=body.notes.strip(),
        )
        db.add(sub)

        rest.subscription_status = "active"
        rest.plan_tier = tier
        rest.subscription_expires_at = ends_at
        rest.grace_until = grace_until

        await db.flush()
        await append_audit_log(
            db,
            restaurant_id=restaurant_id,
            category="billing",
            action="SUBSCRIPTION_ACTIVATED",
            message=f"Activated {sub.plan_code} ({tier}) until {ends_at.date().isoformat()}.",
            user_id="platform-admin",
            user_name="Platform Admin",
            user_role="platform",
            metadata={
                "planCode": sub.plan_code,
                "planTier": tier,
                "paymentProvider": sub.payment_provider,
                "amountInr": float(sub.amount_inr),
            },
        )
        rest_out = _serialize_platform_restaurant(rest)
        sub_out = {
            "id": str(sub.id),
            "plan_code": sub.plan_code,
            "status": sub.status,
            "payment_provider": sub.payment_provider,
            "provider_ref": sub.provider_ref,
            "amount_inr": float(sub.amount_inr),
            "starts_at": sub.starts_at.astimezone(UTC).isoformat(),
            "ends_at": sub.ends_at.astimezone(UTC).isoformat() if sub.ends_at else None,
            "notes": sub.notes,
        }

    return {"restaurant": rest_out, "subscription": sub_out}
