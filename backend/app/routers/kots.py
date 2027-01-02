from __future__ import annotations

import uuid
from datetime import UTC, datetime
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Request, Response
from sqlalchemy import select

from app.config import Settings, get_settings
from app.core.audit_chain import append_audit_log
from app.core.billing_engine import BillingValidationError, resolve_authoritative_items
from app.core.deps import (
    StaffPrincipal,
    can_use_custom_items,
    get_current_staff,
    get_session_maker,
    has_permission,
)
from app.core.kot_engine import (
    KotWorkflowError,
    apply_serve_ready_items,
    apply_status_change,
    apply_toggle_item_ready,
    apply_toggle_item_served,
    apply_void_item,
)
from app.core.sync_helper import (
    record_sync_event,
    serialize_kot,
    serialize_kot_for_guest,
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
from app.schemas.orders import KotCreateRequest, KotStatusRequest, KotVoidItemRequest
from app.ws.hub import ws_hub

router = APIRouter(prefix="/api/v1/kots", tags=["kots"])


async def _publish_kot_event(
    *,
    restaurant_id: uuid.UUID,
    event_type: str,
    kot_payload: dict[str, Any],
    guest_kot_payload: dict[str, Any] | None,
    session_id_str: str | None,
    table_id_str: str | None,
    event_seq: int | None,
) -> None:
    await ws_hub.publish_tenant_event(
        restaurant_id=restaurant_id,
        event_type=event_type,
        payload=kot_payload,
        audience="kitchen",
        event_seq=event_seq,
        guest_payload=guest_kot_payload,
        guest_session_id=session_id_str,
        guest_table_id=table_id_str,
    )


@router.get("")
async def list_kots(
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> list[dict[str, Any]]:
    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        res = await db.execute(select(KotOrder).order_by(KotOrder.created_at.desc()))
        return [serialize_kot(k) for k in res.scalars().all()]


@router.post("", status_code=201)
async def create_kot(
    body: KotCreateRequest,
    request: Request,
    response: Response,
    staff: StaffPrincipal = Depends(get_current_staff),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    if staff.role == "kitchen":
        raise HTTPException(status_code=403, detail="Kitchen role cannot create new KOTs.")

    session_maker = get_session_maker(request)
    kot_payload: dict[str, Any] = {}
    guest_kot_payload: dict[str, Any] | None = None
    session_id_str: str | None = None
    table_id_str: str | None = None
    ev_seq: int | None = None
    reopened_table_payload: dict[str, Any] | None = None
    reopened_table_id: str | None = None
    ev_tbl_seq: int | None = None
    reopened_sess_payload: dict[str, Any] | None = None
    ev_sess_seq: int | None = None

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        existing_res = await db.execute(
            select(KotOrder).where(KotOrder.idempotency_key == body.idempotency_key)
        )
        existing = existing_res.scalar_one_or_none()
        if existing is not None:
            response.status_code = 200
            return serialize_kot(existing)

        sess: TableSession | None = None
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
                    detail="Cannot add a new KOT to a closed table session.",
                )
            bill_res = await db.execute(
                select(Bill.id).where(
                    Bill.session_id == sess.session_id, Bill.is_voided.is_(False)
                )
            )
            if bill_res.scalar_one_or_none() is not None:
                raise HTTPException(
                    status_code=409,
                    detail="Cannot add a new KOT to an already billed table session.",
                )

        menu_res = await db.execute(select(MenuItem))
        menu_by_id = {str(m.id): m for m in menu_res.scalars().all()}
        try:
            resolved_items = resolve_authoritative_items(
                body.items,
                menu_by_id,
                require_available=True,
                allow_custom_items=can_use_custom_items(staff),
                reject_price_tamper=True,
            )
        except BillingValidationError as exc:
            raise HTTPException(status_code=exc.status_code, detail=exc.message) from exc

        counter_res = await db.execute(
            select(RestaurantCounter)
            .where(RestaurantCounter.restaurant_id == staff.restaurant_id)
            .with_for_update()
        )
        counter = counter_res.scalar_one()
        seq = int(counter.next_kot_seq)
        counter.next_kot_seq = seq + 1
        kot_number = f"KOT-{seq:04d}"

        now = datetime.now(UTC)
        kot = KotOrder(
            id=uuid.uuid4(),
            restaurant_id=staff.restaurant_id,
            idempotency_key=body.idempotency_key,
            kot_number=kot_number,
            session_id=sess.session_id if sess else body.session_id,
            table_id=sess.table_id if sess else body.table_id,
            table_code=sess.table_code if sess else body.table_code,
            source=body.source,
            status="newOrder",
            items=resolved_items,
            notes=body.notes.strip(),
            created_by_user_id=str(staff.user_id),
            created_by_name=staff.display_name,
            created_at=now,
            updated_at=now,
        )
        db.add(kot)
        await db.flush()

        if sess is not None:
            was_billing = sess.status == "billing"
            sess.kot_ids = [*list(sess.kot_ids or []), str(kot.id)]
            session_id_str = str(sess.session_id)
            if was_billing:
                sess.status = "open"
                rest = (
                    await db.execute(
                        select(Restaurant).where(Restaurant.id == staff.restaurant_id)
                    )
                ).scalar_one()
                table = (
                    await db.execute(
                        select(RestaurantTable)
                        .where(RestaurantTable.id == sess.table_id)
                        .with_for_update()
                    )
                ).scalar_one_or_none()
                await db.flush()
                if table is not None:
                    table.status = "activeSession"
                    await db.flush()
                    reopened_table_id = str(table.id)
                    reopened_table_payload = serialize_table(table, rest, settings)
                    ev_tbl = await record_sync_event(
                        db,
                        restaurant_id=staff.restaurant_id,
                        event_type="TABLE_UPDATED",
                        audience="all_tenant",
                        payload=reopened_table_payload,
                    )
                    ev_tbl_seq = ev_tbl.event_seq
                reopened_sess_payload = serialize_session_for_staff(
                    sess, settings, include_pin=True
                )
                ev_sess = await record_sync_event(
                    db,
                    restaurant_id=staff.restaurant_id,
                    event_type="SESSION_UPDATED",
                    audience="staff",
                    payload=reopened_sess_payload,
                )
                ev_sess_seq = ev_sess.event_seq

        table_id_str = str(kot.table_id) if kot.table_id else None
        kot_payload = serialize_kot(kot)
        guest_kot_payload = (
            serialize_kot_for_guest(kot) if (session_id_str or table_id_str) else None
        )
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="ordersKot",
            action="KOT_CREATED",
            message=f"Created {kot_number} ({kot.source}) for {kot.table_code or 'Counter'}.",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            device_id=staff.device_id or "cloud",
            metadata={"kotId": str(kot.id), "kotNumber": kot_number},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="KOT_CREATED",
            audience="kitchen",
            payload=kot_payload,
        )
        ev_seq = ev.event_seq

    await _publish_kot_event(
        restaurant_id=staff.restaurant_id,
        event_type="KOT_CREATED",
        kot_payload=kot_payload,
        guest_kot_payload=guest_kot_payload,
        session_id_str=session_id_str,
        table_id_str=table_id_str,
        event_seq=ev_seq,
    )
    if reopened_table_payload is not None and reopened_table_id is not None:
        await ws_hub.publish_tenant_event(
            restaurant_id=staff.restaurant_id,
            event_type="TABLE_UPDATED",
            payload=reopened_table_payload,
            audience="all_tenant",
            event_seq=ev_tbl_seq,
            guest_payload={"table_id": reopened_table_id, "table_state": "open"},
            guest_table_id=reopened_table_id,
        )
    if reopened_sess_payload is not None:
        await ws_hub.publish_tenant_event(
            restaurant_id=staff.restaurant_id,
            event_type="SESSION_UPDATED",
            payload=reopened_sess_payload,
            audience="staff",
            event_seq=ev_sess_seq,
        )
    return kot_payload


async def _load_kot_lock_context(
    db: Any, kot_id: uuid.UUID
) -> tuple[KotOrder, str | None, bool]:
    res = await db.execute(select(KotOrder).where(KotOrder.id == kot_id).with_for_update())
    kot = res.scalar_one_or_none()
    if kot is None:
        raise HTTPException(status_code=404, detail="KOT not found.")

    session_status: str | None = None
    has_active_bill = False
    if kot.session_id is not None:
        sess_res = await db.execute(
            select(TableSession.status).where(TableSession.session_id == kot.session_id)
        )
        session_status = sess_res.scalar_one_or_none()
        bill_res = await db.execute(
            select(Bill.id).where(
                Bill.session_id == kot.session_id, Bill.is_voided.is_(False)
            )
        )
        has_active_bill = bill_res.scalar_one_or_none() is not None
    return kot, session_status, has_active_bill


@router.post("/{kot_id}/items/{item_index}/ready")
async def toggle_kot_item_ready(
    kot_id: uuid.UUID,
    item_index: int,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    kot_payload: dict[str, Any] = {}
    guest_kot_payload: dict[str, Any] | None = None
    session_id_str: str | None = None
    table_id_str: str | None = None
    ev_seq: int | None = None

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        kot, session_status, has_bill = await _load_kot_lock_context(db, kot_id)
        try:
            apply_toggle_item_ready(
                kot,
                item_index,
                datetime.now(UTC),
                session_status=session_status,
                has_active_bill=has_bill,
            )
        except KotWorkflowError as exc:
            raise HTTPException(status_code=exc.status_code, detail=exc.message) from exc

        await db.flush()
        session_id_str = str(kot.session_id) if kot.session_id else None
        table_id_str = str(kot.table_id) if kot.table_id else None
        kot_payload = serialize_kot(kot)
        guest_kot_payload = (
            serialize_kot_for_guest(kot) if (session_id_str or table_id_str) else None
        )
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="ordersKot",
            action="KOT_ITEM_READY",
            message=(
                f"{kot.kot_number}: item #{item_index} "
                f"ready={kot.items[item_index].get('isDone')}."
            ),
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"kotId": str(kot.id), "itemIndex": item_index, "status": kot.status},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="KOT_UPDATED",
            audience="kitchen",
            payload=kot_payload,
        )
        ev_seq = ev.event_seq

    await _publish_kot_event(
        restaurant_id=staff.restaurant_id,
        event_type="KOT_UPDATED",
        kot_payload=kot_payload,
        guest_kot_payload=guest_kot_payload,
        session_id_str=session_id_str,
        table_id_str=table_id_str,
        event_seq=ev_seq,
    )
    return kot_payload


@router.post("/{kot_id}/items/{item_index}/serve")
async def toggle_kot_item_served(
    kot_id: uuid.UUID,
    item_index: int,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    kot_payload: dict[str, Any] = {}
    guest_kot_payload: dict[str, Any] | None = None
    session_id_str: str | None = None
    table_id_str: str | None = None
    ev_seq: int | None = None

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        kot, session_status, has_bill = await _load_kot_lock_context(db, kot_id)
        try:
            apply_toggle_item_served(
                kot,
                item_index,
                datetime.now(UTC),
                session_status=session_status,
                has_active_bill=has_bill,
            )
        except KotWorkflowError as exc:
            raise HTTPException(status_code=exc.status_code, detail=exc.message) from exc

        await db.flush()
        session_id_str = str(kot.session_id) if kot.session_id else None
        table_id_str = str(kot.table_id) if kot.table_id else None
        kot_payload = serialize_kot(kot)
        guest_kot_payload = (
            serialize_kot_for_guest(kot) if (session_id_str or table_id_str) else None
        )
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="ordersKot",
            action="KOT_ITEM_SERVED",
            message=(
                f"{kot.kot_number}: item #{item_index} "
                f"served={kot.items[item_index].get('isServed')}."
            ),
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"kotId": str(kot.id), "itemIndex": item_index, "status": kot.status},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="KOT_UPDATED",
            audience="kitchen",
            payload=kot_payload,
        )
        ev_seq = ev.event_seq

    await _publish_kot_event(
        restaurant_id=staff.restaurant_id,
        event_type="KOT_UPDATED",
        kot_payload=kot_payload,
        guest_kot_payload=guest_kot_payload,
        session_id_str=session_id_str,
        table_id_str=table_id_str,
        event_seq=ev_seq,
    )
    return kot_payload


@router.post("/{kot_id}/items/{item_index}/void")
async def void_kot_item(
    kot_id: uuid.UUID,
    item_index: int,
    body: KotVoidItemRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    if staff.role != "admin" and not has_permission(staff, "canVoidItem"):
        raise HTTPException(status_code=403, detail="Void permission required.")

    session_maker = get_session_maker(request)
    kot_payload: dict[str, Any] = {}
    guest_kot_payload: dict[str, Any] | None = None
    session_id_str: str | None = None
    table_id_str: str | None = None
    ev_seq: int | None = None
    clean_reason = body.reason.strip()

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        kot, session_status, has_bill = await _load_kot_lock_context(db, kot_id)
        try:
            voided_item = apply_void_item(
                kot,
                item_index,
                clean_reason,
                datetime.now(UTC),
                session_status=session_status,
                has_active_bill=has_bill,
            )
        except KotWorkflowError as exc:
            raise HTTPException(status_code=exc.status_code, detail=exc.message) from exc

        await db.flush()
        session_id_str = str(kot.session_id) if kot.session_id else None
        table_id_str = str(kot.table_id) if kot.table_id else None
        kot_payload = serialize_kot(kot)
        guest_kot_payload = (
            serialize_kot_for_guest(kot) if (session_id_str or table_id_str) else None
        )
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="ordersKot",
            severity="warning",
            action="KOT_ITEM_VOIDED",
            message=(
                f"{kot.kot_number}: voided {voided_item.get('qty', 1)}x "
                f"{voided_item.get('name', 'item')} ({clean_reason})."
            ),
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            device_id=staff.device_id or "cloud",
            metadata={
                "kotId": str(kot.id),
                "itemIndex": item_index,
                "reason": clean_reason,
                "status": kot.status,
            },
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="KOT_UPDATED",
            audience="kitchen",
            payload=kot_payload,
        )
        ev_seq = ev.event_seq

    await _publish_kot_event(
        restaurant_id=staff.restaurant_id,
        event_type="KOT_UPDATED",
        kot_payload=kot_payload,
        guest_kot_payload=guest_kot_payload,
        session_id_str=session_id_str,
        table_id_str=table_id_str,
        event_seq=ev_seq,
    )
    return kot_payload


@router.post("/{kot_id}/serve-ready")
async def serve_ready_items(
    kot_id: uuid.UUID,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    kot_payload: dict[str, Any] = {}
    guest_kot_payload: dict[str, Any] | None = None
    session_id_str: str | None = None
    table_id_str: str | None = None
    ev_seq: int | None = None

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        kot, session_status, has_bill = await _load_kot_lock_context(db, kot_id)
        try:
            apply_serve_ready_items(
                kot,
                datetime.now(UTC),
                session_status=session_status,
                has_active_bill=has_bill,
            )
        except KotWorkflowError as exc:
            raise HTTPException(status_code=exc.status_code, detail=exc.message) from exc

        await db.flush()
        session_id_str = str(kot.session_id) if kot.session_id else None
        table_id_str = str(kot.table_id) if kot.table_id else None
        kot_payload = serialize_kot(kot)
        guest_kot_payload = (
            serialize_kot_for_guest(kot) if (session_id_str or table_id_str) else None
        )
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="ordersKot",
            action="KOT_READY_ITEMS_SERVED",
            message=f"Served ready items on {kot.kot_number}.",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"kotId": str(kot.id), "status": kot.status},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="KOT_UPDATED",
            audience="kitchen",
            payload=kot_payload,
        )
        ev_seq = ev.event_seq

    await _publish_kot_event(
        restaurant_id=staff.restaurant_id,
        event_type="KOT_UPDATED",
        kot_payload=kot_payload,
        guest_kot_payload=guest_kot_payload,
        session_id_str=session_id_str,
        table_id_str=table_id_str,
        event_seq=ev_seq,
    )
    return kot_payload


@router.post("/{kot_id}/status")
async def update_kot_status(
    kot_id: uuid.UUID,
    body: KotStatusRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    if (
        body.status == "voided"
        and staff.role != "admin"
        and not has_permission(staff, "canVoidItem")
    ):
        raise HTTPException(status_code=403, detail="Void permission required.")

    session_maker = get_session_maker(request)
    kot_payload: dict[str, Any] = {}
    guest_kot_payload: dict[str, Any] | None = None
    session_id_str: str | None = None
    table_id_str: str | None = None
    ev_seq: int | None = None

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        kot, session_status, has_bill = await _load_kot_lock_context(db, kot_id)
        try:
            apply_status_change(
                kot,
                body.status,
                datetime.now(UTC),
                session_status=session_status,
                has_active_bill=has_bill,
            )
        except KotWorkflowError as exc:
            raise HTTPException(status_code=exc.status_code, detail=exc.message) from exc

        await db.flush()
        session_id_str = str(kot.session_id) if kot.session_id else None
        table_id_str = str(kot.table_id) if kot.table_id else None
        kot_payload = serialize_kot(kot)
        guest_kot_payload = (
            serialize_kot_for_guest(kot) if (session_id_str or table_id_str) else None
        )
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="ordersKot",
            severity="warning" if body.status == "voided" else "info",
            action="KOT_STATUS_CHANGED",
            message=f"{kot.kot_number} moved to {body.status}.",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"kotId": str(kot.id), "status": kot.status},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="KOT_UPDATED",
            audience="kitchen",
            payload=kot_payload,
        )
        ev_seq = ev.event_seq

    await _publish_kot_event(
        restaurant_id=staff.restaurant_id,
        event_type="KOT_UPDATED",
        kot_payload=kot_payload,
        guest_kot_payload=guest_kot_payload,
        session_id_str=session_id_str,
        table_id_str=table_id_str,
        event_seq=ev_seq,
    )
    return kot_payload
