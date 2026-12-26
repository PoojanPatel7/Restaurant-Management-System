from __future__ import annotations

import uuid

import pytest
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
