from __future__ import annotations

import uuid
from typing import Any

import pytest
from httpx import AsyncClient
from sqlalchemy import text
from sqlalchemy.exc import DBAPIError

from app.core.audit_chain import GENESIS_HASH, compute_audit_entry_hash
from app.db.session import with_tenant
from tests.conftest import login_staff


@pytest.mark.asyncio
async def test_voided_bill_immutability_and_hard_delete_blocked_at_db_and_api(
    client: AsyncClient,
    app_instance: Any,
    admin_engine: tuple[Any, Any],
    seeded_tenants: dict[str, dict[str, str]],
) -> None:
    rid = seeded_tenants["a"]["restaurant_id"]
    admin_tok, _ = await login_staff(
        client, restaurant_id=rid, username="admin", pin="1234"
    )
    menu = (
        await client.get("/api/v1/menu", headers={"Authorization": f"Bearer {admin_tok}"})
    ).json()
    item_id = menu["items"][0]["id"]

    created = await client.post(
        "/api/v1/bills",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "order_type": "directCounter",
            "items": [{"menuItemId": item_id, "qty": 1}],
            "payment_mode": "cash",
        },
        headers={"Authorization": f"Bearer {admin_tok}"},
    )
    assert created.status_code == 201
    bill_id = created.json()["id"]

    # Hard DELETE on bills does not exist in REST API (405 Method Not Allowed)
    del_resp = await client.delete(
        f"/api/v1/bills/{bill_id}",
        headers={"Authorization": f"Bearer {admin_tok}"},
    )
    assert del_resp.status_code == 405

    # Void with mandatory reason works
    void_resp = await client.post(
        f"/api/v1/bills/{bill_id}/void",
        json={"reason": "Customer cancelled before dispatch"},
        headers={"Authorization": f"Bearer {admin_tok}"},
    )
    assert void_resp.status_code == 200
    assert void_resp.json()["is_voided"] is True

    # Re-voiding or modifying via API returns 409
    revoid = await client.post(
        f"/api/v1/bills/{bill_id}/void",
        json={"reason": "Second attempt"},
        headers={"Authorization": f"Bearer {admin_tok}"},
    )
    assert revoid.status_code == 409

    # Direct SQL UPDATE attempting to un-void is blocked by PostgreSQL trigger
    maker = app_instance.state.session_maker
    with pytest.raises(DBAPIError, match="immutable"):
        async with with_tenant(maker, rid) as db:
            await db.execute(
                text("UPDATE bills SET is_voided = false WHERE id = :bid"),
                {"bid": uuid.UUID(bill_id)},
            )

    # Direct SQL DELETE by runtime role AND superuser is blocked by trigger/permissions
    with pytest.raises(DBAPIError):
        async with with_tenant(maker, rid) as db:
            await db.execute(
                text("DELETE FROM bills WHERE id = :bid"),
                {"bid": uuid.UUID(bill_id)},
            )

    _, super_maker = admin_engine
    with pytest.raises(DBAPIError, match="Hard DELETE on bills is disabled"):
        async with super_maker() as db:  # type: ignore[operator]
            async with db.begin():
                await db.execute(
                    text("DELETE FROM bills WHERE id = :bid"),
                    {"bid": uuid.UUID(bill_id)},
                )


@pytest.mark.asyncio
async def test_audit_hash_chain_verification_and_immutability(
    client: AsyncClient,
    admin_engine: tuple[object, object],
    seeded_tenants: dict[str, dict[str, str]],
) -> None:
    rid = seeded_tenants["a"]["restaurant_id"]
    admin_tok, _ = await login_staff(
        client, restaurant_id=rid, username="admin", pin="1234"
    )
    tables = (
        await client.get("/api/v1/tables", headers={"Authorization": f"Bearer {admin_tok}"})
    ).json()
    menu = (
        await client.get("/api/v1/menu", headers={"Authorization": f"Bearer {admin_tok}"})
    ).json()

    opened = await client.post(
        f"/api/v1/tables/{tables[0]['id']}/open",
        json={"guest_count": 2},
        headers={"Authorization": f"Bearer {admin_tok}"},
    )
    assert opened.status_code == 200
    session_id = opened.json()["session"]["session_id"]

    await client.post(
        "/api/v1/kots",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "session_id": session_id,
            "items": [{"menuItemId": menu["items"][0]["id"], "qty": 1}],
        },
        headers={"Authorization": f"Bearer {admin_tok}"},
    )
    await client.post(
        "/api/v1/bills",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "order_type": "table",
            "session_id": session_id,
            "payment_mode": "cash",
        },
        headers={"Authorization": f"Bearer {admin_tok}"},
    )

    verify_resp = await client.get(
        "/api/v1/logs/verify-chain",
        headers={"Authorization": f"Bearer {admin_tok}"},
    )
    assert verify_resp.status_code == 200
    v_data = verify_resp.json()
    assert v_data["valid"] is True
    assert v_data["checkedCount"] >= 4

    # Verify logs API never leaks plaintext PINs or passwords
    logs_resp = await client.get(
        "/api/v1/logs",
        headers={"Authorization": f"Bearer {admin_tok}"},
    )
    assert logs_resp.status_code == 200
    raw_dump = logs_resp.text
    assert "table_pin" not in raw_dump
    assert "1234" not in raw_dump

    # Verify audit_logs is immutable at PostgreSQL trigger level
    _, super_maker = admin_engine
    with pytest.raises(DBAPIError, match="append-only"):
        async with super_maker() as db:  # type: ignore[operator]
            async with db.begin():
                await db.execute(
                    text("UPDATE audit_logs SET message = 'tampered' WHERE restaurant_id = :rid"),
                    {"rid": uuid.UUID(rid)},
                )

    # Verify hash function catches tampering deterministically
    logs = logs_resp.json()
    earliest = sorted(logs, key=lambda x: x["audit_seq"])[0]
    assert earliest["prev_hash"] == GENESIS_HASH
    from datetime import datetime

    recomputed = compute_audit_entry_hash(
        restaurant_id=rid,
        audit_seq=earliest["audit_seq"],
        timestamp=datetime.fromisoformat(earliest["timestamp"]),
        category=earliest["category"],
        severity=earliest["severity"],
        action=earliest["action"],
        message=earliest["message"],
        user_id=earliest["user_id"],
        user_name=earliest["user_name"],
        user_role=earliest["user_role"],
        device_id=earliest["device_id"],
        metadata=earliest["metadata"],
        prev_hash=earliest["prev_hash"],
    )
    assert recomputed == earliest["entry_hash"]
