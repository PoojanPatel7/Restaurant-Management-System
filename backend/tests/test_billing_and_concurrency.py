from __future__ import annotations

import asyncio
import uuid
from typing import Any

import pytest
from httpx import AsyncClient
from sqlalchemy import select

from app.db.models import Bill
from app.db.session import with_tenant
from tests.conftest import login_staff


@pytest.mark.asyncio
async def test_concurrent_double_bill_race_allows_strictly_one_bill(
    client: AsyncClient,
    app_instance: Any,
    seeded_tenants: dict[str, dict[str, str]],
) -> None:
    rid = seeded_tenants["a"]["restaurant_id"]
    tok, _ = await login_staff(client, restaurant_id=rid, username="cashier", pin="5555")

    tables = (
        await client.get("/api/v1/tables", headers={"Authorization": f"Bearer {tok}"})
    ).json()
    menu = (
        await client.get("/api/v1/menu", headers={"Authorization": f"Bearer {tok}"})
    ).json()
    table_id = tables[0]["id"]
    item_id = menu["items"][0]["id"]

    open_resp = await client.post(
        f"/api/v1/tables/{table_id}/open",
        json={"guest_count": 3},
        headers={"Authorization": f"Bearer {tok}"},
    )
    assert open_resp.status_code == 200
    session_id = open_resp.json()["session"]["session_id"]

    kot_resp = await client.post(
        "/api/v1/kots",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "session_id": session_id,
            "items": [{"menuItemId": item_id, "qty": 2}],
        },
        headers={"Authorization": f"Bearer {tok}"},
    )
    assert kot_resp.status_code == 201

    async def settle_attempt() -> int:
        r = await client.post(
            "/api/v1/bills",
            json={
                "idempotency_key": str(uuid.uuid4()),
                "order_type": "table",
                "session_id": session_id,
                "payment_mode": "upi",
            },
            headers={"Authorization": f"Bearer {tok}"},
        )
        return r.status_code

    statuses = await asyncio.gather(*(settle_attempt() for _ in range(5)))
    assert statuses.count(201) == 1
    assert statuses.count(409) == 4

    maker = app_instance.state.session_maker
    async with with_tenant(maker, rid) as db:
        bills = (
            await db.execute(
                select(Bill).where(
                    Bill.session_id == uuid.UUID(session_id), Bill.is_voided.is_(False)
                )
            )
        ).scalars().all()
        assert len(bills) == 1


@pytest.mark.asyncio
async def test_server_recomputes_mixed_gst_and_rejects_price_or_discount_tampering(
    client: AsyncClient, seeded_tenants: dict[str, dict[str, str]]
) -> None:
    rid = seeded_tenants["a"]["restaurant_id"]
    cashier_tok, _ = await login_staff(
        client, restaurant_id=rid, username="cashier", pin="5555"
    )
    waiter_tok, _ = await login_staff(
        client, restaurant_id=rid, username="waiter", pin="3333"
    )

    menu = (
        await client.get("/api/v1/menu", headers={"Authorization": f"Bearer {cashier_tok}"})
    ).json()
    by_name = {i["name"]: i for i in menu["items"]}
    paneer = by_name["Charcoal Paneer Tikka"]  # 280 @ 5% GST
    espresso = by_name["Artisan Espresso Tonic"]  # 220 @ 18% GST

    # 1. Price tampering rejected (422)
    tampered_price = await client.post(
        "/api/v1/bills",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "order_type": "directCounter",
            "items": [{"menuItemId": paneer["id"], "qty": 1, "unitPrice": 1.0}],
            "payment_mode": "cash",
        },
        headers={"Authorization": f"Bearer {cashier_tok}"},
    )
    assert tampered_price.status_code == 422

    # 2. Grand total tampering rejected (422)
    tampered_total = await client.post(
        "/api/v1/bills",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "order_type": "directCounter",
            "items": [{"menuItemId": paneer["id"], "qty": 1}],
            "grand_total": 10.0,
            "payment_mode": "cash",
        },
        headers={"Authorization": f"Bearer {cashier_tok}"},
    )
    assert tampered_total.status_code == 422

    # 3. Cashier (max 10%) tries 25% discount -> 403
    over_discount = await client.post(
        "/api/v1/bills",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "order_type": "directCounter",
            "items": [{"menuItemId": paneer["id"], "qty": 1}],
            "discount_type": "percent",
            "discount_value": 25,
            "payment_mode": "cash",
        },
        headers={"Authorization": f"Bearer {cashier_tok}"},
    )
    assert over_discount.status_code == 403

    # 4. Waiter has no billing permission -> 403
    waiter_bill = await client.post(
        "/api/v1/bills",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "order_type": "directCounter",
            "items": [{"menuItemId": paneer["id"], "qty": 1}],
            "payment_mode": "cash",
        },
        headers={"Authorization": f"Bearer {waiter_tok}"},
    )
    assert waiter_bill.status_code == 403

    # 5. Valid mixed-GST bill with 10% cashier discount (omitting client totals)
    # Subtotal = 280 + 220 = 500; 10% discount = 50 -> taxable = 450
    # 5% item taxable = 280*0.9 = 252 -> tax = 12.60
    # 18% item taxable = 220*0.9 = 198 -> tax = 35.64
    # Total tax = 48.24 -> CGST = 24.12, SGST = 24.12 -> Grand Total = 498.24
    idem = str(uuid.uuid4())
    valid = await client.post(
        "/api/v1/bills",
        json={
            "idempotency_key": idem,
            "order_type": "directCounter",
            "items": [
                {"menuItemId": paneer["id"], "qty": 1},
                {"menuItemId": espresso["id"], "qty": 1},
            ],
            "gst_enabled": True,
            "discount_type": "percent",
            "discount_value": 10,
            "payment_mode": "split",
            "split_cash": 200.0,
            "split_upi": 298.24,
            "split_card": 0.0,
        },
        headers={"Authorization": f"Bearer {cashier_tok}"},
    )
    assert valid.status_code == 201, valid.text
    bill = valid.json()
    assert bill["subtotal"] == 500.0
    assert bill["discount_amount"] == 50.0
    assert bill["cgst_amount"] == 24.12
    assert bill["sgst_amount"] == 24.12
    assert bill["total_tax"] == 48.24
    assert bill["grand_total"] == 498.24
    assert bill["bill_number"].startswith("PG-")

    # 6. Idempotent replay returns same bill without incrementing sequence
    replay = await client.post(
        "/api/v1/bills",
        json={
            "idempotency_key": idem,
            "order_type": "directCounter",
            "items": [
                {"menuItemId": paneer["id"], "qty": 1},
                {"menuItemId": espresso["id"], "qty": 1},
            ],
            "gst_enabled": True,
            "discount_type": "percent",
            "discount_value": 10,
            "payment_mode": "split",
            "split_cash": 200.0,
            "split_upi": 298.24,
            "split_card": 0.0,
        },
        headers={"Authorization": f"Bearer {cashier_tok}"},
    )
    assert replay.status_code == 200
    assert replay.json()["id"] == bill["id"]
    assert replay.json()["bill_number"] == bill["bill_number"]
