from __future__ import annotations

import uuid
from datetime import UTC, datetime, timedelta
from decimal import Decimal
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query, Request, Response
from sqlalchemy import func, select

from app.config import Settings, get_settings
from app.core.audit_chain import append_audit_log
from app.core.billing_engine import (
    BillingValidationError,
    compute_bill,
    resolve_authoritative_items,
)
from app.core.deps import (
    GuestPrincipal,
    effective_subscription_status,
    extract_guest_token_from_request,
    get_current_guest,
    get_session_maker,
)
from app.core.rate_limit import extract_client_ip, rate_limiter
from app.core.security import (
    create_guest_cookie_token,
    create_table_ctx_cookie,
    decode_guest_cookie_token,
    decode_table_ctx_cookie,
    encrypt_table_pin,
    generate_table_pin,
    verify_session_pin,
    verify_table_qr,
)
from app.core.sync_helper import (
    record_sync_event,
    serialize_category,
    serialize_kot,
    serialize_kot_for_guest,
    serialize_menu_item,
    serialize_pending_qr_order,
    serialize_session_for_staff,
)
from app.core.turnstile import verify_turnstile_if_required
from app.db.models import (
    KotOrder,
    MenuCategory,
    MenuItem,
    PendingQrOrder,
    Restaurant,
    RestaurantCounter,
    RestaurantTable,
    TableSession,
)
from app.db.session import with_public_lookup, with_tenant
from app.schemas.orders import (
    PublicJoinRequest,
    PublicOrderRequest,
    PublicWaiterCallRequest,
)
from app.ws.hub import ws_hub

router = APIRouter(prefix="/api/v1/public", tags=["public_qr"])


@router.get("/r/{slug}/t/{code}")
async def get_public_table_menu(
    slug: str,
    code: str,
    request: Request,
    response: Response,
    sig: str | None = Query(default=None),
    refresh: bool = Query(default=False),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    async with with_public_lookup(session_maker) as pub_db:
        rest_res = await pub_db.execute(
            select(Restaurant).where(func.lower(Restaurant.slug) == slug.strip().lower())
        )
        rest = rest_res.scalar_one_or_none()
    if rest is None:
        raise HTTPException(status_code=404, detail="Restaurant not found.")

    ctx_claims = decode_table_ctx_cookie(request.cookies.get("pg_tbl_ctx"), settings)
    ctx_sig = (
        str(ctx_claims.get("sig") or "")
        if ctx_claims
        and str(ctx_claims.get("rid")) == str(rest.id)
        and str(ctx_claims.get("code") or "").lower() == code.strip().lower()
        else ""
    )
    eff_sig = (sig or request.headers.get("x-table-sig") or ctx_sig).strip()

    async with with_tenant(session_maker, rest.id) as db:
        tbl_res = await db.execute(
            select(RestaurantTable).where(
                func.lower(RestaurantTable.code) == code.strip().lower()
            )
        )
        table = tbl_res.scalar_one_or_none()
        if table is None:
            raise HTTPException(status_code=404, detail="Table not found.")

        if not verify_table_qr(
            rest.qr_signing_secret, table.id, rest.qr_key_version, eff_sig
        ):
            raise HTTPException(
                status_code=403,
                detail="Invalid or expired table QR signature. Please scan the table QR tent.",
            )

        sess_res = await db.execute(
            select(TableSession).where(
                TableSession.table_id == table.id, TableSession.status != "closed"
            )
        )
        active_sess = sess_res.scalar_one_or_none()
        table_state = (
            "preBooked"
            if (active_sess is None and table.status == "preBooked")
            else ("free" if active_sess is None else active_sess.status)
        )

        guest_claims = decode_guest_cookie_token(
            extract_guest_token_from_request(request, settings), settings
        )
        joined = False
        kots_out: list[dict[str, Any]] = []
        pending_out: list[dict[str, Any]] = []

        if active_sess is not None:
            kots_res = await db.execute(
                select(KotOrder)
                .where(KotOrder.session_id == active_sess.session_id)
                .order_by(KotOrder.created_at.asc())
            )
            kots_rows = kots_res.scalars().all()
            if (
                guest_claims is not None
                and str(guest_claims.get("rid")) == str(rest.id)
                and str(guest_claims.get("sid")) == str(active_sess.session_id)
                and int(guest_claims.get("tv", -1)) == active_sess.token_version
            ):
                joined = True
                kots_out = [serialize_kot(k) for k in kots_rows]
                pend_res = await db.execute(
                    select(PendingQrOrder)
                    .where(PendingQrOrder.session_id == active_sess.session_id)
                    .order_by(PendingQrOrder.created_at.desc())
                )
                pending_out = [serialize_pending_qr_order(p) for p in pend_res.scalars().all()]
            else:
                kots_out = [serialize_kot_for_guest(k) for k in kots_rows]

        menu_hidden = rest.hide_menu_when_closed and active_sess is None
        if menu_hidden:
            cats_out: list[dict[str, Any]] = []
            items_out: list[dict[str, Any]] = []
        else:
            cats = (
                await db.execute(
                    select(MenuCategory)
                    .where(MenuCategory.is_active.is_(True))
                    .order_by(MenuCategory.sort_order.asc())
                )
            ).scalars().all()
            items = (
                await db.execute(
                    select(MenuItem)
                    .where(MenuItem.is_available.is_(True))
                    .order_by(MenuItem.sort_order.asc())
                )
            ).scalars().all()
            cats_out = [serialize_category(c) for c in cats]
            items_out = [serialize_menu_item(i) for i in items]

        available_tables_out: list[dict[str, Any]] = []
        if table_state == "preBooked":
            free_tbls = (
                await db.execute(
                    select(RestaurantTable)
                    .where(
                        RestaurantTable.status == "free",
                        RestaurantTable.id != table.id,
                    )
                    .order_by(RestaurantTable.code.asc())
                    .limit(16)
                )
            ).scalars().all()
            available_tables_out = [
                {
                    "code": ft.code,
                    "name": ft.name,
                    "zone": ft.zone,
                    "capacity": ft.capacity,
                }
                for ft in free_tbls
            ]

        scan_alert_payload: dict[str, Any] | None = None
        if not refresh and active_sess is None and table_state in {"free", "preBooked"}:
            scan_alert_payload = {
                "table_id": str(table.id),
                "table_code": table.code,
                "table_name": table.name,
                "zone": table.zone,
                "table_state": table_state,
            }

    if scan_alert_payload is not None:
        cooldown = await rate_limiter.check_rate_limit(
            f"qr_scan_alert:{rest.id}:{scan_alert_payload['table_id']}",
            max_requests=1,
            window_seconds=45,
        )
        if cooldown is None:
            await ws_hub.publish_tenant_event(
                restaurant_id=rest.id,
                event_type="TABLE_QR_SCANNED",
                audience="staff",
                event_seq=None,
                payload={
                    **scan_alert_payload,
                    "scanned_at": datetime.now(UTC).isoformat(),
                },
            )

    ctx_token = create_table_ctx_cookie(
        restaurant_id=rest.id,
        table_id=table.id,
        table_code=table.code,
        sig=eff_sig,
        settings=settings,
    )
    response.set_cookie(
        key="pg_tbl_ctx",
        value=ctx_token,
        httponly=True,
        secure=settings.cookie_secure,
        samesite="lax",
        path="/",
        max_age=24 * 3600,
    )

    return {
        "restaurant": {
            "id": str(rest.id),
            "slug": rest.slug,
            "name": rest.name,
            "tagline": rest.tagline,
            "logo_base64": rest.logo_base64,
            "address": rest.address,
            "phone": rest.phone,
            "gstin": rest.gstin,
            "currency_symbol": rest.currency_symbol,
            "gst_enabled_default": rest.gst_enabled_default,
            "default_gst_percent": float(rest.default_gst_percent),
            "bill_footer_note": rest.bill_footer_note,
            "enable_customer_self_order": rest.enable_customer_self_order,
            "require_waiter_qr_approval": rest.require_waiter_qr_approval,
            "high_ticket_verify_threshold": float(rest.high_ticket_verify_threshold),
        },
        "table": {
            "id": str(table.id),
            "code": table.code,
            "name": table.name,
            "zone": table.zone,
            "capacity": table.capacity,
            "status": table.status,
            "pre_booked_time": table.pre_booked_time,
            "pre_booked_note": table.pre_booked_note,
            "qr_headline": table.qr_headline,
            "qr_accent_color_hex": table.qr_accent_color_hex,
        },
        "table_state": table_state,
        "available_tables": available_tables_out,
        "menu_hidden": menu_hidden,
        "joined": joined,
        "session_id": str(active_sess.session_id) if (joined and active_sess) else None,
        "categories": cats_out,
        "items": items_out,
        "kots": kots_out,
        "pending_orders": pending_out,
    }


@router.post("/r/{slug}/t/{code}/call-waiter")
async def call_waiter_for_table(
    slug: str,
    code: str,
    body: PublicWaiterCallRequest,
    request: Request,
    sig: str | None = Query(default=None),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    async with with_public_lookup(session_maker) as pub_db:
        rest_res = await pub_db.execute(
            select(Restaurant).where(func.lower(Restaurant.slug) == slug.strip().lower())
        )
        rest = rest_res.scalar_one_or_none()
    if rest is None:
        raise HTTPException(status_code=404, detail="Restaurant not found.")

    ctx_claims = decode_table_ctx_cookie(request.cookies.get("pg_tbl_ctx"), settings)
    ctx_sig = (
        str(ctx_claims.get("sig") or "")
        if ctx_claims
        and str(ctx_claims.get("rid")) == str(rest.id)
        and str(ctx_claims.get("code") or "").lower() == code.strip().lower()
        else ""
    )
    eff_sig = (
        sig or body.sig or request.headers.get("x-table-sig") or ctx_sig or ""
    ).strip()

    async with with_tenant(session_maker, rest.id) as db:
        table = (
            await db.execute(
                select(RestaurantTable).where(
                    func.lower(RestaurantTable.code) == code.strip().lower()
                )
            )
        ).scalar_one_or_none()
        if table is None:
            raise HTTPException(status_code=404, detail="Table not found.")

        if not verify_table_qr(
            rest.qr_signing_secret, table.id, rest.qr_key_version, eff_sig
        ):
            raise HTTPException(
                status_code=403,
                detail="Invalid or expired table QR signature. Please scan the table QR tent.",
            )

        active_sess = (
            await db.execute(
                select(TableSession).where(
                    TableSession.table_id == table.id, TableSession.status != "closed"
                )
            )
        ).scalar_one_or_none()
        table_state = (
            "preBooked"
            if (active_sess is None and table.status == "preBooked")
            else ("free" if active_sess is None else active_sess.status)
        )

        clean_ref = body.order_ref.strip()[:32]
        clean_note = body.note.strip()[:200]
        clean_reason = body.reason.strip()
        called_at = datetime.now(UTC).isoformat()

        cooldown = await rate_limiter.check_rate_limit(
            f"waiter_call:{rest.id}:{table.id}",
            max_requests=1,
            window_seconds=15,
        )
        if cooldown is not None:
            return {
                "ok": True,
                "throttled": True,
                "retry_after_seconds": cooldown,
                "table_code": table.code,
                "order_ref": clean_ref,
            }

        call_payload = {
            "table_id": str(table.id),
            "table_code": table.code,
            "table_name": table.name,
            "zone": table.zone,
            "table_state": table_state,
            "order_ref": clean_ref,
            "item_count": int(body.item_count),
            "estimated_total": round(float(body.estimated_total), 2),
            "reason": clean_reason,
            "note": clean_note,
            "called_at": called_at,
        }

        await append_audit_log(
            db,
            restaurant_id=rest.id,
            category="ordersKot",
            action="WAITER_CALLED",
            message=(
                f"Table {table.code} guest called waiter"
                + (
                    f" ({clean_ref}, {body.item_count} item(s), ₹{float(body.estimated_total):.0f})"
                    if clean_ref
                    else f" ({clean_reason})"
                )
                + "."
            ),
            user_id="customer-qr",
            user_name=f"Table {table.code} Guest",
            user_role="customer",
            metadata=call_payload,
        )

    await ws_hub.publish_tenant_event(
        restaurant_id=rest.id,
        event_type="WAITER_CALLED",
        audience="staff",
        event_seq=None,
        payload=call_payload,
    )
    return {
        "ok": True,
        "throttled": False,
        "table_code": table.code,
        "order_ref": clean_ref,
        "called_at": called_at,
    }


@router.post("/r/{slug}/t/{code}/join")
async def join_table_by_slug(
    slug: str,
    code: str,
    body: PublicJoinRequest,
    request: Request,
    response: Response,
    sig: str | None = Query(default=None),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    async with with_public_lookup(session_maker) as pub_db:
        rest_res = await pub_db.execute(
            select(Restaurant).where(func.lower(Restaurant.slug) == slug.strip().lower())
        )
        rest = rest_res.scalar_one_or_none()
    if rest is None:
        raise HTTPException(status_code=404, detail="Restaurant not found.")

    ctx_claims = decode_table_ctx_cookie(request.cookies.get("pg_tbl_ctx"), settings)
    eff_sig = (
        sig
        or body.sig
        or request.headers.get("x-table-sig")
        or (ctx_claims.get("sig") if ctx_claims else "")
        or ""
    ).strip()

    return await _handle_public_join(
        rest=rest,
        table_code=code,
        table_id=None,
        eff_sig=eff_sig,
        body=body,
        request=request,
        response=response,
        settings=settings,
    )


@router.post("/tables/{table_id}/join")
async def join_table_by_id(
    table_id: uuid.UUID,
    body: PublicJoinRequest,
    request: Request,
    response: Response,
    slug: str | None = Query(default=None),
    sig: str | None = Query(default=None),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    ctx_claims = decode_table_ctx_cookie(request.cookies.get("pg_tbl_ctx"), settings)
    session_maker = get_session_maker(request)
    rest: Restaurant | None = None

    if slug:
        async with with_public_lookup(session_maker) as pub_db:
            rest = (
                await pub_db.execute(
                    select(Restaurant).where(func.lower(Restaurant.slug) == slug.strip().lower())
                )
            ).scalar_one_or_none()
    elif ctx_claims and ctx_claims.get("rid"):
        async with with_public_lookup(session_maker) as pub_db:
            rest = (
                await pub_db.execute(
                    select(Restaurant).where(Restaurant.id == uuid.UUID(str(ctx_claims["rid"])))
                )
            ).scalar_one_or_none()

    if rest is None:
        raise HTTPException(
            status_code=400,
            detail="Restaurant context missing. Scan the table QR URL first.",
        )

    eff_sig = (
        sig
        or body.sig
        or request.headers.get("x-table-sig")
        or (
            ctx_claims.get("sig")
            if ctx_claims and str(ctx_claims.get("tid")) == str(table_id)
            else ""
        )
        or ""
    ).strip()

    return await _handle_public_join(
        rest=rest,
        table_code=None,
        table_id=table_id,
        eff_sig=eff_sig,
        body=body,
        request=request,
        response=response,
        settings=settings,
    )


async def _handle_public_join(
    *,
    rest: Restaurant,
    table_code: str | None,
    table_id: uuid.UUID | None,
    eff_sig: str,
    body: PublicJoinRequest,
    request: Request,
    response: Response,
    settings: Settings,
) -> dict[str, Any]:
    client_ip = extract_client_ip(request.headers, request.client.host if request.client else None)
    ip_quota_key = f"join_ip:{rest.id}:{client_ip}"
    fail_count, retry_after = await rate_limiter.check_failure_quota(
        ip_quota_key,
        max_failures=settings.join_rate_limit_max_failures,
        window_seconds=settings.join_rate_limit_window_seconds,
    )
    if retry_after is not None:
        raise HTTPException(
            status_code=429,
            detail=(
                "Too many incorrect PIN attempts from this network. "
                f"Please wait {retry_after}s or ask your server."
            ),
            headers={"Retry-After": str(retry_after)},
        )

    if fail_count >= 2:
        missing_msg = (
            "Human verification check is required after multiple failed PIN attempts."
        )
        await verify_turnstile_if_required(
            body.turnstile_token,
            client_ip,
            settings,
            missing_detail=missing_msg,
        )

    session_maker = get_session_maker(request)
    auto_rotated_payload: dict[str, Any] | None = None
    auto_rotated_seq: int | None = None

    async with with_tenant(session_maker, rest.id) as db:
        if table_id is not None:
            tbl_res = await db.execute(
                select(RestaurantTable).where(RestaurantTable.id == table_id).with_for_update()
            )
        else:
            tbl_res = await db.execute(
                select(RestaurantTable)
                .where(func.lower(RestaurantTable.code) == (table_code or "").strip().lower())
                .with_for_update()
            )
        table = tbl_res.scalar_one_or_none()
        if table is None:
            raise HTTPException(status_code=404, detail="Table not found.")

        if not verify_table_qr(
            rest.qr_signing_secret, table.id, rest.qr_key_version, eff_sig
        ):
            raise HTTPException(status_code=403, detail="Invalid or expired table QR signature.")

        sess_res = await db.execute(
            select(TableSession)
            .where(TableSession.table_id == table.id, TableSession.status != "closed")
            .with_for_update()
        )
        sess = sess_res.scalar_one_or_none()
        if sess is None:
            raise HTTPException(
                status_code=409,
                detail="This table is not open yet. Please ask your server to seat your table.",
            )
        if sess.status == "billing":
            raise HTTPException(
                status_code=409,
                detail="Bill is currently being finalized for this table.",
            )

        pin_ok = verify_session_pin(
            settings.table_pin_pepper,
            rest.id,
            sess.session_id,
            body.pin,
            sess.table_pin_hmac,
        )
        if not pin_ok:
            await rate_limiter.record_failure_quota(
                ip_quota_key, window_seconds=settings.join_rate_limit_window_seconds
            )
            sess.pin_failed_attempts = int(sess.pin_failed_attempts) + 1
            if sess.pin_failed_attempts >= settings.session_pin_max_failures:
                forbidden_tbl = {h for h in (table.last_pin_hmac, sess.last_pin_hmac) if h}
                forbidden_ses = {sess.table_pin_hmac} if sess.table_pin_hmac else set()
                new_pin, ses_hmac, tbl_hmac = generate_table_pin(
                    pepper=settings.table_pin_pepper,
                    restaurant_id=rest.id,
                    table_id=table.id,
                    session_id=sess.session_id,
                    forbidden_table_hmacs=forbidden_tbl,
                    forbidden_session_hmacs=forbidden_ses,
                )
                sess.last_pin_hmac = tbl_hmac
                sess.table_pin_hmac = ses_hmac
                sess.table_pin_cipher = encrypt_table_pin(
                    new_pin, rest.id, sess.session_id, settings
                )
                sess.pin_version += 1
                sess.pin_failed_attempts = 0
                sess.pin_rotated_at = datetime.now(UTC)
                # Keep token_version unchanged so already-joined guests stay connected!
                table.last_pin_hmac = tbl_hmac
                await db.flush()

                auto_rotated_payload = serialize_session_for_staff(
                    sess, settings, include_pin=True
                )
                await append_audit_log(
                    db,
                    restaurant_id=rest.id,
                    category="sessions",
                    severity="critical",
                    action="PIN_AUTO_ROTATED",
                    message=(
                        f"Auto-rotated PIN on Table {table.code} after "
                        f"{settings.session_pin_max_failures} failed guest attempts."
                    ),
                    metadata={
                        "sessionId": str(sess.session_id),
                        "tableId": str(table.id),
                        "pinVersion": sess.pin_version,
                        "ip": client_ip,
                    },
                )
                ev = await record_sync_event(
                    db,
                    restaurant_id=rest.id,
                    event_type="PIN_AUTO_ROTATED",
                    audience="staff",
                    payload=auto_rotated_payload,
                )
                auto_rotated_seq = ev.event_seq

    if auto_rotated_payload is not None:
        await ws_hub.publish_tenant_event(
            restaurant_id=rest.id,
            event_type="PIN_AUTO_ROTATED",
            payload=auto_rotated_payload,
            audience="staff",
            event_seq=auto_rotated_seq,
        )
        raise HTTPException(
            status_code=401,
            detail=(
                "Unusual PIN attempts detected — table PIN was auto-rotated. "
                "Ask your server for the new PIN."
            ),
        )

    if not pin_ok:
        raise HTTPException(status_code=401, detail="Incorrect 4-digit table PIN.")

    await rate_limiter.clear_failure_quota(ip_quota_key)
    async with with_tenant(session_maker, rest.id) as db:
        sess_res2 = await db.execute(
            select(TableSession)
            .where(TableSession.table_id == table.id, TableSession.status != "closed")
            .with_for_update()
        )
        sess2 = sess_res2.scalar_one()
        sess2.pin_failed_attempts = 0
        guest_cookie = create_guest_cookie_token(
            restaurant_id=rest.id,
            table_id=table.id,
            session_id=sess2.session_id,
            token_version=sess2.token_version,
            settings=settings,
        )
        sess_id_out = str(sess2.session_id)
        tbl_id_out = str(table.id)
        tbl_code_out = table.code

    response.set_cookie(
        key="pg_guest_session",
        value=guest_cookie,
        httponly=True,
        secure=settings.cookie_secure,
        samesite="lax",
        path="/",
        max_age=settings.guest_cookie_hours * 3600,
    )
    return {
        "ok": True,
        "joined": True,
        "guest_token": guest_cookie,
        "session_id": sess_id_out,
        "table_id": tbl_id_out,
        "table_code": tbl_code_out,
        "require_waiter_qr_approval": rest.require_waiter_qr_approval,
        "high_ticket_verify_threshold": float(rest.high_ticket_verify_threshold),
    }


@router.get("/sessions/{session_id}")
async def get_guest_session_status(
    session_id: uuid.UUID,
    request: Request,
    guest: GuestPrincipal = Depends(get_current_guest),
) -> dict[str, Any]:
    if guest.session_id != session_id:
        raise HTTPException(status_code=403, detail="Cookie does not match requested session.")

    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, guest.restaurant_id) as db:
        sess = (
            await db.execute(
                select(TableSession).where(TableSession.session_id == session_id)
            )
        ).scalar_one_or_none()
        if (
            sess is None
            or sess.status == "closed"
            or sess.token_version != guest.token_version
        ):
            raise HTTPException(
                status_code=401,
                detail="This table session has ended or guest access was revoked.",
            )

        kots = (
            await db.execute(
                select(KotOrder)
                .where(KotOrder.session_id == sess.session_id)
                .order_by(KotOrder.created_at.asc())
            )
        ).scalars().all()
        pending = (
            await db.execute(
                select(PendingQrOrder)
                .where(PendingQrOrder.session_id == sess.session_id)
                .order_by(PendingQrOrder.created_at.desc())
            )
        ).scalars().all()

        return {
            "session_id": str(sess.session_id),
            "table_id": str(sess.table_id),
            "table_code": sess.table_code,
            "status": sess.status,
            "kots": [serialize_kot(k) for k in kots],
            "pending_orders": [serialize_pending_qr_order(p) for p in pending],
        }


@router.post("/sessions/{session_id}/orders", status_code=201)
async def submit_guest_order(
    session_id: uuid.UUID,
    body: PublicOrderRequest,
    request: Request,
    response: Response,
    guest: GuestPrincipal = Depends(get_current_guest),
) -> dict[str, Any]:
    if guest.session_id != session_id:
        raise HTTPException(status_code=403, detail="Cookie does not match requested session.")

    session_maker = get_session_maker(request)
    kot_payload: dict[str, Any] | None = None
    guest_kot_payload: dict[str, Any] | None = None
    table_id_str: str | None = None
    pending_payload: dict[str, Any] | None = None
    ev_seq: int | None = None
    route_to_waiter = False

    async with with_tenant(session_maker, guest.restaurant_id) as db:
        rest = (
            await db.execute(select(Restaurant).where(Restaurant.id == guest.restaurant_id))
        ).scalar_one()
        if (
            effective_subscription_status(
                rest.subscription_status,
                rest.subscription_expires_at,
                rest.grace_until,
            )
            == "suspended"
        ):
            raise HTTPException(
                status_code=403,
                detail="Restaurant subscription is suspended.",
            )

        sess = (
            await db.execute(
                select(TableSession)
                .where(TableSession.session_id == session_id)
                .with_for_update()
            )
        ).scalar_one_or_none()
        if (
            sess is None
            or sess.status == "closed"
            or sess.token_version != guest.token_version
        ):
            raise HTTPException(
                status_code=401,
                detail="This table session is closed or guest access was revoked.",
            )
        if sess.status == "billing":
            raise HTTPException(
                status_code=409,
                detail="Bill is being prepared. Please ask your waiter to add more items.",
            )
        if not rest.enable_customer_self_order:
            raise HTTPException(
                status_code=403, detail="Guest self-ordering is currently disabled."
            )

        # Idempotent retry guard across both KOTs and pending QR orders
        existing_kot = (
            await db.execute(
                select(KotOrder).where(KotOrder.idempotency_key == body.idempotency_key)
            )
        ).scalar_one_or_none()
        if existing_kot is not None:
            response.status_code = 200
            return {"status": "sent_to_kitchen", "kot": serialize_kot(existing_kot)}

        existing_pending = (
            await db.execute(
                select(PendingQrOrder).where(
                    PendingQrOrder.idempotency_key == body.idempotency_key
                )
            )
        ).scalar_one_or_none()
        if existing_pending is not None:
            response.status_code = 200
            return {
                "status": "pending_waiter_approval",
                "pending_order": serialize_pending_qr_order(existing_pending),
            }

        menu_items = (await db.execute(select(MenuItem))).scalars().all()
        menu_by_id = {str(m.id): m for m in menu_items}
        try:
            resolved_items = resolve_authoritative_items(
                body.items,
                menu_by_id,
                require_available=True,
                allow_custom_items=False,
                reject_price_tamper=True,
            )
            comp = compute_bill(
                items=resolved_items,
                gst_enabled=rest.gst_enabled_default,
                discount_type="none",
                discount_value=0,
                can_apply_discount=False,
                max_discount_percent=0,
                payment_mode="cash",
            )
        except BillingValidationError as exc:
            raise HTTPException(status_code=exc.status_code, detail=exc.message) from exc

        estimated_total = comp.grand_total
        route_to_waiter = bool(rest.require_waiter_qr_approval) or (
            estimated_total > Decimal(str(rest.high_ticket_verify_threshold))
        )
        now = datetime.now(UTC)
        clean_note = body.note.strip()[:300]

        if route_to_waiter:
            pending = PendingQrOrder(
                id=uuid.uuid4(),
                restaurant_id=rest.id,
                idempotency_key=body.idempotency_key,
                session_id=sess.session_id,
                table_id=sess.table_id,
                table_code=sess.table_code,
                items=resolved_items,
                estimated_total=estimated_total,
                customer_note=clean_note,
                status="pending",
                expires_at=now + timedelta(minutes=30),
                created_at=now,
            )
            db.add(pending)
            await db.flush()
            pending_payload = serialize_pending_qr_order(pending)

            await append_audit_log(
                db,
                restaurant_id=rest.id,
                category="ordersKot",
                action="PENDING_QR_ORDER_CREATED",
                message=(
                    f"Table {sess.table_code} QR order (₹{float(estimated_total):.2f}) "
                    "routed for waiter approval."
                ),
                user_id="customer-qr",
                user_name=f"Table {sess.table_code} Guest",
                user_role="customer",
                metadata={
                    "pendingOrderId": str(pending.id),
                    "estimatedTotal": float(estimated_total),
                },
            )
            ev = await record_sync_event(
                db,
                restaurant_id=rest.id,
                event_type="PENDING_QR_ORDER_CREATED",
                audience="staff",
                payload=pending_payload,
            )
            ev_seq = ev.event_seq
        else:
            counter = (
                await db.execute(
                    select(RestaurantCounter)
                    .where(RestaurantCounter.restaurant_id == rest.id)
                    .with_for_update()
                )
            ).scalar_one()
            seq = int(counter.next_kot_seq)
            counter.next_kot_seq = seq + 1
            kot_number = f"KOT-{seq:04d}"

            kot = KotOrder(
                id=uuid.uuid4(),
                restaurant_id=rest.id,
                idempotency_key=body.idempotency_key,
                kot_number=kot_number,
                session_id=sess.session_id,
                table_id=sess.table_id,
                table_code=sess.table_code,
                source="customerSelfOrder",
                status="newOrder",
                items=resolved_items,
                notes=clean_note,
                created_by_user_id="customer-qr",
                created_by_name=f"Table {sess.table_code} QR",
                created_at=now,
                updated_at=now,
            )
            db.add(kot)
            await db.flush()
            sess.kot_ids = [*list(sess.kot_ids or []), str(kot.id)]
            kot_payload = serialize_kot(kot)
            guest_kot_payload = serialize_kot_for_guest(kot)
            table_id_str = str(sess.table_id)

            await append_audit_log(
                db,
                restaurant_id=rest.id,
                category="ordersKot",
                action="CUSTOMER_SELF_ORDER",
                message=f"Table {sess.table_code} sent {kot_number} directly to kitchen.",
                user_id="customer-qr",
                user_name=f"Table {sess.table_code} Guest",
                user_role="customer",
                metadata={"kotId": str(kot.id), "kotNumber": kot_number},
            )
            ev = await record_sync_event(
                db,
                restaurant_id=rest.id,
                event_type="KOT_CREATED",
                audience="kitchen",
                payload=kot_payload,
            )
            ev_seq = ev.event_seq

    if route_to_waiter and pending_payload is not None:
        await ws_hub.publish_tenant_event(
            restaurant_id=guest.restaurant_id,
            event_type="PENDING_QR_ORDER_CREATED",
            payload=pending_payload,
            audience="staff",
            event_seq=ev_seq,
        )
        response.status_code = 202
        return {"status": "pending_waiter_approval", "pending_order": pending_payload}

    assert kot_payload is not None
    await ws_hub.publish_tenant_event(
        restaurant_id=guest.restaurant_id,
        event_type="KOT_CREATED",
        payload=kot_payload,
        audience="kitchen",
        event_seq=ev_seq,
        guest_payload=guest_kot_payload,
        guest_session_id=str(session_id),
        guest_table_id=table_id_str,
    )
    return {"status": "sent_to_kitchen", "kot": kot_payload}
