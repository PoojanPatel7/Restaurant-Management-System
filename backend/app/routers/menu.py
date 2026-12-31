from __future__ import annotations

import uuid
from decimal import Decimal
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Request
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.audit_chain import append_audit_log
from app.core.deps import (
    StaffPrincipal,
    get_current_staff,
    get_session_maker,
    get_staff_with_db,
    has_permission,
)
from app.core.sync_helper import record_sync_event, serialize_category, serialize_menu_item
from app.db.models import MenuCategory, MenuItem
from app.db.session import with_tenant
from app.schemas.catalog import CategoryUpsertRequest, MenuItemUpsertRequest
from app.ws.hub import ws_hub

router = APIRouter(prefix="/api/v1/menu", tags=["menu"])


def _require_menu_editor(staff: StaffPrincipal) -> None:
    if staff.role != "admin" and not has_permission(staff, "canEditMenu"):
        raise HTTPException(status_code=403, detail="Menu editing permission required.")


@router.get("/categories")
async def list_categories(
    auth: tuple[StaffPrincipal, AsyncSession] = Depends(get_staff_with_db),
) -> list[dict[str, Any]]:
    _, db = auth
    res = await db.execute(select(MenuCategory).order_by(MenuCategory.sort_order.asc()))
    return [serialize_category(c) for c in res.scalars().all()]


@router.post("/categories")
async def upsert_category(
    body: CategoryUpsertRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    _require_menu_editor(staff)
    return await _save_category(body.id, body, request, staff)


@router.put("/categories/{category_id}")
async def update_category(
    category_id: uuid.UUID,
    body: CategoryUpsertRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    _require_menu_editor(staff)
    return await _save_category(category_id, body, request, staff)


async def _save_category(
    cat_id: uuid.UUID | None,
    body: CategoryUpsertRequest,
    request: Request,
    staff: StaffPrincipal,
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    event_seq: int | None = None
    payload: dict[str, Any] = {}
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        cat: MenuCategory | None = None
        if cat_id is not None:
            res = await db.execute(select(MenuCategory).where(MenuCategory.id == cat_id))
            cat = res.scalar_one_or_none()
        if cat is None:
            cat = MenuCategory(
                id=cat_id or uuid.uuid4(),
                restaurant_id=staff.restaurant_id,
                name=body.name.strip(),
                sort_order=body.sort_order,
                is_active=body.is_active,
            )
            db.add(cat)
        else:
            cat.name = body.name.strip()
            cat.sort_order = body.sort_order
            cat.is_active = body.is_active
        await db.flush()
        payload = serialize_category(cat)
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="menu",
            action="MENU_CATEGORY_SAVED",
            message=f'Saved menu category "{cat.name}".',
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"categoryId": str(cat.id)},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="MENU_UPDATED",
            audience="all_tenant",
            payload={"category": payload},
        )
        event_seq = ev.event_seq

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="MENU_UPDATED",
        payload={"category": payload},
        audience="all_tenant",
        event_seq=event_seq,
        guest_payload={"refreshed": True},
        guest_broadcast=True,
    )
    return payload


@router.delete("/categories/{category_id}")
async def delete_category(
    category_id: uuid.UUID,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    _require_menu_editor(staff)
    session_maker = get_session_maker(request)
    event_seq: int | None = None
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        res = await db.execute(select(MenuCategory).where(MenuCategory.id == category_id))
        cat = res.scalar_one_or_none()
        if cat is None:
            raise HTTPException(status_code=404, detail="Category not found.")
        items_res = await db.execute(
            select(MenuItem.id).where(MenuItem.category_id == category_id).limit(1)
        )
        if items_res.scalar_one_or_none() is not None:
            raise HTTPException(
                status_code=409,
                detail="Cannot delete category that still contains menu items.",
            )
        await db.delete(cat)
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="menu",
            action="MENU_CATEGORY_DELETED",
            message=f'Deleted menu category "{cat.name}".',
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"categoryId": str(category_id)},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="MENU_UPDATED",
            audience="all_tenant",
            payload={"deleted_category_id": str(category_id)},
        )
        event_seq = ev.event_seq

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="MENU_UPDATED",
        payload={"deleted_category_id": str(category_id)},
        audience="all_tenant",
        event_seq=event_seq,
        guest_payload={"refreshed": True},
        guest_broadcast=True,
    )
    return {"deleted_id": str(category_id)}


@router.get("")
async def get_menu(
    auth: tuple[StaffPrincipal, AsyncSession] = Depends(get_staff_with_db),
) -> dict[str, Any]:
    _, db = auth
    cats_res = await db.execute(
        select(MenuCategory).order_by(MenuCategory.sort_order.asc())
    )
    items_res = await db.execute(select(MenuItem).order_by(MenuItem.sort_order.asc()))
    return {
        "categories": [serialize_category(c) for c in cats_res.scalars().all()],
        "items": [serialize_menu_item(i) for i in items_res.scalars().all()],
    }


@router.post("")
@router.post("/items")
async def upsert_menu_item(
    body: MenuItemUpsertRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    _require_menu_editor(staff)
    return await _save_menu_item(body.id, body, request, staff)


@router.put("/items/{item_id}")
@router.put("/{item_id}")
async def update_menu_item(
    item_id: uuid.UUID,
    body: MenuItemUpsertRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    _require_menu_editor(staff)
    return await _save_menu_item(item_id, body, request, staff)


async def _save_menu_item(
    item_id: uuid.UUID | None,
    body: MenuItemUpsertRequest,
    request: Request,
    staff: StaffPrincipal,
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    event_seq: int | None = None
    payload: dict[str, Any] = {}

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        cat_res = await db.execute(
            select(MenuCategory).where(MenuCategory.id == body.category_id)
        )
        if cat_res.scalar_one_or_none() is None:
            raise HTTPException(status_code=400, detail="Referenced menu category does not exist.")

        item: MenuItem | None = None
        if item_id is not None:
            res = await db.execute(select(MenuItem).where(MenuItem.id == item_id))
            item = res.scalar_one_or_none()

        if item is None:
            item = MenuItem(
                id=item_id or uuid.uuid4(),
                restaurant_id=staff.restaurant_id,
                category_id=body.category_id,
                name=body.name.strip(),
                description=body.description.strip(),
                price=Decimal(str(body.price)),
                gst_percent=Decimal(str(body.gst_percent)),
                dietary_type=body.dietary_type,
                variants=body.variants,
                add_ons=body.add_ons,
                is_available=body.is_available,
                sku=body.sku.strip(),
                prep_time_minutes=body.prep_time_minutes,
                sort_order=body.sort_order,
                is_best_seller=body.is_best_seller,
            )
            db.add(item)
            action = "MENU_ITEM_CREATED"
        else:
            item.category_id = body.category_id
            item.name = body.name.strip()
            item.description = body.description.strip()
            item.price = Decimal(str(body.price))
            item.gst_percent = Decimal(str(body.gst_percent))
            item.dietary_type = body.dietary_type
            item.variants = body.variants
            item.add_ons = body.add_ons
            item.is_available = body.is_available
            item.sku = body.sku.strip()
            item.prep_time_minutes = body.prep_time_minutes
            item.sort_order = body.sort_order
            item.is_best_seller = body.is_best_seller
            action = "MENU_ITEM_UPDATED"

        await db.flush()
        payload = serialize_menu_item(item)
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="menu",
            action=action,
            message=f'Saved menu item "{item.name}".',
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"itemId": str(item.id), "price": float(item.price)},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="MENU_UPDATED",
            audience="all_tenant",
            payload={"item": payload},
        )
        event_seq = ev.event_seq

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="MENU_UPDATED",
        payload={"item": payload},
        audience="all_tenant",
        event_seq=event_seq,
        guest_payload={"refreshed": True},
        guest_broadcast=True,
    )
    return payload


@router.delete("/items/{item_id}")
@router.delete("/{item_id}")
async def delete_menu_item(
    item_id: uuid.UUID,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    _require_menu_editor(staff)
    session_maker = get_session_maker(request)
    event_seq: int | None = None
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        res = await db.execute(select(MenuItem).where(MenuItem.id == item_id))
        item = res.scalar_one_or_none()
        if item is None:
            raise HTTPException(status_code=404, detail="Menu item not found.")
        await db.delete(item)
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="menu",
            action="MENU_ITEM_DELETED",
            message=f'Deleted menu item "{item.name}".',
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"itemId": str(item_id)},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="MENU_UPDATED",
            audience="all_tenant",
            payload={"deleted_item_id": str(item_id)},
        )
        event_seq = ev.event_seq

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="MENU_UPDATED",
        payload={"deleted_item_id": str(item_id)},
        audience="all_tenant",
        event_seq=event_seq,
        guest_payload={"refreshed": True},
        guest_broadcast=True,
    )
    return {"deleted_id": str(item_id)}
