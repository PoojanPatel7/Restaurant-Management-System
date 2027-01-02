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
    serialize_stock_item,
    serialize_stock_movement,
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
    RestaurantCounter,
    RestaurantTable,
    StockItem,
    StockMovement,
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
        stock_items = (
            (await db.execute(select(StockItem).order_by(StockItem.category.asc(), StockItem.name.asc())))
            .scalars()
            .all()
        )
        stock_movements = (
            (await db.execute(select(StockMovement).order_by(StockMovement.created_at.desc()).limit(500)))
            .scalars()
            .all()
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
            "stock": {
                "items": [serialize_stock_item(s) for s in stock_items],
                "movements": [serialize_stock_movement(m) for m in stock_movements],
            },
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

                b_payload = {**serialize_bill(bill), "is_backfill": True}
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

    # When draining a bulk offline/restore batch (> 3 events), emit a single
    # lightweight FULL_RELOAD instead of flooding every terminal with dozens of
    # individual BILL_CREATED / EXPENSE_UPDATED WebSocket messages.
    if len(publish_queue) > 3:
        last_seq = max(int(m["event_seq"]) for m in publish_queue)
        await ws_hub.publish_tenant_event(
            restaurant_id=staff.restaurant_id,
            event_type="FULL_RELOAD",
            payload={},
            audience="all_tenant",
            event_seq=last_seq,
        )
        for msg in publish_queue:
            if msg.get("close_guest_code") is not None and msg.get("guest_session_id"):
                await ws_hub.disconnect_guests_for_session(
                    staff.restaurant_id,
                    uuid.UUID(str(msg["guest_session_id"])),
                    code=int(msg["close_guest_code"]),
                    reason=str(msg.get("close_guest_reason") or "Session closed"),
                )
    else:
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


def _stable_uuid(tenant_id: uuid.UUID, namespace: str, raw: Any) -> uuid.UUID:
    text_val = str(raw or "").strip()
    if text_val:
        try:
            return uuid.UUID(text_val)
        except ValueError:
            return uuid.uuid5(tenant_id, f"{namespace}:{text_val}")
    return uuid.uuid4()


def _parse_iso_dt(raw: Any, fallback: datetime | None = None) -> datetime:
    if isinstance(raw, str) and raw.strip():
        try:
            dt = datetime.fromisoformat(raw.strip().replace("Z", "+00:00"))
            return dt if dt.tzinfo is not None else dt.replace(tzinfo=UTC)
        except ValueError:
            pass
    return fallback or datetime.now(UTC)


@router.post("/sync/restore-upload")
async def upload_restored_dataset_to_cloud(
    body: dict[str, Any],
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    """Chunked, idempotent tenant-scoped upload of local/restored backup data directly to Cloud."""
    if (
        staff.role not in {"admin", "manager"}
        and not has_permission(staff, "canManageLanAndBackups")
    ):
        raise HTTPException(
            status_code=403,
            detail="Admin or Backups permission required to upload datasets to Cloud.",
        )

    phase = str(body.get("phase") or "catalog").strip().lower()
    session_maker = get_session_maker(request)
    counts: dict[str, int] = {}
    should_broadcast_reload = False
    reload_seq: int | None = None
    now = datetime.now(UTC)

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        if phase in {"catalog", "all"}:
            cfg = body.get("config")
            if isinstance(cfg, dict):
                rest = (
                    await db.execute(
                        select(Restaurant).where(Restaurant.id == staff.restaurant_id)
                    )
                ).scalar_one()
                if str(cfg.get("name") or "").strip():
                    rest.name = str(cfg["name"]).strip()[:160]
                if "address" in cfg:
                    rest.address = str(cfg.get("address") or "").strip()[:300]
                if "phone" in cfg:
                    rest.phone = str(cfg.get("phone") or "").strip()[:40]
                if "gstin" in cfg:
                    rest.gstin = str(cfg.get("gstin") or "").strip()[:32]
                if "currencySymbol" in cfg or "currency_symbol" in cfg:
                    sym = str(cfg.get("currencySymbol") or cfg.get("currency_symbol") or "₹").strip()
                    if sym:
                        rest.currency_symbol = sym[:8]
                if "defaultGstPercent" in cfg or "default_gst_percent" in cfg:
                    rest.default_gst_percent = Decimal(
                        str(cfg.get("defaultGstPercent") or cfg.get("default_gst_percent") or 5)
                    )
                if "billFooterNote" in cfg or "bill_footer_note" in cfg:
                    rest.bill_footer_note = str(
                        cfg.get("billFooterNote") or cfg.get("bill_footer_note") or ""
                    ).strip()[:300]
                counts["config"] = 1

            menu_raw = body.get("menu")
            if isinstance(menu_raw, dict):
                cat_count = 0
                for raw_cat in menu_raw.get("categories") or []:
                    if not isinstance(raw_cat, dict):
                        continue
                    cid = _stable_uuid(staff.restaurant_id, "cat", raw_cat.get("id"))
                    existing = (
                        await db.execute(select(MenuCategory).where(MenuCategory.id == cid))
                    ).scalar_one_or_none()
                    name = str(raw_cat.get("name") or "Category").strip()[:120]
                    sort_order = int(raw_cat.get("sortOrder", raw_cat.get("sort_order", 0)) or 0)
                    is_active = bool(raw_cat.get("isActive", raw_cat.get("is_active", True)))
                    if existing is None:
                        db.add(
                            MenuCategory(
                                id=cid,
                                restaurant_id=staff.restaurant_id,
                                name=name,
                                sort_order=sort_order,
                                is_active=is_active,
                            )
                        )
                    else:
                        existing.name = name
                        existing.sort_order = sort_order
                        existing.is_active = is_active
                    cat_count += 1
                await db.flush()
                counts["categories"] = cat_count

                item_count = 0
                for raw_item in menu_raw.get("items") or []:
                    if not isinstance(raw_item, dict):
                        continue
                    iid = _stable_uuid(staff.restaurant_id, "item", raw_item.get("id"))
                    cid = _stable_uuid(
                        staff.restaurant_id,
                        "cat",
                        raw_item.get("categoryId") or raw_item.get("category_id"),
                    )
                    cat_exists = (
                        await db.execute(select(MenuCategory.id).where(MenuCategory.id == cid))
                    ).scalar_one_or_none()
                    if cat_exists is None:
                        continue
                    existing = (
                        await db.execute(select(MenuItem).where(MenuItem.id == iid))
                    ).scalar_one_or_none()
                    diet = str(
                        raw_item.get("dietaryType") or raw_item.get("dietary_type") or "veg"
                    )
                    if diet not in {"veg", "nonVeg", "egg"}:
                        diet = "veg"
                    price = max(Decimal("0"), Decimal(str(raw_item.get("price", 0) or 0)))
                    gst = min(
                        Decimal("100"),
                        max(
                            Decimal("0"),
                            Decimal(
                                str(raw_item.get("gstPercent", raw_item.get("gst_percent", 5)) or 5)
                            ),
                        ),
                    )
                    if existing is None:
                        db.add(
                            MenuItem(
                                id=iid,
                                restaurant_id=staff.restaurant_id,
                                category_id=cid,
                                name=str(raw_item.get("name") or "Dish").strip()[:160],
                                description=str(raw_item.get("description") or "").strip()[:500],
                                price=price,
                                gst_percent=gst,
                                dietary_type=diet,
                                variants=list(raw_item.get("variants") or []),
                                add_ons=list(
                                    raw_item.get("addOns") or raw_item.get("add_ons") or []
                                ),
                                is_available=bool(
                                    raw_item.get("isAvailable", raw_item.get("is_available", True))
                                ),
                                sku=str(raw_item.get("sku") or "").strip()[:64],
                                prep_time_minutes=int(
                                    raw_item.get(
                                        "prepTimeMinutes", raw_item.get("prep_time_minutes", 12)
                                    )
                                    or 12
                                ),
                                sort_order=int(
                                    raw_item.get("sortOrder", raw_item.get("sort_order", 0)) or 0
                                ),
                                is_best_seller=bool(
                                    raw_item.get(
                                        "isBestSeller", raw_item.get("is_best_seller", False)
                                    )
                                ),
                            )
                        )
                    else:
                        existing.category_id = cid
                        existing.name = str(raw_item.get("name") or existing.name).strip()[:160]
                        existing.price = price
                        existing.gst_percent = gst
                        existing.dietary_type = diet
                        existing.is_available = bool(
                            raw_item.get("isAvailable", raw_item.get("is_available", True))
                        )
                    item_count += 1
                counts["menuItems"] = item_count

            tbl_count = 0
            for raw_tbl in body.get("tables") or []:
                if not isinstance(raw_tbl, dict):
                    continue
                tid = _stable_uuid(staff.restaurant_id, "tbl", raw_tbl.get("id"))
                code = str(raw_tbl.get("code") or "").strip().upper()[:32]
                if not code:
                    continue
                existing = (
                    await db.execute(
                        select(RestaurantTable).where(
                            (RestaurantTable.id == tid)
                            | (func.upper(RestaurantTable.code) == code)
                        )
                    )
                ).scalars().first()
                cap = max(1, int(raw_tbl.get("capacity", 4) or 4))
                if existing is None:
                    db.add(
                        RestaurantTable(
                            id=tid,
                            restaurant_id=staff.restaurant_id,
                            code=code,
                            name=str(raw_tbl.get("name") or f"Table {code}").strip()[:80],
                            zone=str(raw_tbl.get("zone") or "Main Hall").strip()[:80],
                            capacity=cap,
                            status="free",
                            shape=raw_tbl.get("shape"),
                            layout_x=raw_tbl.get("layoutX", raw_tbl.get("layout_x")),
                            layout_y=raw_tbl.get("layoutY", raw_tbl.get("layout_y")),
                            layout_rotation_deg=float(
                                raw_tbl.get(
                                    "layoutRotationDeg", raw_tbl.get("layout_rotation_deg", 0)
                                )
                                or 0
                            ),
                            qr_headline=str(
                                raw_tbl.get("qrHeadline")
                                or raw_tbl.get("qr_headline")
                                or "Scan to Order"
                            ).strip()[:120],
                            qr_accent_color_hex=str(
                                raw_tbl.get("qrAccentColorHex")
                                or raw_tbl.get("qr_accent_color_hex")
                                or "#0071E3"
                            ).strip()[:16],
                        )
                    )
                else:
                    existing.name = str(raw_tbl.get("name") or existing.name).strip()[:80]
                    existing.zone = str(raw_tbl.get("zone") or existing.zone).strip()[:80]
                    existing.capacity = cap
                tbl_count += 1
            counts["tables"] = tbl_count

            stock_raw = body.get("stock")
            if isinstance(stock_raw, dict):
                s_item_count = 0
                for raw_s in stock_raw.get("items") or []:
                    if not isinstance(raw_s, dict):
                        continue
                    sid = _stable_uuid(staff.restaurant_id, "stk", raw_s.get("id"))
                    existing = (
                        await db.execute(select(StockItem).where(StockItem.id == sid))
                    ).scalar_one_or_none()
                    qty = max(
                        Decimal("0"),
                        Decimal(str(raw_s.get("currentQty", raw_s.get("current_qty", 0)) or 0)),
                    )
                    min_t = max(
                        Decimal("0"),
                        Decimal(str(raw_s.get("minThreshold", raw_s.get("min_threshold", 5)) or 5)),
                    )
                    par = max(
                        Decimal("0"),
                        Decimal(str(raw_s.get("parLevel", raw_s.get("par_level", 20)) or 20)),
                    )
                    ucost = max(
                        Decimal("0"),
                        Decimal(str(raw_s.get("unitCost", raw_s.get("unit_cost", 0)) or 0)),
                    )
                    if existing is None:
                        db.add(
                            StockItem(
                                id=sid,
                                restaurant_id=staff.restaurant_id,
                                name=str(raw_s.get("name") or "Stock Item").strip()[:160],
                                sku=str(raw_s.get("sku") or "").strip()[:64],
                                category=str(raw_s.get("category") or "General").strip()[:80],
                                unit=str(raw_s.get("unit") or "kg").strip()[:24],
                                current_qty=qty,
                                min_threshold=min_t,
                                par_level=par,
                                unit_cost=ucost,
                                supplier_name=str(
                                    raw_s.get("supplierName") or raw_s.get("supplier_name") or ""
                                ).strip()[:160],
                                supplier_phone=str(
                                    raw_s.get("supplierPhone") or raw_s.get("supplier_phone") or ""
                                ).strip()[:40],
                                storage_location=str(
                                    raw_s.get("storageLocation")
                                    or raw_s.get("storage_location")
                                    or "Dry Store Rack"
                                ).strip()[:120],
                                linked_menu_item_ids=list(
                                    raw_s.get("linkedMenuItemIds")
                                    or raw_s.get("linked_menu_item_ids")
                                    or []
                                ),
                                notes=str(raw_s.get("notes") or "").strip()[:400],
                                is_active=bool(raw_s.get("isActive", raw_s.get("is_active", True))),
                                last_restocked_at=_parse_iso_dt(
                                    raw_s.get("lastRestockedAt") or raw_s.get("last_restocked_at"),
                                    fallback=now,
                                )
                                if (raw_s.get("lastRestockedAt") or raw_s.get("last_restocked_at"))
                                else None,
                            )
                        )
                    else:
                        existing.name = str(raw_s.get("name") or existing.name).strip()[:160]
                        existing.current_qty = qty
                        existing.min_threshold = min_t
                        existing.par_level = par
                        existing.unit_cost = ucost
                    s_item_count += 1
                await db.flush()
                counts["stockItems"] = s_item_count

                s_mov_count = 0
                for raw_m in stock_raw.get("movements") or []:
                    if not isinstance(raw_m, dict):
                        continue
                    mid = _stable_uuid(staff.restaurant_id, "stkmov", raw_m.get("id"))
                    if (
                        await db.execute(select(StockMovement.id).where(StockMovement.id == mid))
                    ).scalar_one_or_none() is not None:
                        continue
                    target_sid = _stable_uuid(
                        staff.restaurant_id,
                        "stk",
                        raw_m.get("stockItemId") or raw_m.get("stock_item_id"),
                    )
                    if (
                        await db.execute(select(StockItem.id).where(StockItem.id == target_sid))
                    ).scalar_one_or_none() is None:
                        continue
                    db.add(
                        StockMovement(
                            id=mid,
                            restaurant_id=staff.restaurant_id,
                            stock_item_id=target_sid,
                            stock_item_name=str(
                                raw_m.get("stockItemName") or raw_m.get("stock_item_name") or "Item"
                            ).strip()[:160],
                            unit=str(raw_m.get("unit") or "kg").strip()[:24],
                            movement_type=str(
                                raw_m.get("type") or raw_m.get("movement_type") or "auditAdjust"
                            ).strip()[:32],
                            quantity_delta=Decimal(
                                str(raw_m.get("quantityDelta", raw_m.get("quantity_delta", 0)) or 0)
                            ),
                            quantity_before=Decimal(
                                str(
                                    raw_m.get("quantityBefore", raw_m.get("quantity_before", 0))
                                    or 0
                                )
                            ),
                            quantity_after=max(
                                Decimal("0"),
                                Decimal(
                                    str(raw_m.get("quantityAfter", raw_m.get("quantity_after", 0)) or 0)
                                ),
                            ),
                            unit_cost=max(
                                Decimal("0"),
                                Decimal(str(raw_m.get("unitCost", raw_m.get("unit_cost", 0)) or 0)),
                            ),
                            total_cost=max(
                                Decimal("0"),
                                Decimal(
                                    str(raw_m.get("totalCost", raw_m.get("total_cost", 0)) or 0)
                                ),
                            ),
                            reason=str(raw_m.get("reason") or "").strip()[:240],
                            reference_note=str(
                                raw_m.get("referenceNote") or raw_m.get("reference_note") or ""
                            ).strip()[:120],
                            supplier_name=str(
                                raw_m.get("supplierName") or raw_m.get("supplier_name") or ""
                            ).strip()[:160],
                            performed_by_user_id=str(
                                raw_m.get("performedByUserId")
                                or raw_m.get("performed_by_user_id")
                                or staff.user_id
                            ),
                            performed_by_name=str(
                                raw_m.get("performedByName")
                                or raw_m.get("performed_by_name")
                                or staff.display_name
                            ),
                            created_at=_parse_iso_dt(
                                raw_m.get("createdAt") or raw_m.get("created_at"), fallback=now
                            ),
                        )
                    )
                    s_mov_count += 1
                counts["stockMovements"] = s_mov_count

        if phase in {"sessions", "all"}:
            sess_count = 0
            all_tables = (await db.execute(select(RestaurantTable))).scalars().all()
            tbl_by_id = {t.id: t for t in all_tables}
            tbl_by_code = {t.code.upper(): t for t in all_tables}
            for raw_s in body.get("sessions") or []:
                if not isinstance(raw_s, dict):
                    continue
                sid = _stable_uuid(
                    staff.restaurant_id,
                    "sess",
                    raw_s.get("sessionId") or raw_s.get("session_id"),
                )
                if (
                    await db.execute(
                        select(TableSession.session_id).where(TableSession.session_id == sid)
                    )
                ).scalar_one_or_none() is not None:
                    continue
                tid = _stable_uuid(
                    staff.restaurant_id,
                    "tbl",
                    raw_s.get("tableId") or raw_s.get("table_id"),
                )
                tcode = str(raw_s.get("tableCode") or raw_s.get("table_code") or "").strip().upper()
                tbl = tbl_by_id.get(tid) or tbl_by_code.get(tcode)
                if tbl is None:
                    continue
                created_at = _parse_iso_dt(
                    raw_s.get("createdAt") or raw_s.get("created_at"), fallback=now
                )
                closed_raw = raw_s.get("closedAt") or raw_s.get("closed_at")
                db.add(
                    TableSession(
                        session_id=sid,
                        restaurant_id=staff.restaurant_id,
                        table_id=tbl.id,
                        table_code=tbl.code,
                        status="closed",
                        guest_count=max(
                            1,
                            int(raw_s.get("guestCount", raw_s.get("guest_count", 2)) or 2),
                        ),
                        customer_note=str(
                            raw_s.get("customerNote") or raw_s.get("customer_note") or ""
                        ).strip()[:240],
                        kot_ids=[str(k) for k in (raw_s.get("kotIds") or raw_s.get("kot_ids") or [])],
                        opened_by_name=str(
                            raw_s.get("verifiedByWaiterName")
                            or raw_s.get("opened_by_name")
                            or staff.display_name
                        ),
                        created_at=created_at,
                        closed_at=_parse_iso_dt(closed_raw, fallback=created_at),
                    )
                )
                sess_count += 1
            counts["sessions"] = sess_count

        if phase in {"kots", "all"}:
            kot_count = 0
            for raw_k in body.get("kots") or []:
                if not isinstance(raw_k, dict):
                    continue
                kid = _stable_uuid(staff.restaurant_id, "kot", raw_k.get("id"))
                idem = _stable_uuid(
                    staff.restaurant_id,
                    "kot_idem",
                    raw_k.get("idempotencyKey") or raw_k.get("idempotency_key") or raw_k.get("id"),
                )
                dup = (
                    await db.execute(
                        select(KotOrder.id).where(
                            (KotOrder.id == kid) | (KotOrder.idempotency_key == idem)
                        )
                    )
                ).scalar_one_or_none()
                if dup is not None:
                    continue
                src = str(raw_k.get("source") or "table")
                if src not in {"table", "customerSelfOrder", "takeawayDirectBill"}:
                    src = "table"
                st = str(raw_k.get("status") or "served")
                if st not in {"newOrder", "preparing", "ready", "served", "voided"}:
                    st = "served"
                created_at = _parse_iso_dt(
                    raw_k.get("createdAt") or raw_k.get("created_at"), fallback=now
                )
                db.add(
                    KotOrder(
                        id=kid,
                        restaurant_id=staff.restaurant_id,
                        idempotency_key=idem,
                        kot_number=str(
                            raw_k.get("kotNumber") or raw_k.get("kot_number") or "KOT-0001"
                        ).strip()[:40],
                        session_id=None,
                        table_id=None,
                        table_code=raw_k.get("tableCode") or raw_k.get("table_code"),
                        source=src,
                        status=st,
                        items=list(raw_k.get("items") or []),
                        notes=str(raw_k.get("notes") or "").strip()[:300],
                        created_by_user_id=str(
                            raw_k.get("createdByUserId")
                            or raw_k.get("created_by_user_id")
                            or staff.user_id
                        ),
                        created_by_name=str(
                            raw_k.get("createdByName")
                            or raw_k.get("created_by_name")
                            or staff.display_name
                        ),
                        created_at=created_at,
                        updated_at=_parse_iso_dt(
                            raw_k.get("updatedAt") or raw_k.get("updated_at"), fallback=created_at
                        ),
                    )
                )
                kot_count += 1
            counts["kots"] = kot_count

        if phase in {"bills", "all"}:
            bill_count = 0
            for raw_b in body.get("bills") or []:
                if not isinstance(raw_b, dict):
                    continue
                bid = _stable_uuid(staff.restaurant_id, "bill", raw_b.get("id"))
                idem = _stable_uuid(
                    staff.restaurant_id,
                    "bill_idem",
                    raw_b.get("idempotencyKey") or raw_b.get("idempotency_key") or raw_b.get("id"),
                )
                bill_no = str(
                    raw_b.get("billNumber") or raw_b.get("bill_number") or f"IMP-{str(bid)[:8]}"
                ).strip()[:64]
                dup = (
                    await db.execute(
                        select(Bill.id).where(
                            (Bill.id == bid)
                            | (Bill.idempotency_key == idem)
                            | (Bill.bill_number == bill_no)
                        )
                    )
                ).scalars().first()
                if dup is not None:
                    continue
                order_type = str(raw_b.get("orderType") or raw_b.get("order_type") or "directCounter")
                if order_type not in {"table", "directCounter", "takeaway"}:
                    order_type = "directCounter"
                disc_type = str(raw_b.get("discountType") or raw_b.get("discount_type") or "none")
                if disc_type not in {"none", "flatInr", "percent"}:
                    disc_type = "none"
                pay_mode = str(raw_b.get("paymentMode") or raw_b.get("payment_mode") or "cash")
                if pay_mode not in {"cash", "upi", "card", "split"}:
                    pay_mode = "cash"
                origin = str(raw_b.get("originMode") or raw_b.get("origin_mode") or "cloud")
                if origin not in {"cloud", "offline_outbox"}:
                    origin = "cloud"
                created_at = _parse_iso_dt(
                    raw_b.get("createdAt") or raw_b.get("created_at"), fallback=now
                )
                db.add(
                    Bill(
                        id=bid,
                        restaurant_id=staff.restaurant_id,
                        idempotency_key=idem,
                        bill_number=bill_no,
                        origin_mode=origin,
                        order_type=order_type,
                        session_id=None,
                        table_id=None,
                        table_code=raw_b.get("tableCode") or raw_b.get("table_code"),
                        items=list(raw_b.get("items") or []),
                        subtotal=max(Decimal("0"), round_money(raw_b.get("subtotal", 0))),
                        gst_enabled=bool(raw_b.get("gstEnabled", raw_b.get("gst_enabled", True))),
                        cgst_amount=round_money(
                            raw_b.get("cgstAmount", raw_b.get("cgst_amount", 0))
                        ),
                        sgst_amount=round_money(
                            raw_b.get("sgstAmount", raw_b.get("sgst_amount", 0))
                        ),
                        total_tax=round_money(raw_b.get("totalTax", raw_b.get("total_tax", 0))),
                        tax_breakdown=dict(
                            raw_b.get("taxBreakdown") or raw_b.get("tax_breakdown") or {}
                        ),
                        discount_type=disc_type,
                        discount_value=round_money(
                            raw_b.get("discountValue", raw_b.get("discount_value", 0))
                        ),
                        discount_amount=round_money(
                            raw_b.get("discountAmount", raw_b.get("discount_amount", 0))
                        ),
                        grand_total=max(
                            Decimal("0"),
                            round_money(raw_b.get("grandTotal", raw_b.get("grand_total", 0))),
                        ),
                        payment_mode=pay_mode,
                        payment_breakdown=dict(
                            raw_b.get("paymentBreakdown") or raw_b.get("payment_breakdown") or {}
                        ),
                        cash_received=round_money(
                            raw_b.get("cashReceived", raw_b.get("cash_received", 0))
                        ),
                        change_due=round_money(raw_b.get("changeDue", raw_b.get("change_due", 0))),
                        created_by_user_id=str(
                            raw_b.get("createdByUserId")
                            or raw_b.get("created_by_user_id")
                            or staff.user_id
                        ),
                        created_by_name=str(
                            raw_b.get("createdByName")
                            or raw_b.get("created_by_name")
                            or staff.display_name
                        ),
                        created_at=created_at,
                        is_voided=bool(raw_b.get("isVoided", raw_b.get("is_voided", False))),
                        void_reason=str(
                            raw_b.get("voidReason") or raw_b.get("void_reason") or ""
                        ).strip()[:240],
                        voided_by_user_id=raw_b.get("voidedByUserId")
                        or raw_b.get("voided_by_user_id"),
                        voided_at=_parse_iso_dt(
                            raw_b.get("voidedAt") or raw_b.get("voided_at"), fallback=created_at
                        )
                        if (raw_b.get("voidedAt") or raw_b.get("voided_at"))
                        else None,
                        customer_name=str(
                            raw_b.get("customerName") or raw_b.get("customer_name") or ""
                        ).strip()[:120],
                        customer_phone=str(
                            raw_b.get("customerPhone") or raw_b.get("customer_phone") or ""
                        ).strip()[:40],
                        notes=str(raw_b.get("notes") or "").strip()[:300],
                    )
                )
                bill_count += 1
            counts["bills"] = bill_count

        if phase in {"expenses", "all"}:
            exp_count = 0
            for raw_e in body.get("expenses") or []:
                if not isinstance(raw_e, dict):
                    continue
                eid = _stable_uuid(staff.restaurant_id, "exp", raw_e.get("id"))
                idem = _stable_uuid(
                    staff.restaurant_id,
                    "exp_idem",
                    raw_e.get("idempotencyKey") or raw_e.get("idempotency_key") or raw_e.get("id"),
                )
                dup = (
                    await db.execute(
                        select(Expense.id).where(
                            (Expense.id == eid) | (Expense.idempotency_key == idem)
                        )
                    )
                ).scalars().first()
                if dup is not None:
                    continue
                pay_mode = str(raw_e.get("paymentMode") or raw_e.get("payment_mode") or "cash")
                if pay_mode not in {"cash", "upi", "card", "split"}:
                    pay_mode = "cash"
                exp_date = _parse_iso_dt(
                    raw_e.get("date") or raw_e.get("expenseDate") or raw_e.get("expense_date"),
                    fallback=now,
                )
                db.add(
                    Expense(
                        id=eid,
                        restaurant_id=staff.restaurant_id,
                        idempotency_key=idem,
                        title=str(raw_e.get("title") or "Expense").strip()[:160],
                        category=str(raw_e.get("category") or "General").strip()[:80],
                        amount=max(Decimal("0"), round_money(raw_e.get("amount", 0))),
                        payment_mode=pay_mode,
                        notes=str(raw_e.get("notes") or "").strip()[:300],
                        expense_date=exp_date,
                        created_by_user_id=str(
                            raw_e.get("createdByUserId")
                            or raw_e.get("created_by_user_id")
                            or staff.user_id
                        ),
                        created_by_name=str(
                            raw_e.get("createdByName")
                            or raw_e.get("created_by_name")
                            or staff.display_name
                        ),
                        created_at=_parse_iso_dt(
                            raw_e.get("createdAt") or raw_e.get("created_at"), fallback=exp_date
                        ),
                    )
                )
                exp_count += 1
            counts["expenses"] = exp_count

        if phase in {"finalize", "all"}:
            counter = (
                await db.execute(
                    select(RestaurantCounter)
                    .where(RestaurantCounter.restaurant_id == staff.restaurant_id)
                    .with_for_update()
                )
            ).scalar_one_or_none()
            if counter is not None:
                req_kot = int(body.get("next_kot_seq") or 0)
                req_bill = int(body.get("next_bill_seq") or 0)
                if req_kot > counter.next_kot_seq:
                    counter.next_kot_seq = req_kot
                if req_bill > counter.next_bill_seq:
                    counter.next_bill_seq = req_bill
            await append_audit_log(
                db,
                restaurant_id=staff.restaurant_id,
                category="backups",
                severity="info",
                action="CLOUD_DATA_UPLOADED",
                message=f"{staff.display_name} uploaded local/backup dataset directly to Cloud.",
                user_id=str(staff.user_id),
                user_name=staff.display_name,
                user_role=staff.role,
                device_id=staff.device_id or "cloud",
                metadata={"phase": phase},
            )
            ev = await record_sync_event(
                db,
                restaurant_id=staff.restaurant_id,
                event_type="FULL_RELOAD",
                audience="all_tenant",
                payload={},
            )
            reload_seq = ev.event_seq
            should_broadcast_reload = True

        await db.flush()

    if should_broadcast_reload:
        await ws_hub.publish_tenant_event(
            restaurant_id=staff.restaurant_id,
            event_type="FULL_RELOAD",
            payload={},
            audience="all_tenant",
            event_seq=reload_seq,
        )

    return {"status": "ok", "phase": phase, "counts": counts}
