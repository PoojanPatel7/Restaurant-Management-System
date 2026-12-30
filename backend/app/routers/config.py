from __future__ import annotations

import logging
import uuid
from datetime import UTC, datetime
from decimal import Decimal
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Request
from sqlalchemy import select, update

from app.config import Settings, get_settings
from app.core.audit_chain import append_audit_log
from app.core.cors_cache import dynamic_cors_cache
from app.core.deps import StaffPrincipal, get_current_staff, get_session_maker, has_permission
from app.core.security import generate_secret_key
from app.core.sync_helper import record_sync_event, serialize_restaurant_public
from app.core.url_validation import extract_origin, validate_custom_menu_url
from app.db.models import RefreshToken, Restaurant, User
from app.db.session import with_tenant
from app.schemas.catalog import ConfigUpdateRequest
from app.ws.hub import ws_hub

router = APIRouter(prefix="/api/v1", tags=["config"])


def _require_config_manager(staff: StaffPrincipal) -> None:
    if staff.role != "admin" and not has_permission(staff, "canManageLanAndBackups"):
        raise HTTPException(
            status_code=403, detail="Admin or Cloud Hub management permission required."
        )


def _derive_allowed_origins(custom_origin: str | None, settings: Settings) -> list[str]:
    origins: list[str] = []
    if custom_origin:
        origins.append(custom_origin)
    pub_url = settings.public_order_base_url.strip()
    if pub_url:
        try:
            pub_origin = extract_origin(pub_url)
            if pub_origin not in origins:
                origins.append(pub_origin)
        except ValueError:
            logging.getLogger(__name__).debug("Skipping invalid public_order_base_url")
    return origins


@router.get("/config")
async def get_config(
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        res = await db.execute(select(Restaurant).where(Restaurant.id == staff.restaurant_id))
        rest = res.scalar_one()
        return serialize_restaurant_public(rest, include_admin_fields=True)


@router.put("/config")
async def update_config(
    body: ConfigUpdateRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    _require_config_manager(staff)
    session_maker = get_session_maker(request)
    event_seq: int | None = None
    payload: dict[str, Any] = {}
    cors_changed = False

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        res = await db.execute(
            select(Restaurant).where(Restaurant.id == staff.restaurant_id).with_for_update()
        )
        rest = res.scalar_one()

        updates = body.model_dump(exclude_none=True)
        if "custom_menu_url" in updates:
            raw_custom = str(updates.pop("custom_menu_url") or "").strip()
            cors_changed = True
            if raw_custom == "":
                rest.custom_menu_url = None
                rest.allowed_menu_origins = _derive_allowed_origins(None, settings)
                if "menu_url_mode" not in updates:
                    rest.menu_url_mode = "platform_default"
            else:
                try:
                    normalized_url, custom_origin = validate_custom_menu_url(raw_custom)
                except ValueError as exc:
                    raise HTTPException(status_code=422, detail=str(exc)) from exc
                rest.custom_menu_url = normalized_url
                rest.allowed_menu_origins = _derive_allowed_origins(custom_origin, settings)

        if "menu_url_mode" in updates:
            mode = str(updates.pop("menu_url_mode"))
            if mode == "custom_cloudflare" and not (rest.custom_menu_url or "").strip():
                raise HTTPException(
                    status_code=422,
                    detail=(
                        "Set a valid HTTPS custom_menu_url before enabling "
                        "custom_cloudflare mode."
                    ),
                )
            rest.menu_url_mode = mode
            cors_changed = True

        for field, value in updates.items():
            if field in {"default_gst_percent", "high_ticket_verify_threshold"}:
                setattr(rest, field, Decimal(str(value)))
            elif field == "state_code":
                setattr(rest, field, str(value).strip().upper())
            else:
                setattr(rest, field, value)

        if (
            rest.custom_menu_url
            and rest.menu_url_mode == "custom_cloudflare"
            and rest.onboarding_step in {"registered", "device_paired"}
        ):
            rest.onboarding_step = "menu_linked"

        await db.flush()
        payload = serialize_restaurant_public(rest, include_admin_fields=True)
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="lanServer",
            action="CONFIG_UPDATED",
            message=f"{staff.display_name} updated restaurant configuration.",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="CONFIG_UPDATED",
            audience="all_tenant",
            payload=payload,
        )
        event_seq = ev.event_seq

    if cors_changed:
        dynamic_cors_cache.invalidate()

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="CONFIG_UPDATED",
        payload=payload,
        audience="all_tenant",
        event_seq=event_seq,
        guest_payload={
            "enable_customer_self_order": payload["enable_customer_self_order"],
            "require_waiter_qr_approval": payload["require_waiter_qr_approval"],
            "high_ticket_verify_threshold": payload["high_ticket_verify_threshold"],
            "hide_menu_when_closed": payload["hide_menu_when_closed"],
        },
        guest_broadcast=True,
    )
    return payload


@router.post("/security/rotate-qr-key")
async def rotate_qr_signing_key(
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    _require_config_manager(staff)
    session_maker = get_session_maker(request)
    event_seq: int | None = None
    new_version = 1

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        res = await db.execute(
            select(Restaurant).where(Restaurant.id == staff.restaurant_id).with_for_update()
        )
        rest = res.scalar_one()
        rest.qr_signing_secret = generate_secret_key(32)
        rest.qr_key_version = int(rest.qr_key_version) + 1
        new_version = rest.qr_key_version
        await db.flush()

        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="lanServer",
            severity="warning",
            action="QR_KEY_ROTATED",
            message=f"Rotated Table QR HMAC key to v{new_version}.",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"qrKeyVersion": new_version},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="FULL_RELOAD",
            audience="all_tenant",
            payload={},
        )
        event_seq = ev.event_seq

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="FULL_RELOAD",
        payload={},
        audience="all_tenant",
        event_seq=event_seq,
    )
    return {"qr_key_version": new_version}


@router.post("/security/revoke-all-tokens")
async def revoke_all_staff_tokens(
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    _require_config_manager(staff)
    session_maker = get_session_maker(request)
    now = datetime.now(UTC)
    user_ids: list[uuid.UUID] = []

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        await db.execute(
            update(RefreshToken)
            .where(RefreshToken.revoked_at.is_(None))
            .values(revoked_at=now)
        )
        u_res = await db.execute(select(User))
        for u in u_res.scalars().all():
            u.token_revoked_after = now
            user_ids.append(u.id)

        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="auth",
            severity="critical",
            action="TOKENS_REVOKED",
            message=f"{staff.display_name} revoked all staff tokens.",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
        )

    for uid in user_ids:
        await ws_hub.disconnect_staff_by_user(
            staff.restaurant_id, uid, code=4003, reason="All staff tokens revoked"
        )
    return {"revoked_user_count": len(user_ids)}
