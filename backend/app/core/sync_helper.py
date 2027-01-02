from __future__ import annotations

import uuid
from datetime import UTC, datetime
from typing import Any
from urllib.parse import quote

from sqlalchemy.ext.asyncio import AsyncSession

from app.config import Settings
from app.core.security import decrypt_table_pin, sign_table_qr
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
    StockItem,
    StockMovement,
    SyncEvent,
    TableSession,
    User,
)
from app.logging_config import redact_sensitive_map


def serialize_restaurant_public(
    rest: Restaurant, *, include_admin_fields: bool = False
) -> dict[str, Any]:
    data: dict[str, Any] = {
        "id": str(rest.id),
        "slug": rest.slug,
        "name": rest.name,
        "tagline": rest.tagline,
        "owner_name": rest.owner_name,
        "email": rest.email,
        "website": rest.website,
        "logo_base64": rest.logo_base64,
        "address": rest.address,
        "phone": rest.phone,
        "gstin": rest.gstin,
        "owner_email": rest.owner_email,
        "city": rest.city,
        "state_code": rest.state_code,
        "currency_symbol": rest.currency_symbol,
        "gst_enabled_default": rest.gst_enabled_default,
        "default_gst_percent": float(rest.default_gst_percent),
        "printer_paper_size": rest.printer_paper_size,
        "wifi_ssid": rest.wifi_ssid,
        "bill_footer_note": rest.bill_footer_note,
        "enable_customer_self_order": rest.enable_customer_self_order,
        "require_waiter_qr_approval": rest.require_waiter_qr_approval,
        "high_ticket_verify_threshold": float(rest.high_ticket_verify_threshold),
        "hide_menu_when_closed": rest.hide_menu_when_closed,
        "custom_menu_url": rest.custom_menu_url,
        "menu_url_mode": rest.menu_url_mode,
        "onboarding_step": rest.onboarding_step,
        "plan_tier": rest.plan_tier,
        "qr_key_version": rest.qr_key_version,
        "qr_card_theme": rest.qr_card_theme,
        "qr_accent_preset": rest.qr_accent_preset,
        "qr_show_table_badge": rest.qr_show_table_badge,
        "subscription_status": rest.subscription_status,
        "updated_at": rest.updated_at.astimezone(UTC).isoformat(),
    }
    if include_admin_fields:
        data["pairing_code"] = rest.pairing_code
    return data


def serialize_user_public(user: User) -> dict[str, Any]:
    return {
        "id": str(user.id),
        "username": user.username,
        "display_name": user.display_name,
        "role": user.role,
        "email": user.email,
        "is_owner": user.is_owner,
        "is_active": user.is_active,
        "permissions": dict(user.permissions or {}),
        "created_at": user.created_at.astimezone(UTC).isoformat(),
        "updated_at": user.updated_at.astimezone(UTC).isoformat(),
    }


def serialize_category(cat: MenuCategory) -> dict[str, Any]:
    return {
        "id": str(cat.id),
        "name": cat.name,
        "sort_order": cat.sort_order,
        "is_active": cat.is_active,
        "updated_at": cat.updated_at.astimezone(UTC).isoformat(),
    }


def serialize_menu_item(item: MenuItem) -> dict[str, Any]:
    return {
        "id": str(item.id),
        "category_id": str(item.category_id),
        "name": item.name,
        "description": item.description,
        "price": float(item.price),
        "gst_percent": float(item.gst_percent),
        "dietary_type": item.dietary_type,
        "variants": list(item.variants or []),
        "add_ons": list(item.add_ons or []),
        "is_available": item.is_available,
        "sku": item.sku,
        "prep_time_minutes": item.prep_time_minutes,
        "sort_order": item.sort_order,
        "is_best_seller": item.is_best_seller,
        "updated_at": item.updated_at.astimezone(UTC).isoformat(),
    }


def serialize_table(
    table: RestaurantTable,
    restaurant: Restaurant,
    settings: Settings,
) -> dict[str, Any]:
    return serialize_table_fields(
        table,
        slug=restaurant.slug,
        qr_key_version=restaurant.qr_key_version,
        qr_signing_secret=restaurant.qr_signing_secret,
        settings=settings,
        custom_menu_url=restaurant.custom_menu_url,
        menu_url_mode=restaurant.menu_url_mode,
    )


def serialize_table_fields(
    table: RestaurantTable,
    *,
    slug: str,
    qr_key_version: int,
    qr_signing_secret: str,
    settings: Settings,
    custom_menu_url: str | None = None,
    menu_url_mode: str = "platform_default",
) -> dict[str, Any]:
    sig = sign_table_qr(qr_signing_secret, table.id, qr_key_version)
    custom_clean = (custom_menu_url or "").strip().rstrip("/")
    if menu_url_mode == "custom_cloudflare" and custom_clean:
        qr_url = (
            f"{custom_clean}/?r={quote(slug, safe='')}"
            f"&t={quote(table.code, safe='')}&sig={quote(sig, safe='')}"
        )
    else:
        base = settings.public_order_base_url.rstrip("/")
        qr_url = f"{base}/r/{slug}/t/{table.code}?sig={sig}"
    return {
        "id": str(table.id),
        "code": table.code,
        "name": table.name,
        "zone": table.zone,
        "capacity": table.capacity,
        "status": table.status,
        "current_session_id": str(table.current_session_id)
        if table.current_session_id
        else None,
        "pre_booked_guest_name": table.pre_booked_guest_name,
        "pre_booked_time": table.pre_booked_time,
        "pre_booked_note": table.pre_booked_note,
        "pre_booked_by": table.pre_booked_by,
        "pre_booked_at": table.pre_booked_at.astimezone(UTC).isoformat()
        if table.pre_booked_at
        else None,
        "shape": table.shape,
        "layout_x": table.layout_x,
        "layout_y": table.layout_y,
        "layout_rotation_deg": table.layout_rotation_deg,
        "qr_headline": table.qr_headline,
        "qr_accent_color_hex": table.qr_accent_color_hex,
        "qr_sig": sig,
        "qr_url": qr_url,
        "updated_at": table.updated_at.astimezone(UTC).isoformat(),
    }


def serialize_session_for_staff(
    session: TableSession,
    settings: Settings,
    *,
    include_pin: bool = True,
) -> dict[str, Any]:
    pin = (
        decrypt_table_pin(
            session.table_pin_cipher,
            session.restaurant_id,
            session.session_id,
            settings,
        )
        if include_pin and session.status != "closed"
        else None
    )
    return {
        "session_id": str(session.session_id),
        "table_id": str(session.table_id),
        "table_code": session.table_code,
        "status": session.status,
        "guest_count": session.guest_count,
        "customer_note": session.customer_note,
        "table_pin": pin,
        "pin_version": session.pin_version,
        "pin_failed_attempts": session.pin_failed_attempts,
        "pin_rotated_at": session.pin_rotated_at.astimezone(UTC).isoformat(),
        "token_version": session.token_version,
        "kot_ids": list(session.kot_ids or []),
        "opened_by_user_id": str(session.opened_by_user_id)
        if session.opened_by_user_id
        else None,
        "opened_by_name": session.opened_by_name,
        "created_at": session.created_at.astimezone(UTC).isoformat(),
        "closed_at": session.closed_at.astimezone(UTC).isoformat()
        if session.closed_at
        else None,
    }


def serialize_pending_qr_order(order: PendingQrOrder) -> dict[str, Any]:
    return {
        "id": str(order.id),
        "idempotency_key": str(order.idempotency_key),
        "session_id": str(order.session_id),
        "table_id": str(order.table_id),
        "table_code": order.table_code,
        "items": list(order.items or []),
        "estimated_total": float(order.estimated_total),
        "customer_note": order.customer_note,
        "status": order.status,
        "kot_id": str(order.kot_id) if order.kot_id else None,
        "expires_at": order.expires_at.astimezone(UTC).isoformat(),
        "created_at": order.created_at.astimezone(UTC).isoformat(),
    }


def serialize_kot(kot: KotOrder) -> dict[str, Any]:
    return {
        "id": str(kot.id),
        "idempotency_key": str(kot.idempotency_key),
        "kot_number": kot.kot_number,
        "session_id": str(kot.session_id) if kot.session_id else None,
        "table_id": str(kot.table_id) if kot.table_id else None,
        "table_code": kot.table_code,
        "source": kot.source,
        "status": kot.status,
        "items": list(kot.items or []),
        "notes": kot.notes,
        "created_by_user_id": kot.created_by_user_id,
        "created_by_name": kot.created_by_name,
        "created_at": kot.created_at.astimezone(UTC).isoformat(),
        "updated_at": kot.updated_at.astimezone(UTC).isoformat(),
        "prepared_at": kot.prepared_at.astimezone(UTC).isoformat()
        if kot.prepared_at
        else None,
        "ready_at": kot.ready_at.astimezone(UTC).isoformat() if kot.ready_at else None,
        "served_at": kot.served_at.astimezone(UTC).isoformat() if kot.served_at else None,
    }


def serialize_bill(bill: Bill) -> dict[str, Any]:
    return {
        "id": str(bill.id),
        "idempotency_key": str(bill.idempotency_key),
        "bill_number": bill.bill_number,
        "origin_mode": bill.origin_mode,
        "order_type": bill.order_type,
        "session_id": str(bill.session_id) if bill.session_id else None,
        "table_id": str(bill.table_id) if bill.table_id else None,
        "table_code": bill.table_code,
        "items": list(bill.items or []),
        "subtotal": float(bill.subtotal),
        "gst_enabled": bill.gst_enabled,
        "cgst_amount": float(bill.cgst_amount),
        "sgst_amount": float(bill.sgst_amount),
        "total_tax": float(bill.total_tax),
        "tax_breakdown": dict(bill.tax_breakdown or {}),
        "discount_type": bill.discount_type,
        "discount_value": float(bill.discount_value),
        "discount_amount": float(bill.discount_amount),
        "grand_total": float(bill.grand_total),
        "payment_mode": bill.payment_mode,
        "payment_breakdown": dict(bill.payment_breakdown or {}),
        "cash_received": float(bill.cash_received),
        "change_due": float(bill.change_due),
        "created_by_user_id": bill.created_by_user_id,
        "created_by_name": bill.created_by_name,
        "created_at": bill.created_at.astimezone(UTC).isoformat(),
        "is_voided": bill.is_voided,
        "void_reason": bill.void_reason,
        "voided_by_user_id": bill.voided_by_user_id,
        "voided_at": bill.voided_at.astimezone(UTC).isoformat() if bill.voided_at else None,
        "customer_name": bill.customer_name,
        "customer_phone": bill.customer_phone,
        "notes": bill.notes,
    }


def serialize_expense(exp: Expense) -> dict[str, Any]:
    return {
        "id": str(exp.id),
        "idempotency_key": str(exp.idempotency_key),
        "title": exp.title,
        "category": exp.category,
        "amount": float(exp.amount),
        "payment_mode": exp.payment_mode,
        "notes": exp.notes,
        "expense_date": exp.expense_date.astimezone(UTC).isoformat(),
        "created_by_user_id": exp.created_by_user_id,
        "created_by_name": exp.created_by_name,
        "created_at": exp.created_at.astimezone(UTC).isoformat(),
    }


def serialize_audit_log(log: AuditLog) -> dict[str, Any]:
    return {
        "id": str(log.id),
        "audit_seq": log.audit_seq,
        "timestamp": log.timestamp.astimezone(UTC).isoformat(),
        "category": log.category,
        "severity": log.severity,
        "action": log.action,
        "message": log.message,
        "user_id": log.user_id,
        "user_name": log.user_name,
        "user_role": log.user_role,
        "device_id": log.device_id,
        "metadata": redact_sensitive_map(log.metadata_json),
        "prev_hash": log.prev_hash,
        "entry_hash": log.entry_hash,
    }


def serialize_device(dev: PairedDevice) -> dict[str, Any]:
    return {
        "id": str(dev.id),
        "device_id": dev.device_id,
        "name": dev.name,
        "platform": dev.platform,
        "is_print_host": dev.is_print_host,
        "auto_print_bills": dev.auto_print_bills,
        "auto_print_kots": dev.auto_print_kots,
        "last_seen_at": dev.last_seen_at.astimezone(UTC).isoformat(),
        "revoked_at": dev.revoked_at.astimezone(UTC).isoformat() if dev.revoked_at else None,
        "created_at": dev.created_at.astimezone(UTC).isoformat(),
    }


def serialize_stock_item(item: StockItem) -> dict[str, Any]:
    return {
        "id": str(item.id),
        "name": item.name,
        "sku": item.sku,
        "category": item.category,
        "unit": item.unit,
        "current_qty": float(item.current_qty),
        "min_threshold": float(item.min_threshold),
        "par_level": float(item.par_level),
        "unit_cost": float(item.unit_cost),
        "supplier_name": item.supplier_name,
        "supplier_phone": item.supplier_phone,
        "storage_location": item.storage_location,
        "linked_menu_item_ids": list(item.linked_menu_item_ids or []),
        "notes": item.notes,
        "is_active": item.is_active,
        "last_restocked_at": item.last_restocked_at.astimezone(UTC).isoformat()
        if item.last_restocked_at
        else None,
        "created_at": item.created_at.astimezone(UTC).isoformat(),
        "updated_at": item.updated_at.astimezone(UTC).isoformat(),
    }


def serialize_stock_movement(mov: StockMovement) -> dict[str, Any]:
    return {
        "id": str(mov.id),
        "stock_item_id": str(mov.stock_item_id),
        "stock_item_name": mov.stock_item_name,
        "unit": mov.unit,
        "type": mov.movement_type,
        "quantity_delta": float(mov.quantity_delta),
        "quantity_before": float(mov.quantity_before),
        "quantity_after": float(mov.quantity_after),
        "unit_cost": float(mov.unit_cost),
        "total_cost": float(mov.total_cost),
        "reason": mov.reason,
        "reference_note": mov.reference_note,
        "supplier_name": mov.supplier_name,
        "performed_by_user_id": mov.performed_by_user_id,
        "performed_by_name": mov.performed_by_name,
        "idempotency_key": str(mov.idempotency_key) if mov.idempotency_key else None,
        "created_at": mov.created_at.astimezone(UTC).isoformat(),
    }


async def record_sync_event(
    db: AsyncSession,
    *,
    restaurant_id: uuid.UUID,
    event_type: str,
    audience: str,
    payload: dict[str, Any],
) -> SyncEvent:
    ev = SyncEvent(
        restaurant_id=restaurant_id,
        event_type=event_type,
        audience=audience,
        payload={} if event_type == "FULL_RELOAD" else payload,
        created_at=datetime.now(UTC),
    )
    db.add(ev)
    await db.flush()
    return ev
