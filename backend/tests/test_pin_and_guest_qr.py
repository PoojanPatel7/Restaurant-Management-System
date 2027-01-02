from __future__ import annotations

import asyncio
import json
import socket
import uuid

import pytest
import uvicorn
import websockets
from httpx import ASGITransport, AsyncClient

from app.core.security import WEAK_TABLE_PINS
from tests.conftest import login_staff


@pytest.mark.asyncio
async def test_guest_qr_browse_first_pin_unlock_direct_kds_and_settlement_revocation(
    client: AsyncClient, seeded_tenants: dict[str, dict[str, str]]
) -> None:
    rid = seeded_tenants["a"]["restaurant_id"]
    slug = seeded_tenants["a"]["slug"]
    waiter_tok, _ = await login_staff(client, restaurant_id=rid, username="waiter", pin="3333")
    cashier_tok, _ = await login_staff(
        client, restaurant_id=rid, username="cashier", pin="5555"
    )

    tables = (
        await client.get("/api/v1/tables", headers={"Authorization": f"Bearer {waiter_tok}"})
    ).json()
    t01 = next(t for t in tables if t["code"] == "T01")
    sig = t01["qr_sig"]
    assert f"/r/{slug}/t/T01?sig={sig}" in t01["qr_url"]

    # 1. Invalid QR signature blocked (403)
    bad_sig = await client.get(f"/api/v1/public/r/{slug}/t/T01?sig=tampered")
    assert bad_sig.status_code == 403

    # 2. Browse-first works immediately when table is free, exposes NO PIN
    browse = await client.get(f"/api/v1/public/r/{slug}/t/T01?sig={sig}")
    assert browse.status_code == 200
    b_data = browse.json()
    assert b_data["table_state"] == "free"
    assert b_data["joined"] is False
    assert len(b_data["items"]) >= 3
    assert "table_pin" not in b_data

    # Joining while table is free -> 409
    join_free = await client.post(
        f"/api/v1/public/tables/{t01['id']}/join",
        json={"pin": "4829"},
    )
    assert join_free.status_code == 409

    # 3. Waiter opens table -> generates non-trivial 4-digit PIN
    opened = await client.post(
        f"/api/v1/tables/{t01['id']}/open",
        json={"guest_count": 4},
        headers={"Authorization": f"Bearer {waiter_tok}"},
    )
    assert opened.status_code == 200
    sess = opened.json()["session"]
    session_id = sess["session_id"]
    pin1 = sess["table_pin"]
    assert len(pin1) == 4 and pin1.isdigit()
    assert pin1 not in WEAK_TABLE_PINS

    # Rotate PIN 5 times -> never repeats immediately or hits weak PIN
    prev_pin = pin1
    for _ in range(5):
        rot = await client.post(
            f"/api/v1/tables/{t01['id']}/rotate-pin",
            json={"disconnect_existing_guests": False},
            headers={"Authorization": f"Bearer {waiter_tok}"},
        )
        assert rot.status_code == 200
        next_pin = rot.json()["table_pin"]
        assert next_pin != prev_pin
        assert next_pin not in WEAK_TABLE_PINS
        prev_pin = next_pin

    # 4. Guest unlocks with PIN -> sets HttpOnly; Secure; SameSite=Lax cookie, creates 0 orders
    join_ok = await client.post(
        f"/api/v1/public/tables/{t01['id']}/join",
        json={"pin": prev_pin},
    )
    assert join_ok.status_code == 200
    set_cookie_hdr = join_ok.headers.get("set-cookie", "")
    assert "HttpOnly" in set_cookie_hdr
    assert "Secure" in set_cookie_hdr
    assert "SameSite=lax" in set_cookie_hdr or "SameSite=Lax" in set_cookie_hdr

    kots_before = (
        await client.get("/api/v1/kots", headers={"Authorization": f"Bearer {waiter_tok}"})
    ).json()
    assert all(k["session_id"] != session_id for k in kots_before)

    # 5. Guest confirms order -> Direct-to-KDS (under ₹3000 threshold) with idempotency
    paneer = next(i for i in b_data["items"] if "Paneer" in i["name"])
    order_idem = str(uuid.uuid4())
    ord_resp = await client.post(
        f"/api/v1/public/sessions/{session_id}/orders",
        json={
            "idempotency_key": order_idem,
            "items": [{"menuItemId": paneer["id"], "qty": 1}],
            "note": "Less spicy",
        },
    )
    assert ord_resp.status_code == 201
    assert ord_resp.json()["status"] == "sent_to_kitchen"
    assert ord_resp.json()["kot"]["source"] == "customerSelfOrder"

    # Replay same idempotency_key -> 200, same KOT
    ord_replay = await client.post(
        f"/api/v1/public/sessions/{session_id}/orders",
        json={
            "idempotency_key": order_idem,
            "items": [{"menuItemId": paneer["id"], "qty": 1}],
        },
    )
    assert ord_replay.status_code == 200
    assert ord_replay.json()["kot"]["id"] == ord_resp.json()["kot"]["id"]

    # 6. High-ticket guest order (> ₹3000) routes to pending_qr_orders for waiter approval
    butter_chicken = next(i for i in b_data["items"] if "Butter Chicken" in i["name"])
    high_resp = await client.post(
        f"/api/v1/public/sessions/{session_id}/orders",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "items": [{"menuItemId": butter_chicken["id"], "qty": 8}],
        },
    )
    assert high_resp.status_code == 202
    assert high_resp.json()["status"] == "pending_waiter_approval"
    pending_id = high_resp.json()["pending_order"]["id"]

    # Waiter approves high-ticket order -> creates KOT
    approve_resp = await client.post(
        f"/api/v1/pending-qr-orders/{pending_id}/approve",
        headers={"Authorization": f"Bearer {waiter_tok}"},
    )
    assert approve_resp.status_code == 200
    assert approve_resp.json()["kot"]["kot_number"].startswith("KOT-")

    # 7. Settling the bill atomically revokes guest cookie & frees table
    settle_resp = await client.post(
        "/api/v1/bills",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "order_type": "table",
            "session_id": session_id,
            "payment_mode": "upi",
        },
        headers={"Authorization": f"Bearer {cashier_tok}"},
    )
    assert settle_resp.status_code == 201

    after_status = await client.get(f"/api/v1/public/sessions/{session_id}")
    assert after_status.status_code == 401

    after_order = await client.post(
        f"/api/v1/public/sessions/{session_id}/orders",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "items": [{"menuItemId": paneer["id"], "qty": 1}],
        },
    )
    assert after_order.status_code == 401


@pytest.mark.asyncio
async def test_pin_bruteforce_ip_rate_limit_and_8_attempt_auto_rotation(
    app_instance: object,
    client: AsyncClient,
    seeded_tenants: dict[str, dict[str, str]],
) -> None:
    rid = seeded_tenants["a"]["restaurant_id"]
    slug = seeded_tenants["a"]["slug"]
    waiter_tok, _ = await login_staff(client, restaurant_id=rid, username="waiter", pin="3333")
    tables = (
        await client.get("/api/v1/tables", headers={"Authorization": f"Bearer {waiter_tok}"})
    ).json()
    t02 = next(t for t in tables if t["code"] == "T02")
    sig = t02["qr_sig"]

    opened = await client.post(
        f"/api/v1/tables/{t02['id']}/open",
        json={"guest_count": 2},
        headers={"Authorization": f"Bearer {waiter_tok}"},
    )
    assert opened.status_code == 200
    orig_pin = opened.json()["session"]["table_pin"]
    session_id = opened.json()["session"]["session_id"]

    # First, legitimate diner joins with orig_pin on their own client
    transport = ASGITransport(app=app_instance)  # type: ignore[arg-type]
    async with AsyncClient(transport=transport, base_url="https://testserver") as leg_guest:
        r_leg = await leg_guest.post(
            f"/api/v1/public/r/{slug}/t/T02/join?sig={sig}",
            json={"pin": orig_pin},
            headers={"X-Forwarded-For": "203.0.113.10"},
        )
        assert r_leg.status_code == 200

        # Attacker IP 1: 5 failed tries -> 6th gets 429
        wrong_pin = "9091" if orig_pin != "9091" else "9092"
        for _ in range(5):
            r_bad = await client.post(
                f"/api/v1/public/r/{slug}/t/T02/join?sig={sig}",
                json={"pin": wrong_pin},
                headers={"X-Forwarded-For": "198.51.100.1"},
            )
            assert r_bad.status_code == 401

        r_429 = await client.post(
            f"/api/v1/public/r/{slug}/t/T02/join?sig={sig}",
            json={"pin": wrong_pin},
            headers={"X-Forwarded-For": "198.51.100.1"},
        )
        assert r_429.status_code == 429
        assert "Retry-After" in r_429.headers

        # Distributed attacker IP 2: 3 more failed tries -> total 8 triggers auto-rotation!
        for idx in range(3):
            r_bad2 = await client.post(
                f"/api/v1/public/r/{slug}/t/T02/join?sig={sig}",
                json={"pin": wrong_pin},
                headers={"X-Forwarded-For": "198.51.100.2"},
            )
            assert r_bad2.status_code == 401
            if idx == 2:
                assert "rotated" in r_bad2.json()["error"].lower()

        # Verify session PIN rotated in backend
        sess_after = (
            await client.get(
                f"/api/v1/sessions/{session_id}",
                headers={"Authorization": f"Bearer {waiter_tok}"},
            )
        ).json()
        assert sess_after["pin_version"] == 2
        assert sess_after["table_pin"] != orig_pin
        assert sess_after["pin_failed_attempts"] == 0

        # Old PIN rejected from fresh IP, new PIN works
        r_old_pin = await client.post(
            f"/api/v1/public/r/{slug}/t/T02/join?sig={sig}",
            json={"pin": orig_pin},
            headers={"X-Forwarded-For": "198.51.100.3"},
        )
        assert r_old_pin.status_code == 401

        # Already-joined legitimate guest STILL keeps valid session without being kicked!
        r_leg_check = await leg_guest.get(f"/api/v1/public/sessions/{session_id}")
        assert r_leg_check.status_code == 200


@pytest.mark.asyncio
async def test_order_qr_unjoined_guest_receives_sanitized_kots_and_live_ws_updates(
    app_instance: object,
    client: AsyncClient,
    seeded_tenants: dict[str, dict[str, str]],
) -> None:
    rid = seeded_tenants["a"]["restaurant_id"]
    slug = seeded_tenants["a"]["slug"]
    waiter_tok, _ = await login_staff(
        client, restaurant_id=rid, username="waiter", pin="3333", device_id="waiter-oqr"
    )
    kitchen_tok, _ = await login_staff(
        client, restaurant_id=rid, username="kitchen", pin="4444", device_id="kds-oqr"
    )
    waiter_hdr = {"Authorization": f"Bearer {waiter_tok}"}
    kitchen_hdr = {"Authorization": f"Bearer {kitchen_tok}"}

    tables = (await client.get("/api/v1/tables", headers=waiter_hdr)).json()
    menu = (await client.get("/api/v1/menu", headers=waiter_hdr)).json()
    t03 = next(t for t in tables if t["code"] == "T03")
    sig = t03["qr_sig"]
    item = menu["items"][0]

    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        port = int(s.getsockname()[1])

    class _NoSignalServer(uvicorn.Server):
        def install_signal_handlers(self) -> None:
            return None

    server = _NoSignalServer(
        uvicorn.Config(
            app_instance,  # type: ignore[arg-type]
            host="127.0.0.1",
            port=port,
            log_level="warning",
            lifespan="off",
        )
    )
    serve_task = asyncio.create_task(server.serve())
    for _ in range(100):
        if server.started:
            break
        await asyncio.sleep(0.05)
    assert server.started

    try:
        # Unjoined guest connects to /ws/public with table sig only (no PIN / guest_token)
        ws_url = f"ws://127.0.0.1:{port}/ws/public?slug={slug}&table_code=T03&sig={sig}"
        async with websockets.connect(ws_url) as guest_ws:
            reg = json.loads(await asyncio.wait_for(guest_ws.recv(), timeout=3.0))
            assert reg["type"] == "REGISTERED"
            assert reg["session_id"] is None

            # Waiter opens table & scans customer Order QR -> creates KOT
            opened = await client.post(
                f"/api/v1/tables/{t03['id']}/open",
                json={"guest_count": 2},
                headers=waiter_hdr,
            )
            assert opened.status_code == 200
            session_id = opened.json()["session"]["session_id"]

            tbl_msg = json.loads(await asyncio.wait_for(guest_ws.recv(), timeout=3.0))
            assert tbl_msg["type"] == "TABLE_UPDATED"
            assert tbl_msg["payload"]["table_state"] == "open"

            kot_resp = await client.post(
                "/api/v1/kots",
                json={
                    "idempotency_key": str(uuid.uuid4()),
                    "session_id": session_id,
                    "items": [{"menuItemId": item["id"], "qty": 2}],
                },
                headers=waiter_hdr,
            )
            assert kot_resp.status_code == 201
            kot_id = kot_resp.json()["id"]

            # Unjoined guest receives sanitized KOT_CREATED over /ws/public
            created_msg = json.loads(await asyncio.wait_for(guest_ws.recv(), timeout=3.0))
            assert created_msg["type"] == "KOT_CREATED"
            c_pay = created_msg["payload"]
            assert c_pay["kot_number"] == kot_resp.json()["kot_number"]
            assert c_pay["status"] == "newOrder"
            assert "session_id" not in c_pay
            assert "idempotency_key" not in c_pay
            assert "created_by_user_id" not in c_pay
            assert c_pay["items"][0]["name"] == item["name"]
            assert c_pay["items"][0]["qty"] == 2
            assert c_pay["items"][0]["isDone"] is False
            assert c_pay["items"][0]["isServed"] is False
            assert c_pay["items"][0]["isVoided"] is False

            # Kitchen marks preparing, ready, then served -> guest gets KOT_UPDATED
            r_prep = await client.post(
                f"/api/v1/kots/{kot_id}/status",
                json={"status": "preparing"},
                headers=kitchen_hdr,
            )
            assert r_prep.status_code == 200
            upd1 = json.loads(await asyncio.wait_for(guest_ws.recv(), timeout=3.0))
            assert upd1["type"] == "KOT_UPDATED"
            assert upd1["payload"]["status"] == "preparing"

            r_ready = await client.post(
                f"/api/v1/kots/{kot_id}/items/0/ready",
                headers=kitchen_hdr,
            )
            assert r_ready.status_code == 200
            upd2 = json.loads(await asyncio.wait_for(guest_ws.recv(), timeout=3.0))
            assert upd2["type"] == "KOT_UPDATED"
            assert upd2["payload"]["status"] == "ready"
            assert upd2["payload"]["items"][0]["isDone"] is True

            r_serve = await client.post(
                f"/api/v1/kots/{kot_id}/items/0/serve",
                headers=waiter_hdr,
            )
            assert r_serve.status_code == 200
            upd3 = json.loads(await asyncio.wait_for(guest_ws.recv(), timeout=3.0))
            assert upd3["type"] == "KOT_UPDATED"
            assert upd3["payload"]["status"] == "served"
            assert upd3["payload"]["items"][0]["isServed"] is True

        # Unjoined HTTP GET /api/v1/public/r/{slug}/t/T03 also returns sanitized live kots
        pub_resp = await client.get(f"/api/v1/public/r/{slug}/t/T03?sig={sig}")
        assert pub_resp.status_code == 200
        pub_data = pub_resp.json()
        assert pub_data["joined"] is False
        assert pub_data["session_id"] is None
        assert "table_pin" not in pub_data
        assert len(pub_data["kots"]) == 1
        k_out = pub_data["kots"][0]
        assert k_out["kot_number"] == kot_resp.json()["kot_number"]
        assert k_out["status"] == "served"
        assert "session_id" not in k_out
        assert "idempotency_key" not in k_out
        assert "created_by_user_id" not in k_out
        assert k_out["items"][0]["name"] == item["name"]
        assert k_out["items"][0]["qty"] == 2
        assert k_out["items"][0]["isDone"] is True
        assert k_out["items"][0]["isServed"] is True
        assert k_out["items"][0]["isVoided"] is False
    finally:
        server.should_exit = True
        server.force_exit = True
        try:
            await asyncio.wait_for(serve_task, timeout=5.0)
        except TimeoutError:
            serve_task.cancel()
            await asyncio.gather(serve_task, return_exceptions=True)


@pytest.mark.asyncio
async def test_waiter_approve_pending_qr_and_transfer_broadcasts_all_roles(
    app_instance: object,
    client: AsyncClient,
    seeded_tenants: dict[str, dict[str, str]],
) -> None:
    rid = seeded_tenants["a"]["restaurant_id"]
    slug = seeded_tenants["a"]["slug"]
    owner_tok, _ = await login_staff(
        client, restaurant_id=rid, username="admin", pin="1234", device_id="owner-flow"
    )
    waiter_tok, _ = await login_staff(
        client, restaurant_id=rid, username="waiter", pin="3333", device_id="waiter-flow"
    )
    kitchen_tok, _ = await login_staff(
        client, restaurant_id=rid, username="kitchen", pin="4444", device_id="kds-flow"
    )
    owner_hdr = {"Authorization": f"Bearer {owner_tok}"}
    waiter_hdr = {"Authorization": f"Bearer {waiter_tok}"}

    assert (
        await client.put(
            "/api/v1/config",
            json={"require_waiter_qr_approval": True},
            headers=owner_hdr,
        )
    ).status_code == 200

    tables = (await client.get("/api/v1/tables", headers=waiter_hdr)).json()
    menu = (await client.get("/api/v1/menu", headers=waiter_hdr)).json()
    t04 = next(t for t in tables if t["code"] == "T01")
    t05 = next(t for t in tables if t["code"] == "T02")
    sig04 = t04["qr_sig"]
    item = menu["items"][0]

    open_resp = await client.post(
        f"/api/v1/tables/{t04['id']}/open",
        json={"guest_count": 2},
        headers=waiter_hdr,
    )
    assert open_resp.status_code == 200
    pin = open_resp.json()["session"]["table_pin"]
    sid = open_resp.json()["session"]["session_id"]

    join_resp = await client.post(
        f"/api/v1/public/r/{slug}/t/{t04['code']}/join?sig={sig04}",
        json={"pin": pin},
    )
    assert join_resp.status_code == 200
    guest_tok = join_resp.json()["guest_token"]

    order_resp = await client.post(
        f"/api/v1/public/sessions/{sid}/orders",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "items": [{"menuItemId": item["id"], "qty": 1}],
            "note": "No garlic",
        },
        headers={"Authorization": f"Bearer {guest_tok}"},
    )
    assert order_resp.status_code == 202
    pending_id = order_resp.json()["pending_order"]["id"]

    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        port = int(s.getsockname()[1])

    class _NoSignalServer(uvicorn.Server):
        def install_signal_handlers(self) -> None:
            return None

    server = _NoSignalServer(
        uvicorn.Config(
            app_instance,  # type: ignore[arg-type]
            host="127.0.0.1",
            port=port,
            log_level="warning",
            lifespan="off",
        )
    )
    serve_task = asyncio.create_task(server.serve())
    for _ in range(100):
        if server.started:
            break
        await asyncio.sleep(0.05)
    assert server.started

    async def _connect_staff(tok: str) -> object:
        ws = await websockets.connect(f"ws://127.0.0.1:{port}/ws")
        await ws.send(json.dumps({"type": "AUTH", "token": tok}))
        reg_msg = json.loads(await asyncio.wait_for(ws.recv(), timeout=3.0))
        assert reg_msg["type"] == "REGISTERED"
        return ws

    try:
        owner_ws = await _connect_staff(owner_tok)
        kitchen_ws = await _connect_staff(kitchen_tok)
        guest_ws = await websockets.connect(
            f"ws://127.0.0.1:{port}/ws/public?slug={slug}&table_code={t04['code']}&sig={sig04}"
        )
        reg = json.loads(await asyncio.wait_for(guest_ws.recv(), timeout=3.0))
        assert reg["type"] == "REGISTERED"

        try:
            app_resp = await client.post(
                f"/api/v1/pending-qr-orders/{pending_id}/approve",
                headers=waiter_hdr,
            )
            assert app_resp.status_code == 200

            async def _collect_types(ws_conn: object, expected: set[str]) -> dict[str, dict]:
                seen: dict[str, dict] = {}
                for _ in range(20):
                    if expected.issubset(seen):
                        break
                    msg = json.loads(await asyncio.wait_for(ws_conn.recv(), timeout=3.0))  # type: ignore[attr-defined]
                    seen[msg["type"]] = msg
                return seen

            owner_events = await _collect_types(
                owner_ws, {"KOT_CREATED", "PENDING_QR_ORDER_UPDATED"}
            )
            assert owner_events["PENDING_QR_ORDER_UPDATED"]["payload"]["status"] == "approved"
            assert owner_events["PENDING_QR_ORDER_UPDATED"]["payload"]["id"] == pending_id

            kds_events = await _collect_types(kitchen_ws, {"KOT_CREATED"})
            assert kds_events["KOT_CREATED"]["payload"]["table_code"] == t04["code"]

            guest_events = await _collect_types(
                guest_ws, {"KOT_CREATED", "PENDING_QR_ORDER_UPDATED"}
            )
            assert guest_events["PENDING_QR_ORDER_UPDATED"]["payload"]["status"] == "approved"

            # Waiter transfers T01 -> T02; unjoined T01 guest also receives TABLE_UPDATED=free
            tr_resp = await client.post(
                f"/api/v1/tables/{t04['id']}/transfer",
                json={"target_table_id": t05["id"]},
                headers=waiter_hdr,
            )
            assert tr_resp.status_code == 200
            guest_tr_events = await _collect_types(guest_ws, {"TABLE_UPDATED"})
            assert guest_tr_events["TABLE_UPDATED"]["payload"]["table_state"] == "free"
        finally:
            await owner_ws.close()  # type: ignore[attr-defined]
            await kitchen_ws.close()  # type: ignore[attr-defined]
            await guest_ws.close()
    finally:
        server.should_exit = True
        server.force_exit = True
        try:
            await asyncio.wait_for(serve_task, timeout=5.0)
        except TimeoutError:
            serve_task.cancel()
            await asyncio.gather(serve_task, return_exceptions=True)
