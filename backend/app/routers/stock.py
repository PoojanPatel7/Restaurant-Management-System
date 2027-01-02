from __future__ import annotations

import uuid
from datetime import UTC, datetime
from decimal import Decimal
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import AliasChoices, BaseModel, ConfigDict, Field
from sqlalchemy import select

from app.core.audit_chain import append_audit_log
from app.core.deps import (
    StaffPrincipal,
    get_current_staff,
    get_session_maker,
    has_permission,
)
from app.core.sync_helper import (
    record_sync_event,
    serialize_stock_item,
    serialize_stock_movement,
)
from app.db.models import StockItem, StockMovement
from app.db.session import with_tenant
from app.ws.hub import ws_hub

router = APIRouter(prefix="/api/v1/stock", tags=["stock"])


class StockItemUpsertRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    id: uuid.UUID | None = None
    name: str = Field(min_length=1, max_length=160)
    sku: str = Field(default="", max_length=64)
    category: str = Field(default="General", max_length=80)
    unit: str = Field(default="kg", max_length=24)
    current_qty: float = Field(
        default=0,
        ge=0,
        validation_alias=AliasChoices("current_qty", "currentQty"),
    )
    min_threshold: float = Field(
        default=5,
        ge=0,
        validation_alias=AliasChoices("min_threshold", "minThreshold"),
    )
    par_level: float = Field(
        default=20,
        ge=0,
        validation_alias=AliasChoices("par_level", "parLevel"),
    )
    unit_cost: float = Field(
        default=0,
        ge=0,
        validation_alias=AliasChoices("unit_cost", "unitCost"),
    )
    supplier_name: str = Field(
        default="",
        max_length=160,
        validation_alias=AliasChoices("supplier_name", "supplierName"),
    )
    supplier_phone: str = Field(
        default="",
        max_length=40,
        validation_alias=AliasChoices("supplier_phone", "supplierPhone"),
    )
    storage_location: str = Field(
        default="Dry Store Rack",
        max_length=120,
        validation_alias=AliasChoices("storage_location", "storageLocation"),
    )
    linked_menu_item_ids: list[str] = Field(
        default_factory=list,
        validation_alias=AliasChoices("linked_menu_item_ids", "linkedMenuItemIds"),
    )
    notes: str = Field(default="", max_length=400)
    is_active: bool = Field(
        default=True,
        validation_alias=AliasChoices("is_active", "isActive"),
    )


class StockAdjustRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    idempotency_key: uuid.UUID | None = Field(
        default=None,
        validation_alias=AliasChoices("idempotency_key", "idempotencyKey"),
    )
    delta: float
    type: str = Field(default="stockIn", max_length=32)
    reason: str = Field(default="", max_length=240)
    reference_note: str = Field(
        default="",
        max_length=120,
        validation_alias=AliasChoices("reference_note", "referenceNote"),
    )
    unit_cost: float | None = Field(
        default=None,
        ge=0,
        validation_alias=AliasChoices("unit_cost", "unitCost"),
    )
    supplier_name: str | None = Field(
        default=None,
        max_length=160,
        validation_alias=AliasChoices("supplier_name", "supplierName"),
    )


def _require_stock_manager(staff: StaffPrincipal) -> None:
    if (
        staff.role not in {"admin", "manager", "kitchen"}
        and not has_permission(staff, "canEditMenu")
        and not has_permission(staff, "canAccessReports")
    ):
        raise HTTPException(status_code=403, detail="Stock management permission required.")


@router.get("")
async def get_stock(
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        items = (
            await db.execute(select(StockItem).order_by(StockItem.category.asc(), StockItem.name.asc()))
        ).scalars().all()
        movements = (
            await db.execute(
                select(StockMovement).order_by(StockMovement.created_at.desc()).limit(500)
            )
        ).scalars().all()
        return {
            "items": [serialize_stock_item(i) for i in items],
            "movements": [serialize_stock_movement(m) for m in movements],
        }


@router.post("/items", status_code=201)
async def create_stock_item(
    body: StockItemUpsertRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    _require_stock_manager(staff)
    return await _save_stock_item(body.id, body, request, staff)


@router.put("/items/{item_id}")
async def update_stock_item(
    item_id: uuid.UUID,
    body: StockItemUpsertRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    _require_stock_manager(staff)
    return await _save_stock_item(item_id, body, request, staff)


async def _save_stock_item(
    item_id: uuid.UUID | None,
    body: StockItemUpsertRequest,
    request: Request,
    staff: StaffPrincipal,
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    payload: dict[str, Any] = {}
    ev_seq: int | None = None

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        item: StockItem | None = None
        if item_id is not None:
            item = (
                await db.execute(select(StockItem).where(StockItem.id == item_id))
            ).scalar_one_or_none()
        now = datetime.now(UTC)
        if item is None:
            item = StockItem(
                id=item_id or uuid.uuid4(),
                restaurant_id=staff.restaurant_id,
                name=body.name.strip(),
                sku=body.sku.strip(),
                category=body.category.strip() or "General",
                unit=body.unit.strip() or "kg",
                current_qty=Decimal(str(body.current_qty)),
                min_threshold=Decimal(str(body.min_threshold)),
                par_level=Decimal(str(body.par_level)),
                unit_cost=Decimal(str(body.unit_cost)),
                supplier_name=body.supplier_name.strip(),
                supplier_phone=body.supplier_phone.strip(),
                storage_location=body.storage_location.strip() or "Dry Store Rack",
                linked_menu_item_ids=body.linked_menu_item_ids,
                notes=body.notes.strip(),
                is_active=body.is_active,
                last_restocked_at=now if body.current_qty > 0 else None,
            )
            db.add(item)
            action = "STOCK_ITEM_CREATED"
        else:
            item.name = body.name.strip()
            item.sku = body.sku.strip()
            item.category = body.category.strip() or "General"
            item.unit = body.unit.strip() or "kg"
            item.current_qty = Decimal(str(body.current_qty))
            item.min_threshold = Decimal(str(body.min_threshold))
            item.par_level = Decimal(str(body.par_level))
            item.unit_cost = Decimal(str(body.unit_cost))
            item.supplier_name = body.supplier_name.strip()
            item.supplier_phone = body.supplier_phone.strip()
            item.storage_location = body.storage_location.strip() or "Dry Store Rack"
            item.linked_menu_item_ids = body.linked_menu_item_ids
            item.notes = body.notes.strip()
            item.is_active = body.is_active
            action = "STOCK_ITEM_UPDATED"

        await db.flush()
        payload = serialize_stock_item(item)
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="stock",
            action=action,
            message=f'Saved stock item "{item.name}" ({float(item.current_qty)} {item.unit}).',
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"stockItemId": str(item.id), "sku": item.sku},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="STOCK_UPDATED",
            audience="all_tenant",
            payload={"item": payload},
        )
        ev_seq = ev.event_seq

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="STOCK_UPDATED",
        payload={"item": payload},
        audience="all_tenant",
        event_seq=ev_seq,
    )
    return payload


@router.post("/items/{item_id}/adjust")
async def adjust_stock_item(
    item_id: uuid.UUID,
    body: StockAdjustRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    _require_stock_manager(staff)
    if abs(body.delta) < 0.0005:
        raise HTTPException(status_code=400, detail="Adjustment delta must be non-zero.")

    session_maker = get_session_maker(request)
    item_payload: dict[str, Any] = {}
    mov_payload: dict[str, Any] = {}
    ev_seq: int | None = None

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        item = (
            await db.execute(
                select(StockItem).where(StockItem.id == item_id).with_for_update()
            )
        ).scalar_one_or_none()
        if item is None:
            raise HTTPException(status_code=404, detail="Stock item not found.")

        before = Decimal(str(item.current_qty))
        delta = Decimal(str(round(body.delta, 3)))
        after = before + delta
        if after < Decimal("-0.0005"):
            raise HTTPException(
                status_code=409,
                detail=f"Insufficient stock: only {float(before)} {item.unit} available.",
            )
        if after < Decimal("0"):
            after = Decimal("0")

        now = datetime.now(UTC)
        item.current_qty = after
        if body.unit_cost is not None:
            item.unit_cost = Decimal(str(body.unit_cost))
        if body.supplier_name is not None and body.supplier_name.strip():
            item.supplier_name = body.supplier_name.strip()
        if delta > 0:
            item.last_restocked_at = now

        total_cost = abs(delta) * Decimal(str(item.unit_cost))
        mov = StockMovement(
            id=uuid.uuid4(),
            restaurant_id=staff.restaurant_id,
            stock_item_id=item.id,
            stock_item_name=item.name,
            unit=item.unit,
            movement_type=body.type.strip() or ("stockIn" if delta > 0 else "stockOut"),
            quantity_delta=delta,
            quantity_before=before,
            quantity_after=after,
            unit_cost=item.unit_cost,
            total_cost=total_cost.quantize(Decimal("0.01")),
            reason=body.reason.strip(),
            reference_note=body.reference_note.strip(),
            supplier_name=item.supplier_name,
            performed_by_user_id=str(staff.user_id),
            performed_by_name=staff.display_name,
            idempotency_key=body.idempotency_key,
            created_at=now,
        )
        db.add(mov)
        await db.flush()

        item_payload = serialize_stock_item(item)
        mov_payload = serialize_stock_movement(mov)
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="stock",
            severity="warning" if (body.type == "waste" or after == 0) else "info",
            action="STOCK_IN" if delta > 0 else "STOCK_OUT",
            message=f"{item.name}: {'+' if delta > 0 else ''}{float(delta)} {item.unit} ({float(before)} -> {float(after)}).",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={
                "stockItemId": str(item.id),
                "delta": float(delta),
                "after": float(after),
                "type": mov.movement_type,
            },
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="STOCK_UPDATED",
            audience="all_tenant",
            payload={"item": item_payload, "movement": mov_payload},
        )
        ev_seq = ev.event_seq

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="STOCK_UPDATED",
        payload={"item": item_payload, "movement": mov_payload},
        audience="all_tenant",
        event_seq=ev_seq,
    )
    return {"item": item_payload, "movement": mov_payload}


@router.delete("/items/{item_id}")
async def delete_stock_item(
    item_id: uuid.UUID,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    _require_stock_manager(staff)
    session_maker = get_session_maker(request)
    ev_seq: int | None = None
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        item = (
            await db.execute(select(StockItem).where(StockItem.id == item_id))
        ).scalar_one_or_none()
        if item is None:
            raise HTTPException(status_code=404, detail="Stock item not found.")
        name = item.name
        await db.delete(item)
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="stock",
            severity="warning",
            action="STOCK_ITEM_DELETED",
            message=f'Deleted stock item "{name}".',
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"stockItemId": str(item_id)},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="STOCK_UPDATED",
            audience="all_tenant",
            payload={"deleted_item_id": str(item_id)},
        )
        ev_seq = ev.event_seq

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="STOCK_UPDATED",
        payload={"deleted_item_id": str(item_id)},
        audience="all_tenant",
        event_seq=ev_seq,
    )
    return {"deleted_id": str(item_id)}
