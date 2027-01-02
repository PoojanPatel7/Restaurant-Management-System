from __future__ import annotations

import uuid
from datetime import UTC, datetime
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Request
from sqlalchemy import func, select

from app.config import Settings, get_settings
from app.core.audit_chain import append_audit_log
from app.core.deps import (
    StaffPrincipal,
    get_current_staff,
    get_session_maker,
    get_staff_with_db,
    has_permission,
)
from app.core.kot_engine import KotWorkflowError
from app.core.security import encrypt_table_pin, generate_table_pin
from app.core.sync_helper import (
    record_sync_event,
    serialize_kot,
    serialize_kot_for_guest,
    serialize_pending_qr_order,
    serialize_session_for_staff,
    serialize_table,
    serialize_table_fields,
)
from app.db.models import (
    KotOrder,
    PendingQrOrder,
    Restaurant,
    RestaurantCounter,
    RestaurantTable,
    TableSession,
)
from app.db.session import with_tenant
from app.schemas.catalog import TableUpsertRequest
from app.schemas.orders import (
    CloseSessionRequest,
    OpenTableRequest,
    PreBookTableRequest,
    RotatePinRequest,
    TransferTableRequest,
)
from app.ws.hub import ws_hub

router = APIRouter(prefix="/api/v1", tags=["tables"])


def _require_non_kitchen(staff: StaffPrincipal) -> None:
    if staff.role == "kitchen":
        raise HTTPException(status_code=403, detail="Kitchen role cannot manage dining tables.")


@router.get("/tables")
async def list_tables(
    auth: tuple[StaffPrincipal, Any] = Depends(get_staff_with_db),
    settings: Settings = Depends(get_settings),
) -> list[dict[str, Any]]:
    staff, db = auth
    rows = (
        await db.execute(
            select(
                Restaurant.slug,
                Restaurant.qr_key_version,
                Restaurant.qr_signing_secret,
                Restaurant.custom_menu_url,
                Restaurant.menu_url_mode,
                RestaurantTable,
            )
            .outerjoin(RestaurantTable, RestaurantTable.restaurant_id == Restaurant.id)
            .where(Restaurant.id == staff.restaurant_id)
            .order_by(RestaurantTable.code.asc())
        )
    ).all()
    return [
        serialize_table_fields(
            tbl,
            slug=slug,
            qr_key_version=qr_ver,
            qr_signing_secret=qr_secret,
            settings=settings,
            custom_menu_url=custom_url,
            menu_url_mode=menu_mode,
        )
        for slug, qr_ver, qr_secret, custom_url, menu_mode, tbl in rows
        if tbl is not None
    ]


@router.post("/tables")
async def upsert_table(
    body: TableUpsertRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    if staff.role != "admin" and not has_permission(staff, "canManageTables"):
        raise HTTPException(status_code=403, detail="Table management permission required.")
    return await _save_table(body.id, body, request, staff, settings)


@router.put("/tables/{table_id}")
async def update_table(
    table_id: uuid.UUID,
    body: TableUpsertRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    if staff.role != "admin" and not has_permission(staff, "canManageTables"):
        raise HTTPException(status_code=403, detail="Table management permission required.")
    return await _save_table(table_id, body, request, staff, settings)


async def _save_table(
    table_id: uuid.UUID | None,
    body: TableUpsertRequest,
    request: Request,
    staff: StaffPrincipal,
    settings: Settings,
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    target_id = table_id or uuid.uuid4()
    payload: dict[str, Any] = {}
    event_seq: int | None = None
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        rest_res = await db.execute(select(Restaurant).where(Restaurant.id == staff.restaurant_id))
        rest = rest_res.scalar_one()
        dup_res = await db.execute(
            select(RestaurantTable).where(
                func.upper(RestaurantTable.code) == body.code.strip().upper(),
                RestaurantTable.id != target_id,
            )
        )
        if dup_res.scalar_one_or_none() is not None:
            raise HTTPException(status_code=409, detail=f'Table code "{body.code}" already exists.')

        existing: RestaurantTable | None = None
        if table_id is not None:
            res = await db.execute(select(RestaurantTable).where(RestaurantTable.id == table_id))
            existing = res.scalar_one_or_none()

        if existing is None:
            tbl = RestaurantTable(
                id=target_id,
                restaurant_id=staff.restaurant_id,
                code=body.code.strip().upper(),
                name=body.name.strip(),
                zone=body.zone.strip(),
                capacity=body.capacity,
                shape=body.shape,
                layout_x=body.layout_x,
                layout_y=body.layout_y,
                layout_rotation_deg=body.layout_rotation_deg,
                qr_headline=body.qr_headline.strip(),
                qr_accent_color_hex=body.qr_accent_color_hex.strip(),
            )
            db.add(tbl)
            action = "TABLE_CREATED"
        else:
            existing.code = body.code.strip().upper()
            existing.name = body.name.strip()
            existing.zone = body.zone.strip()
            existing.capacity = body.capacity
            existing.shape = body.shape
            existing.layout_x = body.layout_x
            existing.layout_y = body.layout_y
            existing.layout_rotation_deg = body.layout_rotation_deg
            existing.qr_headline = body.qr_headline.strip()
            existing.qr_accent_color_hex = body.qr_accent_color_hex.strip()
            tbl = existing
            action = "TABLE_UPDATED"

        await db.flush()
        payload = serialize_table(tbl, rest, settings)
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="tables",
            action=action,
            message=f"Saved table {tbl.code}.",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"tableId": str(tbl.id), "code": tbl.code},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="TABLE_UPDATED",
            audience="all_tenant",
            payload=payload,
        )
        event_seq = ev.event_seq

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="TABLE_UPDATED",
        payload=payload,
        audience="all_tenant",
        event_seq=event_seq,
    )
    return payload


@router.delete("/tables/{table_id}")
async def delete_table(
    table_id: uuid.UUID,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    if staff.role != "admin" and not has_permission(staff, "canManageTables"):
        raise HTTPException(status_code=403, detail="Table management permission required.")
    session_maker = get_session_maker(request)
    event_seq: int | None = None
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        res = await db.execute(select(RestaurantTable).where(RestaurantTable.id == table_id))
        tbl = res.scalar_one_or_none()
        if tbl is None:
            raise HTTPException(status_code=404, detail="Table not found.")
        sess_res = await db.execute(
            select(TableSession.session_id).where(TableSession.table_id == table_id).limit(1)
        )
        if sess_res.scalar_one_or_none() is not None:
            raise HTTPException(
                status_code=409,
                detail="Cannot delete table with historical or active sessions.",
            )
        await db.delete(tbl)
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="tables",
            action="TABLE_DELETED",
            message=f"Deleted table {tbl.code}.",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"tableId": str(table_id)},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="TABLE_UPDATED",
            audience="all_tenant",
            payload={"deleted_id": str(table_id)},
        )
        event_seq = ev.event_seq

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="TABLE_UPDATED",
        payload={"deleted_id": str(table_id)},
        audience="all_tenant",
        event_seq=event_seq,
    )
    return {"deleted_id": str(table_id)}


@router.get("/sessions")
async def list_sessions(
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
    settings: Settings = Depends(get_settings),
) -> list[dict[str, Any]]:
    include_pin = staff.role != "kitchen"
    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        res = await db.execute(select(TableSession).order_by(TableSession.created_at.desc()))
        return [
            serialize_session_for_staff(s, settings, include_pin=include_pin)
            for s in res.scalars().all()
        ]


@router.get("/sessions/{session_id}")
async def get_session(
    session_id: uuid.UUID,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    include_pin = staff.role != "kitchen"
    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        res = await db.execute(
            select(TableSession).where(TableSession.session_id == session_id)
        )
        sess = res.scalar_one_or_none()
        if sess is None:
            raise HTTPException(status_code=404, detail="Session not found.")
        return serialize_session_for_staff(sess, settings, include_pin=include_pin)


@router.post("/tables/{table_id}/open")
async def open_table_session(
    table_id: uuid.UUID,
    body: OpenTableRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    _require_non_kitchen(staff)
    session_maker = get_session_maker(request)
    sess_payload: dict[str, Any] = {}
    table_payload: dict[str, Any] = {}
    ev_sess_seq: int | None = None
    ev_tbl_seq: int | None = None

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        rest_res = await db.execute(select(Restaurant).where(Restaurant.id == staff.restaurant_id))
        rest = rest_res.scalar_one()

        tbl_res = await db.execute(
            select(RestaurantTable).where(RestaurantTable.id == table_id).with_for_update()
        )
        table = tbl_res.scalar_one_or_none()
        if table is None:
            raise HTTPException(status_code=404, detail="Table not found.")

        open_res = await db.execute(
            select(TableSession).where(
                TableSession.table_id == table.id,
                TableSession.status != "closed",
            )
        )
        if open_res.scalar_one_or_none() is not None:
            raise HTTPException(
                status_code=409,
                detail=f"Table {table.code} already has an open dining session.",
            )

        session_id = uuid.uuid4()
        forbidden_tbl = {table.last_pin_hmac} if table.last_pin_hmac else set()
        pin, ses_hmac, tbl_hmac = generate_table_pin(
            pepper=settings.table_pin_pepper,
            restaurant_id=staff.restaurant_id,
            table_id=table.id,
            session_id=session_id,
            forbidden_table_hmacs=forbidden_tbl,
        )
        cipher = encrypt_table_pin(pin, staff.restaurant_id, session_id, settings)
        now = datetime.now(UTC)

        sess = TableSession(
            session_id=session_id,
            restaurant_id=staff.restaurant_id,
            table_id=table.id,
            table_code=table.code,
            status="open",
            guest_count=body.guest_count,
            customer_note=body.customer_note.strip(),
            table_pin_hmac=ses_hmac,
            table_pin_cipher=cipher,
            last_pin_hmac=tbl_hmac,
            pin_version=1,
            pin_failed_attempts=0,
            pin_rotated_at=now,
            token_version=1,
            kot_ids=[],
            opened_by_user_id=staff.user_id,
            opened_by_name=staff.display_name,
            created_at=now,
        )
        db.add(sess)

        table.status = "activeSession"
        table.current_session_id = session_id
        table.last_pin_hmac = tbl_hmac
        table.pre_booked_guest_name = ""
        table.pre_booked_time = ""
        table.pre_booked_note = ""
        table.pre_booked_by = ""
        table.pre_booked_at = None
        await db.flush()

        sess_payload = serialize_session_for_staff(sess, settings, include_pin=True)
        table_payload = serialize_table(table, rest, settings)

        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="sessions",
            action="SESSION_OPENED",
            message=f"{staff.display_name} opened table {table.code} ({body.guest_count} guests).",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            device_id=staff.device_id or "cloud",
            metadata={"sessionId": str(session_id), "tableId": str(table.id)},
        )
        ev1 = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="SESSION_OPENED",
            audience="staff",
            payload=sess_payload,
        )
        ev2 = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="TABLE_UPDATED",
            audience="all_tenant",
            payload=table_payload,
        )
        ev_sess_seq = ev1.event_seq
        ev_tbl_seq = ev2.event_seq

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="SESSION_OPENED",
        payload=sess_payload,
        audience="staff",
        event_seq=ev_sess_seq,
    )
    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="TABLE_UPDATED",
        payload=table_payload,
        audience="all_tenant",
        event_seq=ev_tbl_seq,
        guest_payload={"table_id": str(table_id), "table_state": "open"},
        guest_table_id=str(table_id),
    )
    return {"session": sess_payload, "table": table_payload}


@router.post("/tables/{table_id}/rotate-pin")
async def rotate_table_pin(
    table_id: uuid.UUID,
    body: RotatePinRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    _require_non_kitchen(staff)
    session_maker = get_session_maker(request)
    sess_payload: dict[str, Any] = {}
    target_session_id: uuid.UUID | None = None
    event_seq: int | None = None

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        tbl_res = await db.execute(
            select(RestaurantTable).where(RestaurantTable.id == table_id).with_for_update()
        )
        table = tbl_res.scalar_one_or_none()
        if table is None:
            raise HTTPException(status_code=404, detail="Table not found.")

        sess_res = await db.execute(
            select(TableSession)
            .where(TableSession.table_id == table.id, TableSession.status != "closed")
            .with_for_update()
        )
        sess = sess_res.scalar_one_or_none()
        if sess is None:
            raise HTTPException(status_code=409, detail="Table has no active session.")

        target_session_id = sess.session_id
        forbidden_tbl = {h for h in (table.last_pin_hmac, sess.last_pin_hmac) if h}
        forbidden_ses = {sess.table_pin_hmac} if sess.table_pin_hmac else set()
        new_pin, ses_hmac, tbl_hmac = generate_table_pin(
            pepper=settings.table_pin_pepper,
            restaurant_id=staff.restaurant_id,
            table_id=table.id,
            session_id=sess.session_id,
            forbidden_table_hmacs=forbidden_tbl,
            forbidden_session_hmacs=forbidden_ses,
        )
        now = datetime.now(UTC)
        sess.last_pin_hmac = tbl_hmac
        sess.table_pin_hmac = ses_hmac
        sess.table_pin_cipher = encrypt_table_pin(
            new_pin, staff.restaurant_id, sess.session_id, settings
        )
        sess.pin_version += 1
        sess.pin_failed_attempts = 0
        sess.pin_rotated_at = now
        if body.disconnect_existing_guests:
            sess.token_version += 1
        table.last_pin_hmac = tbl_hmac
        await db.flush()

        sess_payload = serialize_session_for_staff(sess, settings, include_pin=True)
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="sessions",
            action="TABLE_PIN_ROTATED",
            message=(
                f"{staff.display_name} rotated PIN for table {table.code} "
                f"(v{sess.pin_version})."
            ),
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={
                "sessionId": str(sess.session_id),
                "tableId": str(table.id),
                "pinVersion": sess.pin_version,
                "disconnectedGuests": body.disconnect_existing_guests,
            },
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="PIN_ROTATED",
            audience="staff",
            payload=sess_payload,
        )
        event_seq = ev.event_seq

    if body.disconnect_existing_guests and target_session_id is not None:
        await ws_hub.disconnect_guests_for_session(
            staff.restaurant_id,
            target_session_id,
            code=4003,
            reason="Table PIN rotated by staff",
        )
    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="PIN_ROTATED",
        payload=sess_payload,
        audience="staff",
        event_seq=event_seq,
    )
    return sess_payload


@router.post("/tables/{table_id}/mark-bill-printed")
async def mark_table_bill_printed(
    table_id: uuid.UUID,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    _require_non_kitchen(staff)
    session_maker = get_session_maker(request)
    table_payload: dict[str, Any] = {}
    sess_payload: dict[str, Any] = {}
    ev_tbl_seq: int | None = None
    ev_sess_seq: int | None = None

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        rest = (
            await db.execute(select(Restaurant).where(Restaurant.id == staff.restaurant_id))
        ).scalar_one()
        table = (
            await db.execute(
                select(RestaurantTable).where(RestaurantTable.id == table_id).with_for_update()
            )
        ).scalar_one_or_none()
        if table is None:
            raise HTTPException(status_code=404, detail="Table not found.")

        sess = (
            await db.execute(
                select(TableSession)
                .where(
                    TableSession.table_id == table.id,
                    TableSession.status != "closed",
                )
                .with_for_update()
            )
        ).scalar_one_or_none()
        if sess is None:
            raise HTTPException(
                status_code=409,
                detail=f"Table {table.code} has no open dining session.",
            )

        table.status = "billPrinted"
        table.current_session_id = sess.session_id
        sess.status = "billing"
        await db.flush()

        table_payload = serialize_table(table, rest, settings)
        sess_payload = serialize_session_for_staff(sess, settings, include_pin=True)

        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="billing",
            action="TABLE_BILL_PRINTED",
            message=f"{staff.display_name} printed interim bill for table {table.code}.",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            device_id=staff.device_id or "cloud",
            metadata={
                "tableId": str(table.id),
                "code": table.code,
                "sessionId": str(sess.session_id),
            },
        )
        ev_tbl = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="TABLE_UPDATED",
            audience="all_tenant",
            payload=table_payload,
        )
        ev_sess = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="SESSION_UPDATED",
            audience="staff",
            payload=sess_payload,
        )
        ev_tbl_seq = ev_tbl.event_seq
        ev_sess_seq = ev_sess.event_seq

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="TABLE_UPDATED",
        payload=table_payload,
        audience="all_tenant",
        event_seq=ev_tbl_seq,
        guest_payload={"table_id": str(table_id), "table_state": "billing"},
        guest_table_id=str(table_id),
    )
    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="SESSION_UPDATED",
        payload=sess_payload,
        audience="staff",
        event_seq=ev_sess_seq,
    )
    return {"table": table_payload, "session": sess_payload}


@router.post("/tables/{table_id}/transfer")
async def transfer_table_session(
    table_id: uuid.UUID,
    body: TransferTableRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    _require_non_kitchen(staff)
    if table_id == body.target_table_id:
        raise HTTPException(status_code=400, detail="Source and target tables must differ.")

    session_maker = get_session_maker(request)
    sess_payload: dict[str, Any] = {}
    src_payload: dict[str, Any] = {}
    dst_payload: dict[str, Any] = {}
    ev_seq: int | None = None

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        rest_res = await db.execute(select(Restaurant).where(Restaurant.id == staff.restaurant_id))
        rest = rest_res.scalar_one()

        ordered_ids = sorted([table_id, body.target_table_id])
        tbls_res = await db.execute(
            select(RestaurantTable)
            .where(RestaurantTable.id.in_(ordered_ids))
            .order_by(RestaurantTable.id.asc())
            .with_for_update()
        )
        tbl_map = {t.id: t for t in tbls_res.scalars().all()}
        src_table = tbl_map.get(table_id)
        dst_table = tbl_map.get(body.target_table_id)
        if src_table is None or dst_table is None:
            raise HTTPException(status_code=404, detail="Source or target table not found.")

        src_sess_res = await db.execute(
            select(TableSession)
            .where(TableSession.table_id == src_table.id, TableSession.status != "closed")
            .with_for_update()
        )
        src_sess = src_sess_res.scalar_one_or_none()
        if src_sess is None:
            raise HTTPException(status_code=409, detail="Source table has no open session.")

        dst_open_res = await db.execute(
            select(TableSession).where(
                TableSession.table_id == dst_table.id, TableSession.status != "closed"
            )
        )
        if dst_open_res.scalar_one_or_none() is not None or dst_table.status != "free":
            raise HTTPException(
                status_code=409, detail=f"Target table {dst_table.code} is not free."
            )

        src_sess.table_id = dst_table.id
        src_sess.table_code = dst_table.code
        src_table.status = "free"
        src_table.current_session_id = None
        dst_table.status = "activeSession"
        dst_table.current_session_id = src_sess.session_id

        kots_res = await db.execute(
            select(KotOrder).where(KotOrder.session_id == src_sess.session_id).with_for_update()
        )
        for kot in kots_res.scalars().all():
            kot.table_id = dst_table.id
            kot.table_code = dst_table.code

        await db.flush()
        sess_payload = serialize_session_for_staff(src_sess, settings, include_pin=True)
        src_payload = serialize_table(src_table, rest, settings)
        dst_payload = serialize_table(dst_table, rest, settings)

        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="tables",
            action="TABLE_TRANSFERRED",
            message=f"{staff.display_name} transferred {src_table.code} -> {dst_table.code}.",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={
                "sessionId": str(src_sess.session_id),
                "fromTableId": str(src_table.id),
                "toTableId": str(dst_table.id),
            },
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="FULL_RELOAD",
            audience="all_tenant",
            payload={},
        )
        ev_seq = ev.event_seq
        ev_src = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="TABLE_UPDATED",
            audience="all_tenant",
            payload=src_payload,
        )
        ev_src_seq = ev_src.event_seq
        src_session_id = src_sess.session_id
        src_table_id_str = str(src_table.id)
        src_guest_payload = {
            "id": src_payload["id"],
            "code": src_payload["code"],
            "name": src_payload["name"],
            "zone": src_payload["zone"],
            "table_state": "free",
        }

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="FULL_RELOAD",
        payload={},
        audience="all_tenant",
        event_seq=ev_seq,
    )
    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="TABLE_UPDATED",
        payload=src_payload,
        audience="all_tenant",
        event_seq=ev_src_seq,
        guest_payload=src_guest_payload,
        guest_table_id=src_table_id_str,
    )
    await ws_hub.disconnect_guests_for_session(
        staff.restaurant_id,
        src_session_id,
        code=4003,
        reason="Table transferred — please scan the new table QR",
    )
    return {"session": sess_payload, "source_table": src_payload, "target_table": dst_payload}


@router.post("/sessions/{session_id}/close")
async def close_session(
    session_id: uuid.UUID,
    body: CloseSessionRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    if staff.role != "admin" and not has_permission(staff, "canCloseSession"):
        raise HTTPException(status_code=403, detail="Close session permission required.")

    session_maker = get_session_maker(request)
    sess_payload: dict[str, Any] = {}
    table_payload: dict[str, Any] | None = None
    ev_sess_seq: int | None = None
    ev_tbl_seq: int | None = None
    table_id_str = ""

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        rest_res = await db.execute(select(Restaurant).where(Restaurant.id == staff.restaurant_id))
        rest = rest_res.scalar_one()
        res = await db.execute(
            select(TableSession).where(TableSession.session_id == session_id).with_for_update()
        )
        sess = res.scalar_one_or_none()
        if sess is None:
            raise HTTPException(status_code=404, detail="Session not found.")
        if sess.status == "closed":
            raise HTTPException(status_code=409, detail="Session is already closed.")

        now = datetime.now(UTC)
        sess.status = "closed"
        sess.closed_at = now
        sess.table_pin_hmac = None
        sess.table_pin_cipher = None
        sess.token_version += 1

        tbl_res = await db.execute(
            select(RestaurantTable).where(RestaurantTable.id == sess.table_id).with_for_update()
        )
        table = tbl_res.scalar_one_or_none()
        if table is not None:
            table_id_str = str(table.id)
            if table.current_session_id == sess.session_id:
                table.status = "free"
                table.current_session_id = None
            table_payload = serialize_table(table, rest, settings)

        await db.flush()
        sess_payload = serialize_session_for_staff(sess, settings, include_pin=False)

        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="sessions",
            action="SESSION_CLOSED",
            message=f"Closed session {sess.table_code}: {body.reason.strip()}",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"sessionId": str(session_id), "reason": body.reason.strip()},
        )
        ev1 = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="SESSION_CLOSED",
            audience="staff",
            payload=sess_payload,
        )
        ev_sess_seq = ev1.event_seq
        if table_payload is not None:
            ev2 = await record_sync_event(
                db,
                restaurant_id=staff.restaurant_id,
                event_type="TABLE_UPDATED",
                audience="all_tenant",
                payload=table_payload,
            )
            ev_tbl_seq = ev2.event_seq

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="SESSION_CLOSED",
        payload=sess_payload,
        audience="staff",
        event_seq=ev_sess_seq,
        guest_payload={"session_id": str(session_id), "status": "closed"},
        guest_session_id=str(session_id),
        close_guest_code=4003,
        close_guest_reason="Session closed",
    )
    await ws_hub.disconnect_guests_for_session(
        staff.restaurant_id, session_id, code=4003, reason="Session closed"
    )
    if table_payload is not None:
        await ws_hub.publish_tenant_event(
            restaurant_id=staff.restaurant_id,
            event_type="TABLE_UPDATED",
            payload=table_payload,
            audience="all_tenant",
            event_seq=ev_tbl_seq,
            guest_payload={"table_id": table_id_str, "table_state": "free"},
            guest_table_id=table_id_str,
        )
    return {"session": sess_payload, "table": table_payload}


@router.get("/pending-qr-orders")
async def list_pending_qr_orders(
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> list[dict[str, Any]]:
    _require_non_kitchen(staff)
    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        res = await db.execute(
            select(PendingQrOrder)
            .where(PendingQrOrder.status == "pending")
            .order_by(PendingQrOrder.created_at.asc())
        )
        return [serialize_pending_qr_order(o) for o in res.scalars().all()]


@router.post("/pending-qr-orders/{order_id}/approve")
async def approve_pending_qr_order(
    order_id: uuid.UUID,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    if staff.role != "admin" and not has_permission(staff, "canVerifyCustomerSession"):
        raise HTTPException(status_code=403, detail="QR order approval permission required.")

    session_maker = get_session_maker(request)
    kot_payload: dict[str, Any] = {}
    guest_kot_payload: dict[str, Any] = {}
    order_payload: dict[str, Any] = {}
    session_id_str = ""
    table_id_str: str | None = None
    ev_seq: int | None = None

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        ord_res = await db.execute(
            select(PendingQrOrder).where(PendingQrOrder.id == order_id).with_for_update()
        )
        pending = ord_res.scalar_one_or_none()
        if pending is None:
            raise HTTPException(status_code=404, detail="Pending QR order not found.")
        if pending.status != "pending":
            raise HTTPException(status_code=409, detail=f"Order is already {pending.status}.")

        sess_res = await db.execute(
            select(TableSession)
            .where(TableSession.session_id == pending.session_id)
            .with_for_update()
        )
        sess = sess_res.scalar_one_or_none()
        if sess is None or sess.status == "closed":
            raise HTTPException(status_code=409, detail="Table session is closed.")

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
            idempotency_key=pending.idempotency_key,
            kot_number=kot_number,
            session_id=sess.session_id,
            table_id=pending.table_id,
            table_code=pending.table_code,
            source="customerSelfOrder",
            status="newOrder",
            items=pending.items,
            notes=pending.customer_note,
            created_by_user_id=str(staff.user_id),
            created_by_name=f"{staff.display_name} (QR Verified)",
            created_at=now,
            updated_at=now,
        )
        db.add(kot)
        await db.flush()

        sess.kot_ids = [*list(sess.kot_ids or []), str(kot.id)]
        pending.status = "approved"
        pending.kot_id = kot.id
        pending.reviewed_by_user_id = staff.user_id
        pending.reviewed_at = now
        session_id_str = str(sess.session_id)
        table_id_str = str(kot.table_id) if kot.table_id else None

        kot_payload = serialize_kot(kot)
        guest_kot_payload = serialize_kot_for_guest(kot)
        order_payload = serialize_pending_qr_order(pending)

        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="ordersKot",
            action="PENDING_QR_ORDER_APPROVED",
            message=(
                f"{staff.display_name} approved guest QR order -> "
                f"{kot_number} ({pending.table_code})."
            ),
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"pendingOrderId": str(order_id), "kotId": str(kot.id)},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="KOT_CREATED",
            audience="kitchen",
            payload=kot_payload,
        )
        ev_seq = ev.event_seq
        ev_pending = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="PENDING_QR_ORDER_UPDATED",
            audience="staff",
            payload=order_payload,
        )
        ev_pending_seq = ev_pending.event_seq

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="KOT_CREATED",
        payload=kot_payload,
        audience="kitchen",
        event_seq=ev_seq,
        guest_payload=guest_kot_payload,
        guest_session_id=session_id_str,
        guest_table_id=table_id_str,
    )
    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="PENDING_QR_ORDER_UPDATED",
        payload=order_payload,
        audience="staff",
        event_seq=ev_pending_seq,
        guest_payload=order_payload,
        guest_session_id=session_id_str,
        guest_table_id=table_id_str,
    )
    return {"pending_order": order_payload, "kot": kot_payload}


@router.post("/pending-qr-orders/{order_id}/reject")
async def reject_pending_qr_order(
    order_id: uuid.UUID,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    if staff.role != "admin" and not has_permission(staff, "canVerifyCustomerSession"):
        raise HTTPException(status_code=403, detail="QR order review permission required.")

    session_maker = get_session_maker(request)
    order_payload: dict[str, Any] = {}
    session_id_str = ""
    ev_seq: int | None = None

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        ord_res = await db.execute(
            select(PendingQrOrder).where(PendingQrOrder.id == order_id).with_for_update()
        )
        pending = ord_res.scalar_one_or_none()
        if pending is None:
            raise HTTPException(status_code=404, detail="Pending QR order not found.")
        if pending.status != "pending":
            raise HTTPException(status_code=409, detail=f"Order is already {pending.status}.")
        pending.status = "rejected"
        pending.reviewed_by_user_id = staff.user_id
        pending.reviewed_at = datetime.now(UTC)
        session_id_str = str(pending.session_id)
        await db.flush()
        order_payload = serialize_pending_qr_order(pending)

        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="ordersKot",
            severity="warning",
            action="PENDING_QR_ORDER_REJECTED",
            message=(
                f"{staff.display_name} rejected pending guest QR order "
                f"for {pending.table_code}."
            ),
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"pendingOrderId": str(order_id)},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="PENDING_QR_ORDER_UPDATED",
            audience="staff",
            payload=order_payload,
        )
        ev_seq = ev.event_seq

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="PENDING_QR_ORDER_UPDATED",
        payload=order_payload,
        audience="staff",
        event_seq=ev_seq,
        guest_payload=order_payload,
        guest_session_id=session_id_str,
    )
    return order_payload


@router.post("/tables/{table_id}/prebook")
async def prebook_table(
    table_id: uuid.UUID,
    body: PreBookTableRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    _require_non_kitchen(staff)
    session_maker = get_session_maker(request)
    table_payload: dict[str, Any] = {}
    event_seq: int | None = None

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        rest = (
            await db.execute(select(Restaurant).where(Restaurant.id == staff.restaurant_id))
        ).scalar_one()
        table = (
            await db.execute(
                select(RestaurantTable).where(RestaurantTable.id == table_id).with_for_update()
            )
        ).scalar_one_or_none()
        if table is None:
            raise HTTPException(status_code=404, detail="Table not found.")

        open_sess = (
            await db.execute(
                select(TableSession).where(
                    TableSession.table_id == table.id,
                    TableSession.status != "closed",
                )
            )
        ).scalar_one_or_none()
        if open_sess is not None or table.status in {"activeSession", "billPrinted"}:
            raise HTTPException(
                status_code=409,
                detail=f"Table {table.code} has an active open session and cannot be pre-booked.",
            )

        now = datetime.now(UTC)
        table.status = "preBooked"
        table.pre_booked_guest_name = body.guest_name.strip()
        table.pre_booked_time = body.booking_time.strip()
        table.pre_booked_note = body.note.strip()
        table.pre_booked_by = staff.display_name
        table.pre_booked_at = now
        await db.flush()

        table_payload = serialize_table(table, rest, settings)
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="tables",
            action="TABLE_PREBOOKED",
            message=f"{staff.display_name} pre-booked table {table.code}.",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            device_id=staff.device_id or "cloud",
            metadata={
                "tableId": str(table.id),
                "code": table.code,
                "bookingTime": table.pre_booked_time,
            },
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="TABLE_UPDATED",
            audience="all_tenant",
            payload=table_payload,
        )
        event_seq = ev.event_seq

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="TABLE_UPDATED",
        payload=table_payload,
        audience="all_tenant",
        event_seq=event_seq,
        guest_payload={
            "table_id": str(table_id),
            "table_state": "preBooked",
            "pre_booked_time": table_payload.get("pre_booked_time", ""),
            "pre_booked_note": table_payload.get("pre_booked_note", ""),
        },
        guest_table_id=str(table_id),
    )
    return table_payload


@router.post("/tables/{table_id}/prebook/clear")
async def clear_prebook_table(
    table_id: uuid.UUID,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    _require_non_kitchen(staff)
    session_maker = get_session_maker(request)
    table_payload: dict[str, Any] = {}
    event_seq: int | None = None

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        rest = (
            await db.execute(select(Restaurant).where(Restaurant.id == staff.restaurant_id))
        ).scalar_one()
        table = (
            await db.execute(
                select(RestaurantTable).where(RestaurantTable.id == table_id).with_for_update()
            )
        ).scalar_one_or_none()
        if table is None:
            raise HTTPException(status_code=404, detail="Table not found.")

        open_sess = (
            await db.execute(
                select(TableSession).where(
                    TableSession.table_id == table.id,
                    TableSession.status != "closed",
                )
            )
        ).scalar_one_or_none()
        if open_sess is not None or table.status in {"activeSession", "billPrinted"}:
            raise HTTPException(
                status_code=409,
                detail=f"Table {table.code} has an active open session.",
            )

        if table.status == "preBooked":
            table.status = "free"
        table.pre_booked_guest_name = ""
        table.pre_booked_time = ""
        table.pre_booked_note = ""
        table.pre_booked_by = ""
        table.pre_booked_at = None
        await db.flush()

        table_payload = serialize_table(table, rest, settings)
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="tables",
            action="TABLE_PREBOOK_CLEARED",
            message=f"{staff.display_name} cleared pre-booking on table {table.code}.",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            device_id=staff.device_id or "cloud",
            metadata={"tableId": str(table.id), "code": table.code},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="TABLE_UPDATED",
            audience="all_tenant",
            payload=table_payload,
        )
        event_seq = ev.event_seq

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="TABLE_UPDATED",
        payload=table_payload,
        audience="all_tenant",
        event_seq=event_seq,
        guest_payload={"table_id": str(table_id), "table_state": "free"},
        guest_table_id=str(table_id),
    )
    return table_payload


# Guard unused KotWorkflowError import lint
_ = KotWorkflowError
