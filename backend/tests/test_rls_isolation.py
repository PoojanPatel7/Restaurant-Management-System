from __future__ import annotations

import uuid
from typing import Any

import pytest
from httpx import AsyncClient
from sqlalchemy import select, text
from sqlalchemy.exc import DBAPIError

from app.db.models import Bill, MenuItem, RestaurantTable
from app.db.session import with_tenant
from tests.conftest import login_staff


@pytest.mark.asyncio
async def test_postgres_force_rls_blocks_unscoped_and_cross_tenant_db_access(
    app_instance: Any, seeded_tenants: dict[str, dict[str, str]]
) -> None:
    maker = app_instance.state.session_maker
    rid_a = uuid.UUID(seeded_tenants["a"]["restaurant_id"])
    rid_b = uuid.UUID(seeded_tenants["b"]["restaurant_id"])

    # 1. Without app.restaurant_id set, non-superuser `plategrid_app` sees 0 tenant rows
    async with maker() as db:
        async with db.begin():
            await db.execute(text("SELECT set_config('app.restaurant_id', '', true)"))
            rows = (await db.execute(select(RestaurantTable))).scalars().all()
            assert rows == []

    # 2. Scoped to A, reading tables never returns B's rows, and cross-tenant write fails RLS
    async with with_tenant(maker, rid_a) as db:
        a_tables = (await db.execute(select(RestaurantTable))).scalars().all()
        assert len(a_tables) >= 4
        assert all(t.restaurant_id == rid_a for t in a_tables)

        foreign_table = RestaurantTable(
            id=uuid.uuid4(),
            restaurant_id=rid_b,
            code="HACK",
            name="Cross Tenant",
        )
        db.add(foreign_table)
        with pytest.raises(DBAPIError):
            await db.flush()


@pytest.mark.asyncio
async def test_api_cross_tenant_isolation(
    client: AsyncClient, seeded_tenants: dict[str, dict[str, str]]
) -> None:
    rid_a = seeded_tenants["a"]["restaurant_id"]
    rid_b = seeded_tenants["b"]["restaurant_id"]

    tok_a, _ = await login_staff(client, restaurant_id=rid_a, username="admin", pin="1234")
    tok_b, _ = await login_staff(client, restaurant_id=rid_b, username="admin", pin="1234")

    tables_b = (
        await client.get("/api/v1/tables", headers={"Authorization": f"Bearer {tok_b}"})
    ).json()
    menu_b = (
        await client.get("/api/v1/menu", headers={"Authorization": f"Bearer {tok_b}"})
    ).json()
    b_table_id = tables_b[0]["id"]
    b_item_id = menu_b["items"][0]["id"]

    # Tenant A opens a table in B -> 404 (RLS hides B's table)
    resp_open = await client.post(
        f"/api/v1/tables/{b_table_id}/open",
        json={"guest_count": 2},
        headers={"Authorization": f"Bearer {tok_a}"},
    )
    assert resp_open.status_code == 404

    # Tenant B opens its own table
    resp_open_b = await client.post(
        f"/api/v1/tables/{b_table_id}/open",
        json={"guest_count": 2},
        headers={"Authorization": f"Bearer {tok_b}"},
    )
    assert resp_open_b.status_code == 200
    b_session_id = resp_open_b.json()["session"]["session_id"]

    # Tenant A cannot create KOT on B's session or close B's session
    resp_kot = await client.post(
        "/api/v1/kots",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "session_id": b_session_id,
            "items": [{"menuItemId": b_item_id, "qty": 1}],
        },
        headers={"Authorization": f"Bearer {tok_a}"},
    )
    assert resp_kot.status_code == 404

    resp_close = await client.post(
        f"/api/v1/sessions/{b_session_id}/close",
        json={"reason": "cross tenant"},
        headers={"Authorization": f"Bearer {tok_a}"},
    )
    assert resp_close.status_code == 404

    # Tenant A cannot bill B's menu item even via direct bill
    resp_bill = await client.post(
        "/api/v1/bills",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "order_type": "directCounter",
            "items": [{"menuItemId": b_item_id, "qty": 1}],
        },
        headers={"Authorization": f"Bearer {tok_a}"},
    )
    assert resp_bill.status_code == 400

    # Ensure MenuItem/Bill unused warning isn't triggered
    assert Bill.__tablename__ == "bills"
    assert MenuItem.__tablename__ == "menu_items"
