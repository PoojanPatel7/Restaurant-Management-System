from __future__ import annotations

import uuid
from datetime import UTC, datetime
from decimal import Decimal
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Request, Response
from sqlalchemy import select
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
    serialize_bill,
    serialize_session_for_staff,
    serialize_table,
)
from app.db.models import (
    Bill,
    KotOrder,
    MenuItem,
    Restaurant,
    RestaurantCounter,
    RestaurantTable,
    TableSession,
)
from app.db.session import with_tenant
from app.schemas.orders import BillCreateRequest, VoidBillRequest
from app.ws.hub import ws_hub

router = APIRouter(prefix="/api/v1/bills", tags=["bills"])


def _can_read_bills(staff: StaffPrincipal) -> bool:
    return (
        staff.role == "admin"
        or has_permission(staff, "canMakeDirectBill")
        or has_permission(staff, "canCloseSession")
        or has_permission(staff, "canAccessReports")
    )


@router.get("")
async def list_bills(
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> list[dict[str, Any]]:
    if not _can_read_bills(staff):
        raise HTTPException(status_code=403, detail="Insufficient permissions to view bills.")
    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        res = await db.execute(select(Bill).order_by(Bill.created_at.desc()))
        return [serialize_bill(b) for b in res.scalars().all()]


@router.get("/{bill_id}")
async def get_bill(
    bill_id: uuid.UUID,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    if not _can_read_bills(staff):
        raise HTTPException(status_code=403, detail="Insufficient permissions to view bills.")
    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        res = await db.execute(select(Bill).where(Bill.id == bill_id))
        bill = res.scalar_one_or_none()
        if bill is None:
            raise HTTPException(status_code=404, detail="Bill not found.")
        return serialize_bill(bill)


@router.post("", status_code=201)
async def create_bill(
    body: BillCreateRequest,
    request: Request,
    response: Response,
    staff: StaffPrincipal = Depends(get_current_staff),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    if (
        staff.role != "admin"
        and not has_permission(staff, "canMakeDirectBill")
        and not has_permission(staff, "canCloseSession")
    ):
        raise HTTPException(status_code=403, detail="Billing permission required.")
    if body.session_id is not None and staff.role != "admin" and not has_permission(
        staff, "canCloseSession"
    ):
        raise HTTPException(
            status_code=403, detail="Session settlement requires close-session permission."
        )

    session_maker = get_session_maker(request)
    bill_payload: dict[str, Any] = {}
    sess_payload: dict[str, Any] | None = None
    table_payload: dict[str, Any] | None = None
    settled_session_id: uuid.UUID | None = None
    settled_table_id: str | None = None
    ev_bill_seq: int | None = None
    ev_sess_seq: int | None = None
    ev_tbl_seq: int | None = None

    try:
        async with with_tenant(session_maker, staff.restaurant_id) as db:
            idem_res = await db.execute(
                select(Bill).where(Bill.idempotency_key == body.idempotency_key)
            )
            existing_idem = idem_res.scalar_one_or_none()
            if existing_idem is not None:
                response.status_code = 200
                return serialize_bill(existing_idem)

            rest_res = await db.execute(
                select(Restaurant).where(Restaurant.id == staff.restaurant_id)
            )
            rest = rest_res.scalar_one()

            menu_res = await db.execute(select(MenuItem))
            menu_by_id = {str(m.id): m for m in menu_res.scalars().all()}

            allow_custom = can_use_custom_items(staff)
            sess: TableSession | None = None
            table: RestaurantTable | None = None
            resolved_items: list[dict[str, Any]] = []

            if body.session_id is not None:
                sess_res = await db.execute(
                    select(TableSession)
                    .where(TableSession.session_id == body.session_id)
                    .with_for_update()
                )
                sess = sess_res.scalar_one_or_none()
                if sess is None:
                    raise HTTPException(status_code=404, detail="Table session not found.")
                if sess.status == "closed":
                    raise HTTPException(
                        status_code=409,
                        detail="This table session is already closed and billed.",
                    )

                dup_bill_res = await db.execute(
                    select(Bill.id).where(
                        Bill.session_id == sess.session_id, Bill.is_voided.is_(False)
                    )
                )
                if dup_bill_res.scalar_one_or_none() is not None:
                    raise HTTPException(
                        status_code=409,
                        detail="A bill has already been created for this session.",
                    )

                # Always reject tampered prices if caller supplied items
                if body.items:
                    try:
                        resolve_authoritative_items(
                            body.items,
                            menu_by_id,
                            require_available=False,
                            allow_custom_items=allow_custom,
                            reject_price_tamper=True,
                        )
                    except BillingValidationError as exc:
                        raise HTTPException(
                            status_code=exc.status_code, detail=exc.message
                        ) from exc

                kots_res = await db.execute(
                    select(KotOrder)
                    .where(
                        KotOrder.session_id == sess.session_id,
                        KotOrder.status != "voided",
                    )
                    .order_by(KotOrder.created_at.asc())
                )
                kot_items: list[dict[str, Any]] = []
                for kot in kots_res.scalars().all():
                    for it in kot.items or []:
                        if not it.get("isVoided") and int(it.get("qty", 0)) > 0:
                            kot_items.append(it)

                if kot_items:
                    resolved_items = resolve_authoritative_items(
                        kot_items,
                        menu_by_id,
                        require_available=False,
                        allow_custom_items=allow_custom,
                        reject_price_tamper=False,
                    )
                elif body.items:
                    resolved_items = resolve_authoritative_items(
                        body.items,
                        menu_by_id,
                        require_available=False,
                        allow_custom_items=allow_custom,
                        reject_price_tamper=True,
                    )
                else:
                    raise HTTPException(
                        status_code=400, detail="No active KOT items found to settle this session."
                    )

                tbl_res = await db.execute(
                    select(RestaurantTable)
                    .where(RestaurantTable.id == sess.table_id)
                    .with_for_update()
                )
                table = tbl_res.scalar_one_or_none()
            else:
                if not body.items:
                    raise HTTPException(
                        status_code=400, detail="Direct Counter / Takeaway bills require items."
                    )
                try:
                    resolved_items = resolve_authoritative_items(
                        body.items,
                        menu_by_id,
                        require_available=False,
                        allow_custom_items=allow_custom,
                        reject_price_tamper=True,
                    )
                except BillingValidationError as exc:
                    raise HTTPException(status_code=exc.status_code, detail=exc.message) from exc

            can_disc = staff.role == "admin" or bool(
                staff.permissions.get("canApplyDiscount", False)
            )
            max_disc_pct = (
                Decimal("100.00")
                if staff.role == "admin"
                else Decimal(str(staff.permissions.get("maxDiscountPercent", 0.0)))
            )

            split_cash = body.split_cash
            split_upi = body.split_upi
            split_card = body.split_card
            if body.payment_mode == "split" and body.payment_breakdown and (
                split_cash == 0 and split_upi == 0 and split_card == 0
            ):
                split_cash = body.payment_breakdown.get("cash", 0.0)
                split_upi = body.payment_breakdown.get("upi", 0.0)
                split_card = body.payment_breakdown.get("card", 0.0)

            try:
                comp = compute_bill(
                    items=resolved_items,
                    gst_enabled=body.gst_enabled,
                    discount_type=body.discount_type,
                    discount_value=body.discount_value,
                    can_apply_discount=can_disc,
                    max_discount_percent=max_disc_pct,
                    payment_mode=body.payment_mode,
                    cash_received=body.cash_received,
                    split_cash=split_cash,
                    split_upi=split_upi,
                    split_card=split_card,
                    reject_unauthorized_discount=True,
                )
            except BillingValidationError as exc:
                raise HTTPException(status_code=exc.status_code, detail=exc.message) from exc

            # Reject tampered client totals when supplied
            if body.subtotal is not None and abs(
                round_money(body.subtotal) - comp.subtotal
            ) > Decimal("0.05"):
                raise HTTPException(
                    status_code=422,
                    detail="Submitted subtotal does not match authoritative menu calculation.",
                )
            if body.total_tax is not None and abs(
                round_money(body.total_tax) - comp.total_tax
            ) > Decimal("0.05"):
                raise HTTPException(
                    status_code=422,
                    detail="Submitted tax does not match authoritative GST calculation.",
                )
            if body.grand_total is not None and abs(
                round_money(body.grand_total) - comp.grand_total
            ) > Decimal("0.05"):
                raise HTTPException(
                    status_code=422,
                    detail="Submitted grand_total does not match authoritative calculation.",
                )

            counter_res = await db.execute(
                select(RestaurantCounter)
                .where(RestaurantCounter.restaurant_id == staff.restaurant_id)
                .with_for_update()
            )
            counter = counter_res.scalar_one()
            seq = int(counter.next_bill_seq)
            counter.next_bill_seq = seq + 1
            now = datetime.now(UTC)
            day_str = now.strftime("%Y%m%d")
            bill_number = f"PG-{day_str}-{seq:04d}"

            bill = Bill(
                id=uuid.uuid4(),
                restaurant_id=staff.restaurant_id,
                idempotency_key=body.idempotency_key,
                bill_number=bill_number,
                origin_mode="cloud",
                order_type="table" if sess is not None else body.order_type,
                session_id=sess.session_id if sess is not None else None,
                table_id=sess.table_id if sess is not None else body.table_id,
                table_code=sess.table_code if sess is not None else body.table_code,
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
                created_at=now,
                customer_name=body.customer_name.strip(),
                customer_phone=body.customer_phone.strip(),
                notes=body.notes.strip(),
            )
            db.add(bill)

            if sess is not None:
                sess.status = "closed"
                sess.closed_at = now
                sess.table_pin_hmac = None
                sess.table_pin_cipher = None
                sess.token_version += 1
                settled_session_id = sess.session_id
                if table is not None:
                    settled_table_id = str(table.id)
                    if table.current_session_id == sess.session_id:
                        table.status = "free"
                        table.current_session_id = None

            await db.flush()
            bill_payload = serialize_bill(bill)
            if sess is not None:
                sess_payload = serialize_session_for_staff(sess, settings, include_pin=False)
            if table is not None:
                table_payload = serialize_table(table, rest, settings)

            await append_audit_log(
                db,
                restaurant_id=staff.restaurant_id,
                category="billing",
                action="BILL_CREATED",
                message=f"Created bill {bill.bill_number} (₹{float(bill.grand_total):.2f}).",
                user_id=str(staff.user_id),
                user_name=staff.display_name,
                user_role=staff.role,
                device_id=staff.device_id or "cloud",
                metadata={
                    "billId": str(bill.id),
                    "billNumber": bill.bill_number,
                    "grandTotal": float(bill.grand_total),
                },
            )
            ev_b = await record_sync_event(
                db,
                restaurant_id=staff.restaurant_id,
                event_type="BILL_CREATED",
                audience="billing",
                payload=bill_payload,
            )
            ev_bill_seq = ev_b.event_seq
            if sess_payload is not None:
                ev_s = await record_sync_event(
                    db,
                    restaurant_id=staff.restaurant_id,
                    event_type="SESSION_CLOSED",
                    audience="staff",
                    payload=sess_payload,
                )
                ev_sess_seq = ev_s.event_seq
            if table_payload is not None:
                ev_t = await record_sync_event(
                    db,
                    restaurant_id=staff.restaurant_id,
                    event_type="TABLE_UPDATED",
                    audience="all_tenant",
                    payload=table_payload,
                )
                ev_tbl_seq = ev_t.event_seq
    except IntegrityError as exc:
        raise HTTPException(
            status_code=409,
            detail="A non-voided bill already exists for this session or idempotency key.",
        ) from exc

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="BILL_CREATED",
        payload=bill_payload,
        audience="billing",
        event_seq=ev_bill_seq,
    )
    if sess_payload is not None and settled_session_id is not None:
        guest_receipt = {
            "bill_number": bill_payload["bill_number"],
            "items": bill_payload["items"],
            "subtotal": bill_payload["subtotal"],
            "gst_enabled": bill_payload["gst_enabled"],
            "cgst_amount": bill_payload["cgst_amount"],
            "sgst_amount": bill_payload["sgst_amount"],
            "total_tax": bill_payload["total_tax"],
            "discount_amount": bill_payload["discount_amount"],
            "grand_total": bill_payload["grand_total"],
            "payment_mode": bill_payload["payment_mode"],
            "created_at": bill_payload["created_at"],
        }
        await ws_hub.publish_tenant_event(
            restaurant_id=staff.restaurant_id,
            event_type="SESSION_CLOSED",
            payload=sess_payload,
            audience="staff",
            event_seq=ev_sess_seq,
            guest_payload={
                "session_id": str(settled_session_id),
                "status": "closed",
                "receipt": guest_receipt,
            },
            guest_session_id=str(settled_session_id),
            close_guest_code=4003,
            close_guest_reason="Bill settled and session closed",
        )
        await ws_hub.disconnect_guests_for_session(
            staff.restaurant_id,
            settled_session_id,
            code=4003,
            reason="Bill settled and session closed",
        )
    if table_payload is not None and settled_table_id is not None:
        await ws_hub.publish_tenant_event(
            restaurant_id=staff.restaurant_id,
            event_type="TABLE_UPDATED",
            payload=table_payload,
            audience="all_tenant",
            event_seq=ev_tbl_seq,
            guest_payload={"table_id": settled_table_id, "table_state": "free"},
            guest_table_id=settled_table_id,
        )

    return bill_payload


@router.post("/{bill_id}/void")
async def void_bill(
    bill_id: uuid.UUID,
    body: VoidBillRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    if staff.role != "admin" and not has_permission(staff, "canVoidItem"):
        raise HTTPException(status_code=403, detail="Void permission required.")

    session_maker = get_session_maker(request)
    bill_payload: dict[str, Any] = {}
    ev_seq: int | None = None

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        res = await db.execute(select(Bill).where(Bill.id == bill_id).with_for_update())
        bill = res.scalar_one_or_none()
        if bill is None:
            raise HTTPException(status_code=404, detail="Bill not found.")
        if bill.is_voided:
            raise HTTPException(
                status_code=409,
                detail="Voided bills are immutable and cannot be modified or re-voided.",
            )

        now = datetime.now(UTC)
        reason = body.reason.strip()
        bill.is_voided = True
        bill.void_reason = reason
        bill.voided_by_user_id = str(staff.user_id)
        bill.voided_at = now
        await db.flush()
        bill_payload = serialize_bill(bill)

        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="billing",
            severity="critical",
            action="BILL_VOIDED",
            message=f"Voided bill {bill.bill_number}: {reason}",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"billId": str(bill.id), "billNumber": bill.bill_number, "reason": reason},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="BILL_UPDATED",
            audience="billing",
            payload=bill_payload,
        )
        ev_seq = ev.event_seq

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="BILL_UPDATED",
        payload=bill_payload,
        audience="billing",
        event_seq=ev_seq,
    )
    return bill_payload
