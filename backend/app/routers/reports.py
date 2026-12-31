from __future__ import annotations

import uuid
from datetime import UTC, datetime
from decimal import Decimal
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query, Request, Response
from sqlalchemy import select

from app.config import Settings, get_settings
from app.core.audit_chain import append_audit_log, verify_audit_chain
from app.core.billing_engine import round_money
from app.core.deps import (
    StaffPrincipal,
    get_current_staff,
    get_current_staff_allow_suspended,
    get_session_maker,
    has_permission,
)
from app.core.sync_helper import (
    record_sync_event,
    serialize_audit_log,
    serialize_bill,
    serialize_category,
    serialize_expense,
    serialize_kot,
    serialize_menu_item,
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
    Restaurant,
    RestaurantTable,
    TableSession,
    User,
)
from app.db.session import with_tenant
from app.schemas.reports import ExpenseUpdateRequest, ExpenseUpsertRequest
from app.ws.hub import ws_hub

router = APIRouter(prefix="/api/v1", tags=["reports"])


def _require_reports(staff: StaffPrincipal) -> None:
    if staff.role != "admin" and not has_permission(staff, "canAccessReports"):
        raise HTTPException(status_code=403, detail="Reports & P&L permission required.")


@router.get("/expenses")
async def list_expenses(
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> list[dict[str, Any]]:
    _require_reports(staff)
    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        res = await db.execute(select(Expense).order_by(Expense.expense_date.desc()))
        return [serialize_expense(e) for e in res.scalars().all()]


async def _record_expense_mutation(
    db: Any,
    *,
    exp: Expense,
    staff: StaffPrincipal,
    action: str,
    verb: str,
) -> tuple[dict[str, Any], int]:
    payload = serialize_expense(exp)
    await append_audit_log(
        db,
        restaurant_id=staff.restaurant_id,
        category="billing",
        action=action,
        message=f'{verb} expense "{exp.title}" (₹{float(exp.amount):.2f}).',
        user_id=str(staff.user_id),
        user_name=staff.display_name,
        user_role=staff.role,
        metadata={"expenseId": str(exp.id), "amount": float(exp.amount)},
    )
    ev = await record_sync_event(
        db,
        restaurant_id=staff.restaurant_id,
        event_type="EXPENSE_UPDATED",
        audience="billing",
        payload=payload,
    )
    return payload, ev.event_seq


def _apply_expense_fields(
    exp: Expense, body: ExpenseUpsertRequest | ExpenseUpdateRequest
) -> None:
    exp.title = body.title.strip()
    exp.category = body.category.strip()
    exp.amount = round_money(body.amount)
    exp.payment_mode = body.payment_mode
    exp.notes = body.notes.strip()
    if body.expense_date is not None:
        exp.expense_date = body.expense_date
    if body.idempotency_key is not None:
        exp.idempotency_key = body.idempotency_key


@router.post("/expenses", status_code=201)
async def upsert_expense(
    body: ExpenseUpsertRequest,
    request: Request,
    response: Response,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    _require_reports(staff)
    session_maker = get_session_maker(request)
    payload: dict[str, Any] = {}
    ev_seq: int | None = None

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        idem_res = await db.execute(
            select(Expense).where(Expense.idempotency_key == body.idempotency_key)
        )
        existing_idem = idem_res.scalar_one_or_none()
        if existing_idem is not None:
            response.status_code = 200
            return serialize_expense(existing_idem)

        existing_by_id: Expense | None = None
        if body.id is not None:
            existing_by_id = (
                await db.execute(
                    select(Expense).where(Expense.id == body.id).with_for_update()
                )
            ).scalar_one_or_none()

        if existing_by_id is not None:
            _apply_expense_fields(existing_by_id, body)
            await db.flush()
            response.status_code = 200
            payload, ev_seq = await _record_expense_mutation(
                db,
                exp=existing_by_id,
                staff=staff,
                action="EXPENSE_UPDATED",
                verb="Updated",
            )
        else:
            now = datetime.now(UTC)
            exp = Expense(
                id=body.id or uuid.uuid4(),
                restaurant_id=staff.restaurant_id,
                idempotency_key=body.idempotency_key,
                title=body.title.strip(),
                category=body.category.strip(),
                amount=round_money(body.amount),
                payment_mode=body.payment_mode,
                notes=body.notes.strip(),
                expense_date=body.expense_date or now,
                created_by_user_id=str(staff.user_id),
                created_by_name=staff.display_name,
                created_at=now,
            )
            db.add(exp)
            await db.flush()
            payload, ev_seq = await _record_expense_mutation(
                db,
                exp=exp,
                staff=staff,
                action="EXPENSE_CREATED",
                verb="Recorded",
            )

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="EXPENSE_UPDATED",
        payload=payload,
        audience="billing",
        event_seq=ev_seq,
    )
    return payload


@router.put("/expenses/{expense_id}")
async def update_expense(
    expense_id: uuid.UUID,
    body: ExpenseUpdateRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    _require_reports(staff)
    session_maker = get_session_maker(request)
    payload: dict[str, Any] = {}
    ev_seq: int | None = None

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        exp = (
            await db.execute(
                select(Expense).where(Expense.id == expense_id).with_for_update()
            )
        ).scalar_one_or_none()
        if exp is None:
            raise HTTPException(status_code=404, detail="Expense not found.")
        _apply_expense_fields(exp, body)
        await db.flush()
        payload, ev_seq = await _record_expense_mutation(
            db,
            exp=exp,
            staff=staff,
            action="EXPENSE_UPDATED",
            verb="Updated",
        )

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="EXPENSE_UPDATED",
        payload=payload,
        audience="billing",
        event_seq=ev_seq,
    )
    return payload


@router.delete("/expenses/{expense_id}")
async def delete_expense(
    expense_id: uuid.UUID,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    _require_reports(staff)
    session_maker = get_session_maker(request)
    ev_seq: int | None = None
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        res = await db.execute(select(Expense).where(Expense.id == expense_id))
        exp = res.scalar_one_or_none()
        if exp is None:
            raise HTTPException(status_code=404, detail="Expense not found.")
        await db.delete(exp)
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="billing",
            action="EXPENSE_DELETED",
            message=f'Deleted expense "{exp.title}".',
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"expenseId": str(expense_id)},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="EXPENSE_UPDATED",
            audience="billing",
            payload={"deleted_id": str(expense_id)},
        )
        ev_seq = ev.event_seq

    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="EXPENSE_UPDATED",
        payload={"deleted_id": str(expense_id)},
        audience="billing",
        event_seq=ev_seq,
    )
    return {"deleted_id": str(expense_id)}


@router.get("/reports/pnl")
async def get_pnl_report(
    request: Request,
    start: datetime | None = Query(default=None),
    end: datetime | None = Query(default=None),
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    _require_reports(staff)
    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        bill_stmt = select(Bill).where(Bill.is_voided.is_(False))
        exp_stmt = select(Expense)
        if start is not None:
            bill_stmt = bill_stmt.where(Bill.created_at >= start)
            exp_stmt = exp_stmt.where(Expense.expense_date >= start)
        if end is not None:
            bill_stmt = bill_stmt.where(Bill.created_at <= end)
            exp_stmt = exp_stmt.where(Expense.expense_date <= end)

        bills = (await db.execute(bill_stmt)).scalars().all()
        expenses = (await db.execute(exp_stmt)).scalars().all()

        gross_sales = sum((Decimal(str(b.subtotal)) for b in bills), Decimal("0"))
        discounts = sum((Decimal(str(b.discount_amount)) for b in bills), Decimal("0"))
        total_tax = sum((Decimal(str(b.total_tax)) for b in bills), Decimal("0"))
        cgst = sum((Decimal(str(b.cgst_amount)) for b in bills), Decimal("0"))
        sgst = sum((Decimal(str(b.sgst_amount)) for b in bills), Decimal("0"))
        net_sales = sum((Decimal(str(b.grand_total)) for b in bills), Decimal("0"))
        total_expenses = sum((Decimal(str(e.amount)) for e in expenses), Decimal("0"))
        net_profit = net_sales - total_tax - total_expenses

        return {
            "bill_count": len(bills),
            "expense_count": len(expenses),
            "gross_sales": float(round_money(gross_sales)),
            "discounts": float(round_money(discounts)),
            "cgst": float(round_money(cgst)),
            "sgst": float(round_money(sgst)),
            "total_tax": float(round_money(total_tax)),
            "net_sales_incl_gst": float(round_money(net_sales)),
            "total_expenses": float(round_money(total_expenses)),
            "net_profit": float(round_money(net_profit)),
        }


@router.get("/logs")
async def list_audit_logs(
    request: Request,
    category: str | None = Query(default=None),
    severity: str | None = Query(default=None),
    limit: int = Query(default=200, ge=1, le=500),
    staff: StaffPrincipal = Depends(get_current_staff),
) -> list[dict[str, Any]]:
    if (
        staff.role not in {"admin", "manager"}
        and not has_permission(staff, "canAccessReports")
        and not has_permission(staff, "canManageLanAndBackups")
    ):
        raise HTTPException(status_code=403, detail="Audit log access required.")

    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        stmt = select(AuditLog).order_by(AuditLog.audit_seq.desc()).limit(limit)
        if category:
            stmt = stmt.where(AuditLog.category == category)
        if severity:
            stmt = stmt.where(AuditLog.severity == severity)
        res = await db.execute(stmt)
        return [serialize_audit_log(row) for row in res.scalars().all()]


@router.get("/logs/verify-chain")
async def verify_tenant_audit_chain(
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    if (
        staff.role not in {"admin", "manager"}
        and not has_permission(staff, "canAccessReports")
        and not has_permission(staff, "canManageLanAndBackups")
    ):
        raise HTTPException(status_code=403, detail="Audit log verification access required.")

    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        return await verify_audit_chain(db, staff.restaurant_id)


@router.get("/backups/archive.json")
async def export_tenant_archive(
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff_allow_suspended),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    if (
        staff.role not in {"admin", "manager"}
        and not has_permission(staff, "canManageLanAndBackups")
        and not has_permission(staff, "canAccessReports")
    ):
        raise HTTPException(status_code=403, detail="Archive export permission required.")

    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        rest = (
            await db.execute(select(Restaurant).where(Restaurant.id == staff.restaurant_id))
        ).scalar_one()
        users = (await db.execute(select(User))).scalars().all()
        cats = (await db.execute(select(MenuCategory))).scalars().all()
        items = (await db.execute(select(MenuItem))).scalars().all()
        tables = (await db.execute(select(RestaurantTable))).scalars().all()
        sessions = (await db.execute(select(TableSession))).scalars().all()
        kots = (await db.execute(select(KotOrder))).scalars().all()
        bills = (await db.execute(select(Bill))).scalars().all()
        expenses = (await db.execute(select(Expense))).scalars().all()
        logs = (
            await db.execute(select(AuditLog).order_by(AuditLog.audit_seq.asc()))
        ).scalars().all()

        return {
            "schema_version": 2,
            "exported_at": datetime.now(UTC).isoformat(),
            "restaurant": serialize_restaurant_public(rest),
            "accounts": [serialize_user_public(u) for u in users],
            "menu": {
                "categories": [serialize_category(c) for c in cats],
                "items": [serialize_menu_item(i) for i in items],
            },
            "tables": [serialize_table(t, rest, settings) for t in tables],
            "sessions": [
                serialize_session_for_staff(s, settings, include_pin=False) for s in sessions
            ],
            "kots": [serialize_kot(k) for k in kots],
            "bills": [serialize_bill(b) for b in bills],
            "expenses": [serialize_expense(e) for e in expenses],
            "audit_logs": [serialize_audit_log(row) for row in logs],
        }
