from __future__ import annotations

import uuid
from datetime import UTC, datetime, timedelta
from decimal import Decimal
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query, Request
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError

from app.config import Settings, get_settings
from app.core.audit_chain import append_audit_log
from app.core.billing_engine import (
    BillingValidationError,
    compute_bill,
    resolve_authoritative_items,
    round_money,
)
from app.core.deps import (
    StaffPrincipal,
    can_use_custom_items,
    get_current_staff,
    get_session_maker,
    has_permission,
)
from app.core.sync_helper import (
    record_sync_event,
    serialize_audit_log,
    serialize_bill,
    serialize_category,
    serialize_device,
    serialize_expense,
    serialize_kot,
    serialize_menu_item,
    serialize_pending_qr_order,
    serialize_restaurant_public,
    serialize_session_for_staff,
    serialize_table,
    serialize_user_public,
)
from app.db.models import (
    AuditLog,
    Bill,
    Expense,
    KotOrder,
    MenuCategory,
    MenuItem,
    PairedDevice,
    PendingQrOrder,
    Restaurant,
    RestaurantTable,
    SyncEvent,
    TableSession,
    User,
)
from app.db.session import with_tenant
from app.schemas.reports import DeviceUpdateRequest, OutboxBatchRequest
from app.ws.hub import can_staff_receive_event, ws_hub

router = APIRouter(prefix="/api/v1", tags=["sync"])


@router.get("/sync/bootstrap")
@router.get("/bootstrap")
async def get_bootstrap(
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    is_admin = staff.role == "admin"
    can_bills = (
        is_admin
        or has_permission(staff, "canMakeDirectBill")
        or has_permission(staff, "canCloseSession")
        or has_permission(staff, "canAccessReports")
    )
    can_expenses = is_admin or has_permission(staff, "canAccessReports")
    can_logs = (
        is_admin
        or staff.role == "manager"
        or has_permission(staff, "canAccessReports")
        or has_permission(staff, "canManageLanAndBackups")
    )
    can_devices = (
        is_admin
        or staff.role == "manager"
        or has_permission(staff, "canManageLanAndBackups")
    )
    include_pin = staff.role != "kitchen"

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        rest = (
            await db.execute(select(Restaurant).where(Restaurant.id == staff.restaurant_id))
        ).scalar_one()
        users = (await db.execute(select(User).order_by(User.username.asc()))).scalars().all()
        cats = (
            await db.execute(select(MenuCategory).order_by(MenuCategory.sort_order.asc()))
        ).scalars().all()
        items = (
            await db.execute(select(MenuItem).order_by(MenuItem.sort_order.asc()))
        ).scalars().all()
        tables = (
            await db.execute(select(RestaurantTable).order_by(RestaurantTable.code.asc()))
        ).scalars().all()
        sessions = (
            await db.execute(select(TableSession).order_by(TableSession.created_at.desc()))
        ).scalars().all()
        kots = (
            await db.execute(select(KotOrder).order_by(KotOrder.created_at.desc()))
        ).scalars().all()
        pending_orders = (
            (
                await db.execute(
                    select(PendingQrOrder)
                    .where(PendingQrOrder.status == "pending")
                    .order_by(PendingQrOrder.created_at.asc())
                )
            )
            .scalars()
            .all()
            if staff.role != "kitchen"
            else []
        )

        bills = (
            (await db.execute(select(Bill).order_by(Bill.created_at.desc()))).scalars().all()
            if can_bills
            else []
        )
        expenses = (
            (await db.execute(select(Expense).order_by(Expense.expense_date.desc())))
            .scalars()
            .all()
            if can_expenses
            else []
        )
        logs = (
            (
                await db.execute(
                    select(AuditLog).order_by(AuditLog.audit_seq.desc()).limit(250)
                )
            )
            .scalars()
            .all()
            if can_logs
            else []
        )
        devices = (
            (await db.execute(select(PairedDevice).order_by(PairedDevice.created_at.asc())))
            .scalars()
            .all()
            if can_devices
            else []
        )
        max_seq = (
            await db.execute(select(func.coalesce(func.max(SyncEvent.event_seq), 0)))
        ).scalar_one()

        return {
            "latest_event_seq": int(max_seq or 0),
            "config": serialize_restaurant_public(
                rest, include_admin_fields=(staff.role in {"admin", "manager"})
            ),
            "accounts": [serialize_user_public(u) for u in users],
            "menu": {
                "categories": [serialize_category(c) for c in cats],
                "items": [serialize_menu_item(i) for i in items],
            },
            "tables": [serialize_table(t, rest, settings) for t in tables],
            "sessions": [
                serialize_session_for_staff(s, settings, include_pin=include_pin)
                for s in sessions
            ],
            "pending_qr_orders": [serialize_pending_qr_order(p) for p in pending_orders],
            "kots": [serialize_kot(k) for k in kots],
            "bills": [serialize_bill(b) for b in bills],
            "expenses": [serialize_expense(e) for e in expenses],
            "logs": [serialize_audit_log(row) for row in logs],
            "devices": [serialize_device(d) for d in devices],
        }


@router.get("/sync/events")
async def get_delta_events(
    request: Request,
    since: int = Query(default=0, ge=0),
    staff: StaffPrincipal = Depends(get_current_staff),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    cutoff = datetime.now(UTC) - timedelta(days=settings.sync_event_retention_days)

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        min_retained_res = await db.execute(
            select(func.min(SyncEvent.event_seq)).where(SyncEvent.created_at >= cutoff)
        )
        min_retained = min_retained_res.scalar_one()
        oldest_expired = (
            await db.execute(
                select(func.max(SyncEvent.event_seq)).where(SyncEvent.created_at < cutoff)
            )
        ).scalar_one()
        if oldest_expired is not None and since < int(oldest_expired):
            raise HTTPException(
                status_code=410,
                detail="Delta sync window expired (> 7 days). Perform full bootstrap.",
            )
        if min_retained is not None and since > 0 and since + 1 < int(min_retained):
            raise HTTPException(
                status_code=410,
                detail="Requested sequence has been pruned. Perform full bootstrap.",
            )

        res = await db.execute(
            select(SyncEvent)
            .where(SyncEvent.event_seq > since)
            .order_by(SyncEvent.event_seq.asc())
            .limit(500)
        )
        rows = res.scalars().all()
        filtered = [
            {
                "event_seq": ev.event_seq,
                "type": ev.event_type,
                "payload": {} if ev.event_type == "FULL_RELOAD" else ev.payload,
                "timestamp": ev.created_at.astimezone(UTC).isoformat(),
            }
            for ev in rows
            if can_staff_receive_event(
                staff.role, staff.permissions, ev.event_type, ev.audience
            )
        ]
        max_seq = (
            await db.execute(select(func.coalesce(func.max(SyncEvent.event_seq), since)))
        ).scalar_one()

        return {
            "latest_event_seq": int(max_seq or since),
            "events": filtered,
        }


@router.post("/sync/outbox")
async def drain_offline_outbox(
    body: OutboxBatchRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    results: list[dict[str, Any]] = []
    publish_queue: list[dict[str, Any]] = []

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        rest = (
            await db.execute(select(Restaurant).where(Restaurant.id == staff.restaurant_id))
        ).scalar_one()
        menu_items = (await db.execute(select(MenuItem))).scalars().all()
        menu_by_id = {str(m.id): m for m in menu_items}

        can_disc = staff.role == "admin" or bool(
            staff.permissions.get("canApplyDiscount", False)
        )
        max_disc_pct = (
            Decimal("100.00")
            if staff.role == "admin"
            else Decimal(str(staff.permissions.get("maxDiscountPercent", 0.0)))
        )

        for item in body.items:
            if item.entity in {"bill", "session_settlement"}:
                if (
                    staff.role != "admin"
                    and not has_permission(staff, "canMakeDirectBill")
                    and not has_permission(staff, "canCloseSession")
                ):
                    results.append(
                        {
                            "idempotency_key": str(item.idempotency_key),
                            "status": "error",
                            "reason": "Billing permission required.",
                        }
                    )
                    continue

                dup = (
                    await db.execute(
                        select(Bill).where(Bill.idempotency_key == item.idempotency_key)
                    )
                ).scalar_one_or_none()
                if dup is not None:
                    results.append(
                        {
                            "idempotency_key": str(item.idempotency_key),
                            "status": "duplicate",
                            "server_id": str(dup.id),
                            "bill_number": dup.bill_number,
                        }
                    )
                    continue

                p = item.payload
                raw_sid = p.get("session_id") or p.get("sessionId")
                sess: TableSession | None = None
                table: RestaurantTable | None = None
                if raw_sid:
                    sid = uuid.UUID(str(raw_sid))
                    sess = (
                        await db.execute(
                            select(TableSession)
                            .where(TableSession.session_id == sid)
                            .with_for_update()
                        )
                    ).scalar_one_or_none()
                    if sess is None:
                        results.append(
                            {
                                "idempotency_key": str(item.idempotency_key),
                                "status": "conflict",
                                "reason": "Target table session no longer exists.",
                            }
                        )
                        continue
                    existing_bill = (
                        await db.execute(
                            select(Bill).where(
                                Bill.session_id == sid, Bill.is_voided.is_(False)
                            )
                        )
                    ).scalar_one_or_none()
                    if existing_bill is not None or sess.status == "closed":
                        results.append(
                            {
                                "idempotency_key": str(item.idempotency_key),
                                "status": "conflict",
                                "reason": "Table session was already settled in the cloud.",
                            }
                        )
                        continue

                    cached_kot_ids = {
                        str(k) for k in (p.get("cached_kot_ids") or p.get("cachedKotIds") or [])
                    }
                    cloud_kots = (
                        await db.execute(
                            select(KotOrder).where(
                                KotOrder.session_id == sid, KotOrder.status != "voided"
                            )
                        )
                    ).scalars().all()
                    cloud_kot_ids = {str(k.id) for k in cloud_kots}
                    if cached_kot_ids and not cloud_kot_ids.issubset(cached_kot_ids):
                        results.append(
                            {
                                "idempotency_key": str(item.idempotency_key),
                                "status": "conflict",
                                "reason": "New cloud KOTs were added to this table while offline.",
                            }
                        )
                        continue

                    table = (
                        await db.execute(
                            select(RestaurantTable)
                            .where(RestaurantTable.id == sess.table_id)
                            .with_for_update()
                        )
                    ).scalar_one_or_none()

                raw_items = p.get("items") or []
                try:
                    resolved = resolve_authoritative_items(
                        raw_items,
                        menu_by_id,
                        require_available=False,
                        allow_custom_items=can_use_custom_items(staff),
                        reject_price_tamper=False,
                    )
                    comp = compute_bill(
                        items=resolved,
                        gst_enabled=bool(p.get("gst_enabled", p.get("gstEnabled", True))),
                        discount_type=str(
                            p.get("discount_type", p.get("discountType", "none"))
                        ),
                        discount_value=p.get("discount_value", p.get("discountValue", 0)),
                        can_apply_discount=can_disc,
                        max_discount_percent=max_disc_pct,
                        payment_mode=str(p.get("payment_mode", p.get("paymentMode", "cash"))),
                        cash_received=p.get("cash_received", p.get("cashReceived", 0)),
                        split_cash=p.get("split_cash", p.get("splitCash", 0)),
                        split_upi=p.get("split_upi", p.get("splitUpi", 0)),
                        split_card=p.get("split_card", p.get("splitCard", 0)),
                        reject_unauthorized_discount=True,
                    )
                except BillingValidationError as exc:
                    results.append(
                        {
                            "idempotency_key": str(item.idempotency_key),
                            "status": "conflict",
                            "reason": exc.message,
                        }
                    )
                    continue

                offline_num = str(
                    p.get("bill_number") or p.get("billNumber") or ""
                ).strip()
                if not offline_num.startswith("OFF-"):
                    results.append(
                        {
                            "idempotency_key": str(item.idempotency_key),
                            "status": "error",
                            "reason": (
                                "Offline outbox bills must carry an "
                                "OFF-YYYYMMDD-NNNN bill_number."
                            ),
                        }
                    )
                    continue

                created_at_raw = p.get("created_at") or p.get("createdAt")
                created_at = (
                    datetime.fromisoformat(str(created_at_raw))
                    if created_at_raw
                    else datetime.now(UTC)
                )

                try:
                    async with db.begin_nested():
                        bill = Bill(
                            id=uuid.uuid4(),
                            restaurant_id=staff.restaurant_id,
                            idempotency_key=item.idempotency_key,
                            bill_number=offline_num,
                            origin_mode="offline_outbox",
                            order_type="table"
                            if sess is not None
                            else str(p.get("order_type", p.get("orderType", "directCounter"))),
                            session_id=sess.session_id if sess else None,
                            table_id=sess.table_id if sess else None,
                            table_code=sess.table_code if sess else None,
                            items=comp.active_items,
                            subtotal=comp.subtotal,
                            gst_enabled=comp.gst_enabled,
                            cgst_amount=comp.cgst_amount,
                            sgst_amount=comp.sgst_amount,
                            total_tax=comp.total_tax,
                            tax_breakdown=comp.tax_breakdown_by_rate,
                            discount_type=comp.discount_type,
                            discount_value=comp.effective_discount_value,
                            discount_amount=comp.discount_amount,
                            grand_total=comp.grand_total,
                            payment_mode=comp.payment_mode,
                            payment_breakdown=comp.payment_breakdown,
                            cash_received=comp.cash_received,
                            change_due=comp.change_due,
                            created_by_user_id=str(staff.user_id),
                            created_by_name=staff.display_name,
                            created_at=created_at,
                            customer_name=str(
                                p.get("customer_name", p.get("customerName", ""))
                            ).strip(),
                            customer_phone=str(
                                p.get("customer_phone", p.get("customerPhone", ""))
                            ).strip(),
                            notes=str(p.get("notes", "")).strip(),
                        )
                        db.add(bill)
                        if sess is not None:
                            sess.status = "closed"
                            sess.closed_at = datetime.now(UTC)
                            sess.table_pin_hmac = None
                            sess.table_pin_cipher = None
                            sess.token_version += 1
                            if table is not None and table.current_session_id == sess.session_id:
                                table.status = "free"
                                table.current_session_id = None
                        await db.flush()
                except IntegrityError:
                    results.append(
                        {
                            "idempotency_key": str(item.idempotency_key),
                            "status": "conflict",
                            "reason": (
                                f"Bill number {offline_num} or session "
                                "already exists in cloud."
                            ),
                        }
                    )
                    continue

                b_payload = serialize_bill(bill)
                await append_audit_log(
                    db,
                    restaurant_id=staff.restaurant_id,
                    category="billing",
                    action="OFFLINE_OUTBOX_BILL_SYNCED",
                    message=(
                        f"Synced offline bill {bill.bill_number} "
                        f"(₹{float(bill.grand_total):.2f})."
                    ),
                    user_id=str(staff.user_id),
                    user_name=staff.display_name,
                    user_role=staff.role,
                    device_id=staff.device_id or "counter",
                    metadata={"billId": str(bill.id), "billNumber": bill.bill_number},
                )
                ev = await record_sync_event(
                    db,
                    restaurant_id=staff.restaurant_id,
                    event_type="BILL_CREATED",
                    audience="billing",
                    payload=b_payload,
                )
                publish_queue.append(
                    {
                        "event_type": "BILL_CREATED",
                        "payload": b_payload,
                        "audience": "billing",
                        "event_seq": ev.event_seq,
                    }
                )
                if sess is not None:
                    s_payload = serialize_session_for_staff(sess, settings, include_pin=False)
                    ev_s = await record_sync_event(
                        db,
                        restaurant_id=staff.restaurant_id,
                        event_type="SESSION_CLOSED",
                        audience="staff",
                        payload=s_payload,
                    )
                    publish_queue.append(
                        {
                            "event_type": "SESSION_CLOSED",
                            "payload": s_payload,
                            "audience": "staff",
                            "event_seq": ev_s.event_seq,
                            "guest_payload": {
                                "session_id": str(sess.session_id),
                                "status": "closed",
                            },
                            "guest_session_id": str(sess.session_id),
                            "close_guest_code": 4003,
                            "close_guest_reason": "Session closed",
                        }
                    )
                if table is not None:
                    t_payload = serialize_table(table, rest, settings)
                    ev_t = await record_sync_event(
                        db,
                        restaurant_id=staff.restaurant_id,
                        event_type="TABLE_UPDATED",
                        audience="all_tenant",
                        payload=t_payload,
                    )
                    publish_queue.append(
                        {
                            "event_type": "TABLE_UPDATED",
                            "payload": t_payload,
                            "audience": "all_tenant",
                            "event_seq": ev_t.event_seq,
                        }
                    )
                results.append(
                    {
                        "idempotency_key": str(item.idempotency_key),
                        "status": "synced",
                        "server_id": str(bill.id),
                        "bill_number": bill.bill_number,
                    }
                )

            elif item.entity == "expense":
                if staff.role != "admin" and not has_permission(staff, "canAccessReports"):
                    results.append(
                        {
                            "idempotency_key": str(item.idempotency_key),
                            "status": "error",
                            "reason": "Reports permission required for expenses.",
                        }
                    )
                    continue
                dup_e = (
                    await db.execute(
                        select(Expense).where(Expense.idempotency_key == item.idempotency_key)
                    )
                ).scalar_one_or_none()
                if dup_e is not None:
                    results.append(
                        {
                            "idempotency_key": str(item.idempotency_key),
                            "status": "duplicate",
                            "server_id": str(dup_e.id),
                        }
                    )
                    continue
                p = item.payload
                raw_exp_date = p.get("expense_date") or p.get("date")
                exp_date = datetime.now(UTC)
                if isinstance(raw_exp_date, str) and raw_exp_date.strip():
                    try:
                        parsed_dt = datetime.fromisoformat(
                            raw_exp_date.strip().replace("Z", "+00:00")
                        )
                        exp_date = (
                            parsed_dt
                            if parsed_dt.tzinfo is not None
                            else parsed_dt.replace(tzinfo=UTC)
                        )
                    except ValueError:
                        exp_date = datetime.now(UTC)
                exp = Expense(
                    id=uuid.uuid4(),
                    restaurant_id=staff.restaurant_id,
                    idempotency_key=item.idempotency_key,
                    title=str(p.get("title") or "Offline Expense").strip(),
                    category=str(p.get("category") or "General").strip(),
                    amount=round_money(p.get("amount", 0)),
                    payment_mode=str(p.get("payment_mode", p.get("paymentMode", "cash"))),
                    notes=str(p.get("notes") or "").strip(),
                    expense_date=exp_date,
                    created_by_user_id=str(staff.user_id),
                    created_by_name=staff.display_name,
                )
                db.add(exp)
                await db.flush()
                await append_audit_log(
                    db,
                    restaurant_id=staff.restaurant_id,
                    category="expenses",
                    action="OFFLINE_OUTBOX_EXPENSE_SYNCED",
                    message=f"Synced offline expense '{exp.title}' ({exp.amount}).",
                    user_id=str(staff.user_id),
                    user_name=staff.display_name,
                    user_role=staff.role,
                    device_id=staff.device_id,
                    metadata={"expenseId": str(exp.id), "amount": str(exp.amount)},
                )
                exp_payload = serialize_expense(exp)
                ev_exp = await record_sync_event(
                    db,
                    restaurant_id=staff.restaurant_id,
                    event_type="EXPENSE_UPDATED",
                    audience="billing",
                    payload=exp_payload,
                )
                publish_queue.append(
                    {
                        "event_type": "EXPENSE_UPDATED",
                        "payload": exp_payload,
                        "audience": "billing",
                        "event_seq": ev_exp.event_seq,
                    }
                )
                results.append(
                    {
                        "idempotency_key": str(item.idempotency_key),
                        "status": "synced",
                        "server_id": str(exp.id),
                    }
                )

    for msg in publish_queue:
        await ws_hub.publish_tenant_event(
            restaurant_id=staff.restaurant_id,
            event_type=msg["event_type"],
            payload=msg["payload"],
            audience=msg["audience"],
            event_seq=msg["event_seq"],
            guest_payload=msg.get("guest_payload"),
            guest_session_id=msg.get("guest_session_id"),
            close_guest_code=msg.get("close_guest_code"),
            close_guest_reason=str(msg.get("close_guest_reason") or "Session closed"),
        )
        if msg.get("close_guest_code") is not None and msg.get("guest_session_id"):
            await ws_hub.disconnect_guests_for_session(
                staff.restaurant_id,
                uuid.UUID(str(msg["guest_session_id"])),
                code=int(msg["close_guest_code"]),
                reason=str(msg.get("close_guest_reason") or "Session closed"),
            )
    return {"results": results}


@router.get("/devices")
async def list_paired_devices(
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> list[dict[str, Any]]:
    if (
        staff.role not in {"admin", "manager"}
        and not has_permission(staff, "canManageLanAndBackups")
    ):
        raise HTTPException(status_code=403, detail="Device management access required.")
    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        res = await db.execute(select(PairedDevice).order_by(PairedDevice.created_at.asc()))
        return [serialize_device(d) for d in res.scalars().all()]


@router.patch("/devices/{device_id}")
async def update_paired_device(
    device_id: str,
    body: DeviceUpdateRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    if staff.role != "admin" and not has_permission(staff, "canManageLanAndBackups"):
        raise HTTPException(status_code=403, detail="Cloud Hub management permission required.")
    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        res = await db.execute(
            select(PairedDevice).where(PairedDevice.device_id == device_id)
        )
        dev = res.scalar_one_or_none()
        if dev is None:
            raise HTTPException(status_code=404, detail="Device not found.")
        for field, value in body.model_dump(exclude_none=True).items():
            setattr(dev, field, value)
        await db.flush()
        return serialize_device(dev)


@router.post("/devices/{device_id}/revoke")
async def revoke_paired_device(
    device_id: str,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    if staff.role != "admin" and not has_permission(staff, "canManageLanAndBackups"):
        raise HTTPException(status_code=403, detail="Cloud Hub management permission required.")
    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        res = await db.execute(
            select(PairedDevice).where(PairedDevice.device_id == device_id).with_for_update()
        )
        dev = res.scalar_one_or_none()
        if dev is None:
            raise HTTPException(status_code=404, detail="Device not found.")
        dev.revoked_at = datetime.now(UTC)
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="lanServer",
            severity="warning",
            action="DEVICE_REVOKED",
            message=f"{staff.display_name} revoked device {dev.name} ({device_id}).",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"deviceId": device_id},
        )
    await ws_hub.disconnect_staff_by_device(
        staff.restaurant_id, device_id, code=4003, reason="Device revoked by administrator"
    )
    return {"revoked_device_id": device_id}
