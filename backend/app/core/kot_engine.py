from __future__ import annotations

from copy import deepcopy
from datetime import UTC, datetime
from typing import Any

from app.db.models import KotOrder


class KotWorkflowError(Exception):
    def __init__(self, status_code: int, message: str) -> None:
        super().__init__(message)
        self.status_code = status_code
        self.message = message


def _now_iso(now: datetime) -> str:
    return now.astimezone(UTC).isoformat()


def _is_item_served(kot_status: str, item: dict[str, Any]) -> bool:
    return bool(item.get("isVoided")) or bool(item.get("isServed")) or kot_status == "served"


def _is_item_ready_for_pickup(kot_status: str, item: dict[str, Any]) -> bool:
    return (
        not bool(item.get("isVoided"))
        and not _is_item_served(kot_status, item)
        and (kot_status == "ready" or bool(item.get("isDone")))
    )


def ensure_kot_mutable(
    kot: KotOrder,
    *,
    session_status: str | None = None,
    has_active_bill: bool = False,
) -> None:
    if session_status == "closed" or has_active_bill:
        raise KotWorkflowError(
            409,
            f"Cannot undo or modify {kot.kot_number} after the table bill is settled and closed.",
        )
    if kot.status == "voided":
        raise KotWorkflowError(409, f"Voided KOT {kot.kot_number} cannot be modified.")


def apply_toggle_item_ready(
    kot: KotOrder,
    item_index: int,
    now: datetime,
    *,
    session_status: str | None = None,
    has_active_bill: bool = False,
) -> None:
    ensure_kot_mutable(kot, session_status=session_status, has_active_bill=has_active_bill)
    items = deepcopy(kot.items)
    if item_index < 0 or item_index >= len(items):
        raise KotWorkflowError(400, "Invalid KOT item index.")

    target = items[item_index]
    if target.get("isVoided") or _is_item_served(kot.status, target):
        raise KotWorkflowError(409, "Served or voided items cannot be toggled back to cooking.")

    now_iso = _now_iso(now)
    was_ready = _is_item_ready_for_pickup(kot.status, target)
    next_ready = not was_ready

    if kot.status == "ready" and not next_ready:
        for i, item in enumerate(items):
            if item.get("isVoided") or _is_item_served(kot.status, item):
                continue
            if i == item_index:
                item["isDone"] = False
                item.pop("readyAt", None)
            elif not item.get("isDone"):
                item["isDone"] = True
                item["readyAt"] = item.get("readyAt") or (
                    kot.ready_at.isoformat() if kot.ready_at else now_iso
                )
    else:
        if next_ready:
            target["isDone"] = True
            target["readyAt"] = now_iso
        else:
            target["isDone"] = False
            target.pop("readyAt", None)

    unserved_active = [
        i for i in items if not i.get("isVoided") and not i.get("isServed")
    ]
    if (
        kot.status == "preparing"
        and unserved_active
        and all(bool(i.get("isDone")) for i in unserved_active)
    ):
        next_status = "ready"
    elif kot.status == "ready" and any(not bool(i.get("isDone")) for i in unserved_active):
        next_status = "preparing"
    else:
        next_status = kot.status

    kot.items = items
    kot.status = next_status
    kot.updated_at = now


def apply_void_item(
    kot: KotOrder,
    item_index: int,
    reason: str,
    now: datetime,
    *,
    session_status: str | None = None,
    has_active_bill: bool = False,
) -> dict[str, Any]:
    ensure_kot_mutable(kot, session_status=session_status, has_active_bill=has_active_bill)
    items = deepcopy(kot.items)
    if item_index < 0 or item_index >= len(items):
        raise KotWorkflowError(400, "Invalid KOT item index.")

    clean_reason = reason.strip()
    if len(clean_reason) < 2:
        raise KotWorkflowError(400, "Void reason must be at least 2 characters.")

    target = items[item_index]
    if target.get("isVoided"):
        raise KotWorkflowError(409, "This KOT item is already voided.")

    target["isVoided"] = True
    target["voidReason"] = clean_reason

    active_items = [i for i in items if not i.get("isVoided")]
    if not active_items:
        next_status = "voided"
    else:
        all_served = all(bool(i.get("isServed")) for i in active_items)
        unserved_active = [i for i in active_items if not i.get("isServed")]
        if all_served:
            next_status = "served"
        elif unserved_active and all(bool(i.get("isDone")) for i in unserved_active):
            next_status = "ready"
        else:
            next_status = kot.status

    kot.items = items
    kot.status = next_status
    kot.updated_at = now
    if next_status == "served":
        kot.prepared_at = kot.prepared_at or now
        kot.ready_at = kot.ready_at or now
        kot.served_at = kot.served_at or now
    elif next_status == "ready":
        kot.prepared_at = kot.prepared_at or now
        kot.ready_at = kot.ready_at or now
        kot.served_at = None
    return target
    if next_status == "preparing":
        kot.prepared_at = kot.prepared_at or now
        # Clear downstream timestamps cleanly on rollback
        kot.ready_at = None
        kot.served_at = None
    elif next_status == "ready":
        kot.ready_at = kot.ready_at or now
        kot.served_at = None
    elif next_status == "newOrder":
        kot.prepared_at = None
        kot.ready_at = None
        kot.served_at = None


def apply_toggle_item_served(
    kot: KotOrder,
    item_index: int,
    now: datetime,
    *,
    session_status: str | None = None,
    has_active_bill: bool = False,
) -> None:
    ensure_kot_mutable(kot, session_status=session_status, has_active_bill=has_active_bill)
    items = deepcopy(kot.items)
    if item_index < 0 or item_index >= len(items):
        raise KotWorkflowError(400, "Invalid KOT item index.")

    target = items[item_index]
    if target.get("isVoided"):
        raise KotWorkflowError(409, "Voided items cannot be marked served.")

    now_iso = _now_iso(now)
    next_served = not _is_item_served(kot.status, target)

    if kot.status == "served" and not next_served:
        for i, item in enumerate(items):
            if item.get("isVoided"):
                continue
            if i == item_index:
                item["isServed"] = False
                item.pop("servedAt", None)
                item["isDone"] = True
                item["readyAt"] = item.get("readyAt") or (
                    kot.ready_at.isoformat() if kot.ready_at else now_iso
                )
            elif not item.get("isServed"):
                item["isServed"] = True
                item["isDone"] = True
                item["readyAt"] = item.get("readyAt") or (
                    kot.ready_at.isoformat() if kot.ready_at else now_iso
                )
                item["servedAt"] = item.get("servedAt") or (
                    kot.served_at.isoformat() if kot.served_at else now_iso
                )
    else:
        if next_served:
            target["isServed"] = True
            target["isDone"] = True
            target["readyAt"] = target.get("readyAt") or now_iso
            target["servedAt"] = now_iso
        else:
            target["isServed"] = False
            target.pop("servedAt", None)

    active_next = [i for i in items if not i.get("isVoided")]
    all_served = bool(active_next) and all(bool(i.get("isServed")) for i in active_next)
    unserved_active = [i for i in active_next if not i.get("isServed")]

    if all_served:
        next_status = "served"
    elif kot.status == "served":
        next_status = "ready"
    elif (
        kot.status == "preparing"
        and unserved_active
        and all(bool(i.get("isDone")) for i in unserved_active)
    ):
        next_status = "ready"
    else:
        next_status = kot.status

    kot.items = items
    kot.status = next_status
    kot.updated_at = now


def apply_void_item(
    kot: KotOrder,
    item_index: int,
    reason: str,
    now: datetime,
    *,
    session_status: str | None = None,
    has_active_bill: bool = False,
) -> dict[str, Any]:
    ensure_kot_mutable(kot, session_status=session_status, has_active_bill=has_active_bill)
    items = deepcopy(kot.items)
    if item_index < 0 or item_index >= len(items):
        raise KotWorkflowError(400, "Invalid KOT item index.")

    clean_reason = reason.strip()
    if len(clean_reason) < 2:
        raise KotWorkflowError(400, "Void reason must be at least 2 characters.")

    target = items[item_index]
    if target.get("isVoided"):
        raise KotWorkflowError(409, "This KOT item is already voided.")

    target["isVoided"] = True
    target["voidReason"] = clean_reason

    active_items = [i for i in items if not i.get("isVoided")]
    if not active_items:
        next_status = "voided"
    else:
        all_served = all(bool(i.get("isServed")) for i in active_items)
        unserved_active = [i for i in active_items if not i.get("isServed")]
        if all_served:
            next_status = "served"
        elif unserved_active and all(bool(i.get("isDone")) for i in unserved_active):
            next_status = "ready"
        else:
            next_status = kot.status

    kot.items = items
    kot.status = next_status
    kot.updated_at = now
    if next_status == "served":
        kot.prepared_at = kot.prepared_at or now
        kot.ready_at = kot.ready_at or now
        kot.served_at = kot.served_at or now
    elif next_status == "ready":
        kot.prepared_at = kot.prepared_at or now
        kot.ready_at = kot.ready_at or now
        kot.served_at = None
    return target
    if next_status == "served":
        kot.ready_at = kot.ready_at or now
        kot.served_at = kot.served_at or now
    elif next_status == "ready":
        kot.ready_at = kot.ready_at or now
        kot.served_at = None
    elif next_status == "preparing":
        kot.prepared_at = kot.prepared_at or now
        kot.ready_at = None
        kot.served_at = None


def apply_serve_ready_items(
    kot: KotOrder,
    now: datetime,
    *,
    session_status: str | None = None,
    has_active_bill: bool = False,
) -> None:
    ensure_kot_mutable(kot, session_status=session_status, has_active_bill=has_active_bill)
    if kot.status == "served" or not any(
        _is_item_ready_for_pickup(kot.status, i) for i in kot.items
    ):
        raise KotWorkflowError(
            409, f"No ready items waiting for pickup on {kot.kot_number}."
        )

    now_iso = _now_iso(now)
    items = deepcopy(kot.items)
    for item in items:
        if _is_item_ready_for_pickup(kot.status, item):
            item["isServed"] = True
            item["isDone"] = True
            item["readyAt"] = item.get("readyAt") or now_iso
            item["servedAt"] = now_iso

    active_next = [i for i in items if not i.get("isVoided")]
    all_served = bool(active_next) and all(bool(i.get("isServed")) for i in active_next)
    kot.items = items
    kot.updated_at = now
    if all_served:
        kot.status = "served"
        kot.served_at = kot.served_at or now


def apply_status_change(
    kot: KotOrder,
    next_status: str,
    now: datetime,
    *,
    session_status: str | None = None,
    has_active_bill: bool = False,
) -> None:
    if next_status not in {"newOrder", "preparing", "ready", "served", "voided"}:
        raise KotWorkflowError(400, f"Invalid KOT status: {next_status}")
    if session_status == "closed" or has_active_bill:
        raise KotWorkflowError(
            409,
            f"Cannot undo or modify {kot.kot_number} after the table bill is settled and closed.",
        )
    if kot.status == "voided" and next_status != "voided":
        raise KotWorkflowError(409, f"Voided KOT {kot.kot_number} cannot be reopened.")

    now_iso = _now_iso(now)
    items = deepcopy(kot.items)

    if next_status == "served":
        for item in items:
            if item.get("isVoided"):
                continue
            item["isDone"] = True
            item["isServed"] = True
            item["readyAt"] = item.get("readyAt") or now_iso
            item["servedAt"] = item.get("servedAt") or now_iso
        kot.prepared_at = kot.prepared_at or now
        kot.ready_at = kot.ready_at or now
        kot.served_at = kot.served_at or now
    elif next_status == "ready":
        if kot.status == "served":
            for item in items:
                if item.get("isVoided"):
                    continue
                item["isServed"] = False
                item.pop("servedAt", None)
                item["isDone"] = True
                item["readyAt"] = item.get("readyAt") or now_iso
        else:
            for item in items:
                if item.get("isVoided") or item.get("isServed"):
                    continue
                item["isDone"] = True
                item["readyAt"] = item.get("readyAt") or now_iso
        kot.prepared_at = kot.prepared_at or now
        kot.ready_at = kot.ready_at or now
        kot.served_at = None
    elif next_status == "preparing":
        if kot.status == "served":
            for item in items:
                if item.get("isVoided"):
                    continue
                item["isServed"] = False
                item.pop("servedAt", None)
                item["isDone"] = False
                item.pop("readyAt", None)
        elif kot.status == "ready":
            for item in items:
                if item.get("isVoided") or item.get("isServed"):
                    continue
                item["isDone"] = False
                item.pop("readyAt", None)
        kot.prepared_at = kot.prepared_at or now
        kot.ready_at = None
        kot.served_at = None
    elif next_status == "newOrder":
        if kot.status in {"served", "ready", "preparing"}:
            for item in items:
                if item.get("isVoided"):
                    continue
                item["isServed"] = False
                item.pop("servedAt", None)
                item["isDone"] = False
                item.pop("readyAt", None)
        kot.prepared_at = None
        kot.ready_at = None
        kot.served_at = None

    kot.items = items
    kot.status = next_status
    kot.updated_at = now


def apply_void_item(
    kot: KotOrder,
    item_index: int,
    reason: str,
    now: datetime,
    *,
    session_status: str | None = None,
    has_active_bill: bool = False,
) -> dict[str, Any]:
    ensure_kot_mutable(kot, session_status=session_status, has_active_bill=has_active_bill)
    items = deepcopy(kot.items)
    if item_index < 0 or item_index >= len(items):
        raise KotWorkflowError(400, "Invalid KOT item index.")

    clean_reason = reason.strip()
    if len(clean_reason) < 2:
        raise KotWorkflowError(400, "Void reason must be at least 2 characters.")

    target = items[item_index]
    if target.get("isVoided"):
        raise KotWorkflowError(409, "This KOT item is already voided.")

    target["isVoided"] = True
    target["voidReason"] = clean_reason

    active_items = [i for i in items if not i.get("isVoided")]
    if not active_items:
        next_status = "voided"
    else:
        all_served = all(bool(i.get("isServed")) for i in active_items)
        unserved_active = [i for i in active_items if not i.get("isServed")]
        if all_served:
            next_status = "served"
        elif unserved_active and all(bool(i.get("isDone")) for i in unserved_active):
            next_status = "ready"
        else:
            next_status = kot.status

    kot.items = items
    kot.status = next_status
    kot.updated_at = now
    if next_status == "served":
        kot.prepared_at = kot.prepared_at or now
        kot.ready_at = kot.ready_at or now
        kot.served_at = kot.served_at or now
    elif next_status == "ready":
        kot.prepared_at = kot.prepared_at or now
        kot.ready_at = kot.ready_at or now
        kot.served_at = None
    return target
