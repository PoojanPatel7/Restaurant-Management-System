from __future__ import annotations

import uuid
from typing import Any

import pytest
from httpx import AsyncClient
from sqlalchemy import select, update

from app.db.models import Restaurant, User
from app.db.session import with_public_lookup, with_tenant
from tests.conftest import login_staff


@pytest.mark.asyncio
async def test_terminal_pairing_argon2id_refresh_reuse_detection_and_rbac(
    client: AsyncClient,
    app_instance: Any,
    seeded_tenants: dict[str, dict[str, str]],
) -> None:
    pairing_code = seeded_tenants["a"]["pairing_code"]
    rid = seeded_tenants["a"]["restaurant_id"]

    # 1. Terminal pairing returns restaurant info & non-sensitive staff directory
    pair = await client.post(
        "/api/v1/pair",
        json={
            "pairing_code": pairing_code,
            "device_id": "counter-win-01",
            "device_name": "Counter PC",
            "platform": "windows",
        },
    )
    assert pair.status_code == 200
    p_data = pair.json()
    assert p_data["restaurant_id"] == rid
    assert len(p_data["staff_directory"]) >= 5
    assert "pin_hash" not in pair.text
    assert "qr_signing_secret" not in pair.text

    # 2. Verify Argon2id hashes in DB
    maker = app_instance.state.session_maker
    async with with_tenant(maker, rid) as db:
        users = (await db.execute(select(User))).scalars().all()
        assert all(u.pin_hash.startswith("$argon2id$") for u in users)
        assert all(u.password_hash.startswith("$argon2id$") for u in users)

    # 3. Quick-PIN login without username + refresh token rotation + reuse detection
    tok_resp = await client.post(
        "/api/v1/auth/pin",
        json={
            "restaurant_id": rid,
            "pin": "5555",
            "device_id": "counter-win-01",
        },
    )
    assert tok_resp.status_code == 200
    tokens1 = tok_resp.json()
    assert tokens1["user"]["username"] == "cashier"
    refresh1 = tokens1["refresh_token"]

    ref_ok = await client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": refresh1, "device_id": "counter-win-01"},
    )
    assert ref_ok.status_code == 200
    refresh2 = ref_ok.json()["refresh_token"]
    assert refresh2 != refresh1

    # Replay refresh1 -> reuse detection revokes entire token family (so refresh2 fails too!)
    ref_reuse = await client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": refresh1, "device_id": "counter-win-01"},
    )
    assert ref_reuse.status_code == 401

    ref2_after_breach = await client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": refresh2, "device_id": "counter-win-01"},
    )
    assert ref2_after_breach.status_code == 401

    # 4. Staff auth brute-force lockout after 5 bad password tries
    for _ in range(5):
        bad = await client.post(
            "/api/v1/auth/login",
            json={
                "restaurant_id": rid,
                "username": "manager",
                "password": "wrong-password",
                "device_id": "term-lock",
            },
        )
        assert bad.status_code in (401, 429)

    locked = await client.post(
        "/api/v1/auth/login",
        json={
            "restaurant_id": rid,
            "username": "manager",
            "password": "manager123",
            "device_id": "term-lock",
        },
    )
    assert locked.status_code == 429
    assert "Retry-After" in locked.headers

    # 5. Kitchen role RBAC restrictions + suspended tenant still permits archive export
    kitchen_tok, _ = await login_staff(
        client, restaurant_id=rid, username="kitchen", pin="4444"
    )
    admin_tok, _ = await login_staff(
        client, restaurant_id=rid, username="admin", pin="1234"
    )
    assert (
        await client.get("/api/v1/bills", headers={"Authorization": f"Bearer {kitchen_tok}"})
    ).status_code == 403
    assert (
        await client.get(
            "/api/v1/reports/pnl", headers={"Authorization": f"Bearer {kitchen_tok}"}
        )
    ).status_code == 403

    async with with_public_lookup(maker) as pub_db:
        await pub_db.execute(
            update(Restaurant)
            .where(Restaurant.id == uuid.UUID(rid))
            .values(subscription_status="suspended")
        )
    try:
        blocked = await client.get(
            "/api/v1/tables", headers={"Authorization": f"Bearer {admin_tok}"}
        )
        assert blocked.status_code == 403

        archive = await client.get(
            "/api/v1/backups/archive.json",
            headers={"Authorization": f"Bearer {admin_tok}"},
        )
        assert archive.status_code == 200
        assert archive.json()["schema_version"] == 2
    finally:
        async with with_public_lookup(maker) as pub_db:
            await pub_db.execute(
                update(Restaurant)
                .where(Restaurant.id == uuid.UUID(rid))
                .values(subscription_status="active")
            )
