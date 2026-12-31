from __future__ import annotations

import asyncio
import json
import socket
import uuid
from typing import Any

import pytest
import uvicorn
import websockets
from httpx import AsyncClient

from app.core.rate_limit import rate_limiter
from tests.conftest import login_staff


@pytest.mark.asyncio
async def test_menu_item_route_parity_and_permissions(
    client: AsyncClient, seeded_tenants: dict[str, dict[str, Any]]
) -> None:
    rid = seeded_tenants["a"]["restaurant_id"]
    admin_tok, _ = await login_staff(
        client, restaurant_id=rid, username="admin", pin="1234", device_id="menu-admin"
    )
    waiter_tok, _ = await login_staff(
        client, restaurant_id=rid, username="waiter", pin="3333", device_id="menu-waiter"
    )
    admin_headers = {"Authorization": f"Bearer {admin_tok}"}
    waiter_headers = {"Authorization": f"Bearer {waiter_tok}"}

    menu_res = await client.get("/api/v1/menu", headers=admin_headers)
    assert menu_res.status_code == 200
    cat_id = menu_res.json()["categories"][0]["id"]

    # Waiter cannot add menu items
    denied = await client.post(
        "/api/v1/menu/items",
        json={"category_id": cat_id, "name": "Unauthorized Dish", "price": 99},
        headers=waiter_headers,
    )
    assert denied.status_code == 403

    # Backward-compatible /menu/items alias with explicit client UUID
    alias_id = str(uuid.uuid4())
    created_alias = await client.post(
        "/api/v1/menu/items",
        json={
            "id": alias_id,
            "category_id": cat_id,
            "name": "Alias Masala Fries",
            "price": 140,
            "gst_percent": 5.0,
            "dietary_type": "veg",
        },
        headers=admin_headers,
    )
    assert created_alias.status_code == 200
    assert created_alias.json()["id"] == alias_id
    assert created_alias.json()["name"] == "Alias Masala Fries"

    updated_alias = await client.put(
        f"/api/v1/menu/items/{alias_id}",
        json={
            "category_id": cat_id,
            "name": "Alias Truffle Fries",
            "price": 185,
            "gst_percent": 5.0,
            "dietary_type": "veg",
        },
        headers=admin_headers,
    )
    assert updated_alias.status_code == 200
    assert updated_alias.json()["name"] == "Alias Truffle Fries"
    assert float(updated_alias.json()["price"]) == 185.0

    deleted_alias = await client.delete(
        f"/api/v1/menu/items/{alias_id}", headers=admin_headers
    )
    assert deleted_alias.status_code == 200
    assert deleted_alias.json()["deleted_id"] == alias_id

    # Canonical /api/v1/menu routes still work identically
    canon_id = str(uuid.uuid4())
    created_canon = await client.post(
        "/api/v1/menu",
        json={
            "id": canon_id,
            "category_id": cat_id,
            "name": "Canonical Dal Tadka",
            "price": 260,
        },
        headers=admin_headers,
    )
    assert created_canon.status_code == 200
    assert created_canon.json()["id"] == canon_id

    updated_canon = await client.put(
        f"/api/v1/menu/{canon_id}",
        json={
            "category_id": cat_id,
            "name": "Canonical Smoked Dal",
            "price": 290,
        },
        headers=admin_headers,
    )
    assert updated_canon.status_code == 200
    assert updated_canon.json()["name"] == "Canonical Smoked Dal"

    deleted_canon = await client.delete(f"/api/v1/menu/{canon_id}", headers=admin_headers)
    assert deleted_canon.status_code == 200
    assert deleted_canon.json()["deleted_id"] == canon_id


@pytest.mark.asyncio
async def test_account_create_with_client_uuid_and_strict_put_404(
    client: AsyncClient, seeded_tenants: dict[str, dict[str, Any]]
) -> None:
    rid = seeded_tenants["a"]["restaurant_id"]
    admin_tok, _ = await login_staff(
        client, restaurant_id=rid, username="admin", pin="1234", device_id="acct-admin"
    )
    headers = {"Authorization": f"Bearer {admin_tok}"}

    unknown_id = str(uuid.uuid4())
    put_missing = await client.put(
        f"/api/v1/accounts/{unknown_id}",
        json={
            "username": "ghost.user",
            "display_name": "Ghost User",
            "role": "waiter",
            "pin": "7777",
            "password": "password123",
        },
        headers=headers,
    )
    assert put_missing.status_code == 404

    client_uid = str(uuid.uuid4())
    post_create = await client.post(
        "/api/v1/accounts",
        json={
            "id": client_uid,
            "username": "waiter.neha",
            "display_name": "Neha Kapoor",
            "role": "waiter",
            "pin": "7788",
            "password": "password123",
        },
        headers=headers,
    )
    assert post_create.status_code == 200
    assert post_create.json()["id"] == client_uid
    assert post_create.json()["username"] == "waiter.neha"

    # Re-posting the same id updates cleanly instead of conflicting
    post_update = await client.post(
        "/api/v1/accounts",
        json={
            "id": client_uid,
            "username": "waiter.neha",
            "display_name": "Neha K",
            "role": "waiter",
        },
        headers=headers,
    )
    assert post_update.status_code == 200
    assert post_update.json()["display_name"] == "Neha K"


@pytest.mark.asyncio
async def test_expense_put_and_same_id_upsert(
    client: AsyncClient, seeded_tenants: dict[str, dict[str, Any]]
) -> None:
    rid = seeded_tenants["a"]["restaurant_id"]
    admin_tok, _ = await login_staff(
        client, restaurant_id=rid, username="admin", pin="1234", device_id="exp-admin"
    )
    headers = {"Authorization": f"Bearer {admin_tok}"}

    exp_id = str(uuid.uuid4())
    create_res = await client.post(
        "/api/v1/expenses",
        json={
            "id": exp_id,
            "idempotency_key": str(uuid.uuid4()),
            "title": "Fresh Paneer Delivery",
            "category": "Ingredients",
            "amount": 1200.0,
            "payment_mode": "cash",
            "notes": "Morning vendor",
        },
        headers=headers,
    )
    assert create_res.status_code == 201
    assert create_res.json()["id"] == exp_id

    # Updating via POST with same ID + new idempotency_key updates without 500 UniqueViolationError
    upsert_res = await client.post(
        "/api/v1/expenses",
        json={
            "id": exp_id,
            "idempotency_key": str(uuid.uuid4()),
            "title": "Fresh Paneer Delivery Revised",
            "category": "Ingredients",
            "amount": 1350.0,
            "payment_mode": "upi",
            "notes": "Corrected bill",
        },
        headers=headers,
    )
    assert upsert_res.status_code == 200
    assert upsert_res.json()["title"] == "Fresh Paneer Delivery Revised"
    assert float(upsert_res.json()["amount"]) == 1350.0
    assert upsert_res.json()["payment_mode"] == "upi"

    # Explicit PUT update
    put_res = await client.put(
        f"/api/v1/expenses/{exp_id}",
        json={
            "title": "Fresh Paneer Final",
            "category": "Kitchen Supplies",
            "amount": 1400.0,
            "payment_mode": "card",
            "notes": "Settled by card",
        },
        headers=headers,
    )
    assert put_res.status_code == 200
    assert put_res.json()["title"] == "Fresh Paneer Final"
    assert float(put_res.json()["amount"]) == 1400.0

    # Unknown PUT returns 404
    missing_put = await client.put(
        f"/api/v1/expenses/{uuid.uuid4()}",
        json={
            "title": "Missing",
            "category": "General",
            "amount": 100.0,
            "payment_mode": "cash",
        },
        headers=headers,
    )
    assert missing_put.status_code == 404


@pytest.mark.asyncio
async def test_mark_table_bill_printed_and_reopen_on_staff_kot(
    client: AsyncClient, seeded_tenants: dict[str, dict[str, Any]]
) -> None:
    rid = seeded_tenants["a"]["restaurant_id"]
    slug = seeded_tenants["a"]["slug"]
    waiter_tok, _ = await login_staff(
        client, restaurant_id=rid, username="waiter", pin="3333", device_id="bill-waiter"
    )
    cashier_tok, _ = await login_staff(
        client, restaurant_id=rid, username="cashier", pin="5555", device_id="bill-cashier"
    )
    kitchen_tok, _ = await login_staff(
        client, restaurant_id=rid, username="kitchen", pin="4444", device_id="bill-kitchen"
    )
    waiter_headers = {"Authorization": f"Bearer {waiter_tok}"}
    cashier_headers = {"Authorization": f"Bearer {cashier_tok}"}
    kitchen_headers = {"Authorization": f"Bearer {kitchen_tok}"}

    tables = (await client.get("/api/v1/tables", headers=waiter_headers)).json()
    menu = (await client.get("/api/v1/menu", headers=waiter_headers)).json()
    table = tables[0]
    table_id = table["id"]
    table_code = table["code"]
    item_id = menu["items"][0]["id"]

    # Calling mark-bill-printed on a free table returns 409
    no_sess = await client.post(
        f"/api/v1/tables/{table_id}/mark-bill-printed", headers=waiter_headers
    )
    assert no_sess.status_code == 409

    opened = await client.post(
        f"/api/v1/tables/{table_id}/open",
        json={"guest_count": 3},
        headers=waiter_headers,
    )
    assert opened.status_code == 200
    sess = opened.json()["session"]
    session_id = sess["session_id"]
    table_pin = sess["table_pin"]

    # Guest joins the table session
    join_res = await client.post(
        f"/api/v1/public/r/{slug}/t/{table_code}/join",
        json={"pin": table_pin, "sig": table["qr_sig"]},
    )
    assert join_res.status_code == 200

    # Kitchen is forbidden from marking bill printed
    kitchen_denied = await client.post(
        f"/api/v1/tables/{table_id}/mark-bill-printed", headers=kitchen_headers
    )
    assert kitchen_denied.status_code == 403

    # Waiter or Cashier can mark bill printed without needing canManageTables
    printed = await client.post(
        f"/api/v1/tables/{table_id}/mark-bill-printed", headers=cashier_headers
    )
    assert printed.status_code == 200
    assert printed.json()["table"]["status"] == "billPrinted"
    assert printed.json()["session"]["status"] == "billing"

    # Guest self-order is blocked while session status == "billing"
    guest_blocked = await client.post(
        f"/api/v1/public/sessions/{session_id}/orders",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "items": [{"menu_item_id": item_id, "qty": 1}],
        },
    )
    assert guest_blocked.status_code == 409

    # Staff Waiter can still fire another KOT, automatically reopening table & session
    reopen_kot = await client.post(
        "/api/v1/kots",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "session_id": session_id,
            "items": [{"menu_item_id": item_id, "qty": 1}],
        },
        headers=waiter_headers,
    )
    assert reopen_kot.status_code == 201

    refreshed_sess = (
        await client.get(f"/api/v1/sessions/{session_id}", headers=waiter_headers)
    ).json()
    assert refreshed_sess["status"] == "open"
    refreshed_tables = (await client.get("/api/v1/tables", headers=waiter_headers)).json()
    updated_table = next(t for t in refreshed_tables if t["id"] == table_id)
    assert updated_table["status"] == "activeSession"

    # Now guest can order again
    guest_ok = await client.post(
        f"/api/v1/public/sessions/{session_id}/orders",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "items": [{"menu_item_id": item_id, "qty": 1}],
        },
    )
    assert guest_ok.status_code == 201


@pytest.mark.asyncio
async def test_single_kot_item_void_permissions_and_status_recalculation(
    client: AsyncClient, seeded_tenants: dict[str, dict[str, Any]]
) -> None:
    rid = seeded_tenants["a"]["restaurant_id"]
    manager_tok, _ = await login_staff(
        client, restaurant_id=rid, username="manager", pin="2222", device_id="void-mgr"
    )
    kitchen_tok, _ = await login_staff(
        client, restaurant_id=rid, username="kitchen", pin="4444", device_id="void-kit"
    )
    mgr_headers = {"Authorization": f"Bearer {manager_tok}"}
    kit_headers = {"Authorization": f"Bearer {kitchen_tok}"}

    tables = (await client.get("/api/v1/tables", headers=mgr_headers)).json()
    menu = (await client.get("/api/v1/menu", headers=mgr_headers)).json()
    table_id = tables[1]["id"]
    item_a = menu["items"][0]["id"]
    item_b = menu["items"][1]["id"]

    session_id = (
        await client.post(
            f"/api/v1/tables/{table_id}/open",
            json={"guest_count": 2},
            headers=mgr_headers,
        )
    ).json()["session"]["session_id"]

    kot_res = await client.post(
        "/api/v1/kots",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "session_id": session_id,
            "items": [
                {"menu_item_id": item_a, "qty": 1},
                {"menu_item_id": item_b, "qty": 2},
            ],
        },
        headers=mgr_headers,
    )
    assert kot_res.status_code == 201
    kot_id = kot_res.json()["id"]

    # Mark item 1 served, leaving item 0 newOrder
    served_1 = await client.post(
        f"/api/v1/kots/{kot_id}/items/1/serve", headers=mgr_headers
    )
    assert served_1.status_code == 200
    assert served_1.json()["status"] == "newOrder"

    # Kitchen lacks canVoidItem
    kit_void = await client.post(
        f"/api/v1/kots/{kot_id}/items/0/void",
        json={"reason": "Customer changed mind"},
        headers=kit_headers,
    )
    assert kit_void.status_code == 403

    # Manager voids unserved item 0 -> remaining item 1 is served, so KOT advances to served
    void_0 = await client.post(
        f"/api/v1/kots/{kot_id}/items/0/void",
        json={"reason": "Out of stock"},
        headers=mgr_headers,
    )
    assert void_0.status_code == 200
    body_0 = void_0.json()
    assert body_0["items"][0]["isVoided"] is True
    assert body_0["items"][0]["voidReason"] == "Out of stock"
    assert body_0["status"] == "served"
    assert body_0["served_at"] is not None

    # Double-voiding same item returns 409
    dup_void = await client.post(
        f"/api/v1/kots/{kot_id}/items/0/void",
        json={"reason": "Duplicate"},
        headers=mgr_headers,
    )
    assert dup_void.status_code == 409

    # Voiding the last active item sets the entire KOT status to voided
    void_1 = await client.post(
        f"/api/v1/kots/{kot_id}/items/1/void",
        json={"reason": "Table cancelled dish"},
        headers=mgr_headers,
    )
    assert void_1.status_code == 200
    assert void_1.json()["status"] == "voided"


@pytest.mark.asyncio
async def test_custom_items_allowed_for_cashier_and_manager_blocked_for_waiter_and_guest(
    client: AsyncClient, seeded_tenants: dict[str, dict[str, Any]]
) -> None:
    rid = seeded_tenants["a"]["restaurant_id"]
    slug = seeded_tenants["a"]["slug"]
    cashier_tok, _ = await login_staff(
        client, restaurant_id=rid, username="cashier", pin="5555", device_id="cust-cash"
    )
    manager_tok, _ = await login_staff(
        client, restaurant_id=rid, username="manager", pin="2222", device_id="cust-mgr"
    )
    waiter_tok, _ = await login_staff(
        client, restaurant_id=rid, username="waiter", pin="3333", device_id="cust-wait"
    )
    cashier_headers = {"Authorization": f"Bearer {cashier_tok}"}
    mgr_headers = {"Authorization": f"Bearer {manager_tok}"}
    waiter_headers = {"Authorization": f"Bearer {waiter_tok}"}

    # Cashier can create direct bill with custom item
    bill_res = await client.post(
        "/api/v1/bills",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "order_type": "directCounter",
            "items": [
                {
                    "menu_item_id": "custom-packaging-fee",
                    "name": "Special Catering Tray",
                    "qty": 2,
                    "unit_price": 150.0,
                    "gst_percent": 5.0,
                }
            ],
            "payment_mode": "upi",
        },
        headers=cashier_headers,
    )
    assert bill_res.status_code == 201
    assert bill_res.json()["items"][0]["name"] == "Special Catering Tray"
    assert float(bill_res.json()["grand_total"]) == 315.0

    # Open a table for KOT custom-item test
    tables = (await client.get("/api/v1/tables", headers=mgr_headers)).json()
    table = tables[3]
    opened = await client.post(
        f"/api/v1/tables/{table['id']}/open",
        json={"guest_count": 2},
        headers=mgr_headers,
    )
    session_id = opened.json()["session"]["session_id"]
    table_pin = opened.json()["session"]["table_pin"]

    # Manager can create KOT with custom item
    mgr_kot = await client.post(
        "/api/v1/kots",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "session_id": session_id,
            "items": [
                {
                    "menu_item_id": "custom-offmenu",
                    "name": "Off-Menu Chef Platter",
                    "qty": 1,
                    "unit_price": 500.0,
                    "gst_percent": 5.0,
                }
            ],
        },
        headers=mgr_headers,
    )
    assert mgr_kot.status_code == 201
    assert mgr_kot.json()["items"][0]["name"] == "Off-Menu Chef Platter"

    # Waiter without canMakeDirectBill cannot invent custom items
    waiter_kot = await client.post(
        "/api/v1/kots",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "session_id": session_id,
            "items": [
                {
                    "menu_item_id": "custom-waiter-try",
                    "name": "Freebie Special",
                    "qty": 1,
                    "unit_price": 0.0,
                    "gst_percent": 5.0,
                }
            ],
        },
        headers=waiter_headers,
    )
    assert waiter_kot.status_code == 400

    # Public guest cannot inject custom items
    join_res = await client.post(
        f"/api/v1/public/r/{slug}/t/{table['code']}/join",
        json={"pin": table_pin, "sig": table["qr_sig"]},
    )
    assert join_res.status_code == 200
    guest_kot = await client.post(
        f"/api/v1/public/sessions/{session_id}/orders",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "items": [
                {
                    "menu_item_id": "custom-hacked",
                    "name": "Hacked ₹1 Biryani",
                    "qty": 1,
                    "unit_price": 1.0,
                    "gst_percent": 5.0,
                }
            ],
        },
    )
    assert guest_kot.status_code == 400


@pytest.mark.asyncio
async def test_public_qr_scan_notifies_non_kitchen_staff_with_cooldown_and_no_auto_open(
    app_instance: Any,
    client: AsyncClient,
    seeded_tenants: dict[str, dict[str, Any]],
) -> None:
    rid = seeded_tenants["a"]["restaurant_id"]
    slug = seeded_tenants["a"]["slug"]
    waiter_tok, _ = await login_staff(
        client, restaurant_id=rid, username="waiter", pin="3333", device_id="qr-scan-waiter"
    )
    kitchen_tok, _ = await login_staff(
        client, restaurant_id=rid, username="kitchen", pin="4444", device_id="qr-scan-kitchen"
    )
    waiter_headers = {"Authorization": f"Bearer {waiter_tok}"}

    tables = (await client.get("/api/v1/tables", headers=waiter_headers)).json()
    target_table = next(t for t in tables if t["status"] == "free")
    table_id = target_table["id"]
    table_code = target_table["code"]
    qr_sig = target_table["qr_sig"]

    menu = (await client.get("/api/v1/menu", headers=waiter_headers)).json()
    item_id = menu["items"][0]["id"]

    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        port = int(s.getsockname()[1])

    config = uvicorn.Config(
        app_instance,
        host="127.0.0.1",
        port=port,
        log_level="warning",
    )
    server = uvicorn.Server(config)
    serve_task = asyncio.create_task(server.serve())
    for _ in range(100):
        if server.started:
            break
        await asyncio.sleep(0.05)
    assert server.started

    try:
        async with (
            websockets.connect(
                f"ws://127.0.0.1:{port}/ws",
                additional_headers={"Authorization": f"Bearer {waiter_tok}"},
            ) as waiter_ws,
            websockets.connect(
                f"ws://127.0.0.1:{port}/ws",
                additional_headers={"Authorization": f"Bearer {kitchen_tok}"},
            ) as kitchen_ws,
            websockets.connect(
                f"ws://127.0.0.1:{port}/ws/public?slug={slug}&table_code={table_code}&sig={qr_sig}",
            ) as guest_ws,
        ):
            assert json.loads(await asyncio.wait_for(waiter_ws.recv(), timeout=3.0))["type"] == "REGISTERED"
            assert json.loads(await asyncio.wait_for(kitchen_ws.recv(), timeout=3.0))["type"] == "REGISTERED"
            assert json.loads(await asyncio.wait_for(guest_ws.recv(), timeout=3.0))["type"] == "REGISTERED"

            # 1. Guest scans QR of a vacant table -> menu loads in free state; table does NOT auto-open
            scan_res = await client.get(
                f"/api/v1/public/r/{slug}/t/{table_code}?sig={qr_sig}"
            )
            assert scan_res.status_code == 200
            scan_body = scan_res.json()
            assert scan_body["table_state"] == "free"
            assert scan_body["joined"] is False
            assert "table_pin" not in scan_body

            tables_after = (await client.get("/api/v1/tables", headers=waiter_headers)).json()
            assert next(t for t in tables_after if t["id"] == table_id)["status"] == "free"

            # Non-kitchen waiter receives ephemeral TABLE_QR_SCANNED WS notification
            ws_msg = json.loads(await asyncio.wait_for(waiter_ws.recv(), timeout=3.0))
            assert ws_msg["type"] == "TABLE_QR_SCANNED"
            assert ws_msg["event_seq"] is None
            assert ws_msg["payload"]["table_id"] == table_id
            assert ws_msg["payload"]["table_code"] == table_code
            assert ws_msg["payload"]["table_state"] == "free"

            # Kitchen and Guest WS must NOT receive TABLE_QR_SCANNED
            with pytest.raises(TimeoutError):
                await asyncio.wait_for(kitchen_ws.recv(), timeout=0.2)
            with pytest.raises(TimeoutError):
                await asyncio.wait_for(guest_ws.recv(), timeout=0.2)

            # 2. Refresh param and immediate repeat scan hit cooldown (no duplicate alert spam)
            refresh_res = await client.get(
                f"/api/v1/public/r/{slug}/t/{table_code}?sig={qr_sig}&refresh=1"
            )
            assert refresh_res.status_code == 200
            repeat_res = await client.get(
                f"/api/v1/public/r/{slug}/t/{table_code}?sig={qr_sig}"
            )
            assert repeat_res.status_code == 200
            with pytest.raises(TimeoutError):
                await asyncio.wait_for(waiter_ws.recv(), timeout=0.2)

            # 3. Once staff opens the table, subsequent QR scans (even with cooldown reset) do NOT alert
            rate_limiter.reset_memory()
            opened = await client.post(
                f"/api/v1/tables/{table_id}/open",
                json={"guest_count": 2},
                headers=waiter_headers,
            )
            assert opened.status_code == 200
            session_id = opened.json()["session"]["session_id"]

            occupied_scan = await client.get(
                f"/api/v1/public/r/{slug}/t/{table_code}?sig={qr_sig}"
            )
            assert occupied_scan.status_code == 200
            assert occupied_scan.json()["table_state"] == "open"

            # Drain waiter events from /open and confirm no TABLE_QR_SCANNED was emitted for occupied scan
            waiter_types: list[str] = []
            while True:
                try:
                    ev = json.loads(await asyncio.wait_for(waiter_ws.recv(), timeout=0.25))
                    waiter_types.append(ev["type"])
                except TimeoutError:
                    break
            assert "TABLE_QR_SCANNED" not in waiter_types

            # 4. Fire a KOT -> Kitchen's very next WS message is KOT_CREATED (confirming zero missed/leaked QR frames)
            kot_res = await client.post(
                "/api/v1/kots",
                json={
                    "idempotency_key": str(uuid.uuid4()),
                    "session_id": session_id,
                    "items": [{"menu_item_id": item_id, "qty": 1}],
                },
                headers=waiter_headers,
            )
            assert kot_res.status_code == 201
            kitchen_types: list[str] = []
            while True:
                try:
                    ev = json.loads(await asyncio.wait_for(kitchen_ws.recv(), timeout=0.35))
                    kitchen_types.append(ev["type"])
                except TimeoutError:
                    break
            assert "TABLE_QR_SCANNED" not in kitchen_types
            assert "KOT_CREATED" in kitchen_types
    finally:
        server.should_exit = True
        await serve_task
