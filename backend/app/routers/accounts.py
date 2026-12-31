from __future__ import annotations

import uuid
from datetime import UTC, datetime
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Request
from sqlalchemy import func, select

from app.config import Settings, get_settings
from app.core.audit_chain import append_audit_log
from app.core.deps import StaffPrincipal, get_current_staff, get_session_maker, has_permission
from app.core.security import (
    default_permissions_for_role,
    hash_secret_async,
    verify_secret_async,
)
from app.core.sync_helper import record_sync_event, serialize_user_public
from app.db.models import User
from app.db.session import with_tenant
from app.schemas.auth import AccountUpsertRequest
from app.ws.hub import ws_hub

router = APIRouter(prefix="/api/v1/accounts", tags=["accounts"])


def _require_account_manager(staff: StaffPrincipal) -> None:
    if staff.role != "admin" and not has_permission(staff, "canManageAccounts"):
        raise HTTPException(status_code=403, detail="Account management permission required.")


@router.get("")
async def list_accounts(
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> list[dict[str, Any]]:
    session_maker = get_session_maker(request)
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        res = await db.execute(select(User).order_by(User.created_at.asc()))
        return [serialize_user_public(u) for u in res.scalars().all()]


@router.post("")
async def upsert_account(
    body: AccountUpsertRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    _require_account_manager(staff)
    return await _save_account(
        account_id=body.id,
        body=body,
        request=request,
        staff=staff,
        settings=settings,
        allow_create_with_id=True,
    )


@router.put("/{account_id}")
async def update_account(
    account_id: uuid.UUID,
    body: AccountUpsertRequest,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    _require_account_manager(staff)
    return await _save_account(
        account_id=account_id,
        body=body,
        request=request,
        staff=staff,
        settings=settings,
        allow_create_with_id=False,
    )


async def _save_account(
    *,
    account_id: uuid.UUID | None,
    body: AccountUpsertRequest,
    request: Request,
    staff: StaffPrincipal,
    settings: Settings,
    allow_create_with_id: bool = False,
) -> dict[str, Any]:
    session_maker = get_session_maker(request)
    should_revoke_user_ws = False
    target_uid = account_id or uuid.uuid4()
    event_seq: int | None = None
    payload: dict[str, Any] = {}

    async with with_tenant(session_maker, staff.restaurant_id) as db:
        existing: User | None = None
        if account_id is not None:
            res = await db.execute(select(User).where(User.id == account_id))
            existing = res.scalar_one_or_none()
            if existing is None and not allow_create_with_id:
                raise HTTPException(status_code=404, detail="Account not found.")

        if body.role == "admin" and staff.role != "admin":
            raise HTTPException(
                status_code=403, detail="Only an Admin can create or promote Admin accounts."
            )
        if existing is not None and existing.role == "admin" and staff.role != "admin":
            raise HTTPException(
                status_code=403, detail="Only an Admin can modify Admin accounts."
            )

        dup_res = await db.execute(
            select(User).where(
                func.lower(User.username) == body.username.strip().lower(),
                User.id != target_uid,
            )
        )
        if dup_res.scalar_one_or_none() is not None:
            raise HTTPException(
                status_code=409, detail=f'Username "{body.username}" already exists.'
            )

        if existing is not None and existing.role == "admin" and existing.is_active:
            if not body.is_active or body.role != "admin":
                other_admins = await db.execute(
                    select(func.count(User.id)).where(
                        User.id != existing.id,
                        User.role == "admin",
                        User.is_active.is_(True),
                    )
                )
                if int(other_admins.scalar_one()) == 0:
                    raise HTTPException(
                        status_code=409,
                        detail="Cannot disable or demote the last active Admin account.",
                    )

        if body.pin:
            active_res = await db.execute(
                select(User).where(User.is_active.is_(True), User.id != target_uid)
            )
            for other in active_res.scalars().all():
                if await verify_secret_async(body.pin, other.pin_hash, settings):
                    raise HTTPException(
                        status_code=409,
                        detail="This quick-PIN is already assigned to another active staff member.",
                    )

        perms = (
            body.permissions
            if body.permissions is not None
            else (
                dict(existing.permissions)
                if existing is not None and existing.role == body.role
                else default_permissions_for_role(body.role)
            )
        )

        now = datetime.now(UTC)
        if existing is None:
            if not body.pin:
                raise HTTPException(status_code=400, detail="A 4–6 digit PIN is required.")
            if not body.password:
                raise HTTPException(status_code=400, detail="A password (6+ chars) is required.")
            user = User(
                id=target_uid,
                restaurant_id=staff.restaurant_id,
                username=body.username.strip(),
                display_name=body.display_name.strip(),
                role=body.role,
                pin_hash=await hash_secret_async(body.pin, settings),
                password_hash=await hash_secret_async(body.password, settings),
                permissions=perms,
                is_active=body.is_active,
            )
            db.add(user)
            await db.flush()
            action = "ACCOUNT_CREATED"
        else:
            creds_or_priv_changed = (
                not body.is_active
                or body.role != existing.role
                or bool(body.pin)
                or bool(body.password)
                or perms != existing.permissions
            )
            existing.username = body.username.strip()
            existing.display_name = body.display_name.strip()
            existing.role = body.role
            existing.permissions = perms
            existing.is_active = body.is_active
            if body.pin:
                existing.pin_hash = await hash_secret_async(body.pin, settings)
            if body.password:
                existing.password_hash = await hash_secret_async(body.password, settings)
            if creds_or_priv_changed:
                existing.token_revoked_after = now
                should_revoke_user_ws = True
            user = existing
            await db.flush()
            action = "ACCOUNT_UPDATED"

        payload = serialize_user_public(user)
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="accounts",
            action=action,
            message=f"{staff.display_name} saved staff account {user.username}.",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"accountId": str(user.id), "role": user.role},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="ACCOUNT_UPDATED",
            audience="staff",
            payload=payload,
        )
        event_seq = ev.event_seq

    if should_revoke_user_ws:
        await ws_hub.disconnect_staff_by_user(
            staff.restaurant_id, target_uid, code=4003, reason="Account updated"
        )
    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="ACCOUNT_UPDATED",
        payload=payload,
        audience="staff",
        event_seq=event_seq,
    )
    return payload


@router.delete("/{account_id}")
async def delete_account(
    account_id: uuid.UUID,
    request: Request,
    staff: StaffPrincipal = Depends(get_current_staff),
) -> dict[str, Any]:
    _require_account_manager(staff)
    session_maker = get_session_maker(request)
    event_seq: int | None = None
    async with with_tenant(session_maker, staff.restaurant_id) as db:
        res = await db.execute(select(User).where(User.id == account_id))
        target = res.scalar_one_or_none()
        if target is None:
            raise HTTPException(status_code=404, detail="Account not found.")
        if target.role == "admin" and staff.role != "admin":
            raise HTTPException(status_code=403, detail="Only an Admin can delete an Admin.")
        if target.role == "admin" and target.is_active:
            other_admins = await db.execute(
                select(func.count(User.id)).where(
                    User.id != target.id,
                    User.role == "admin",
                    User.is_active.is_(True),
                )
            )
            if int(other_admins.scalar_one()) == 0:
                raise HTTPException(
                    status_code=409, detail="Cannot delete the last active Admin account."
                )

        username = target.username
        await db.delete(target)
        await append_audit_log(
            db,
            restaurant_id=staff.restaurant_id,
            category="accounts",
            severity="warning",
            action="ACCOUNT_DELETED",
            message=f"{staff.display_name} deleted staff account {username}.",
            user_id=str(staff.user_id),
            user_name=staff.display_name,
            user_role=staff.role,
            metadata={"accountId": str(account_id)},
        )
        ev = await record_sync_event(
            db,
            restaurant_id=staff.restaurant_id,
            event_type="ACCOUNT_UPDATED",
            audience="staff",
            payload={"deleted_id": str(account_id)},
        )
        event_seq = ev.event_seq

    await ws_hub.disconnect_staff_by_user(
        staff.restaurant_id, account_id, code=4003, reason="Account deleted"
    )
    await ws_hub.publish_tenant_event(
        restaurant_id=staff.restaurant_id,
        event_type="ACCOUNT_UPDATED",
        payload={"deleted_id": str(account_id)},
        audience="staff",
        event_seq=event_seq,
    )
    return {"deleted_id": str(account_id)}
