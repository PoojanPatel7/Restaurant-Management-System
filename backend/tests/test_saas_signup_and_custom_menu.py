from __future__ import annotations

import uuid
from datetime import UTC, datetime, timedelta
from typing import Any

import pytest
from httpx import ASGITransport, AsyncClient
from sqlalchemy import select

from app.core.cors_cache import dynamic_cors_cache
from app.core.rate_limit import rate_limiter
from app.db.models import KotOrder, PairedDevice, Restaurant, TenantSubscription
from app.db.session import with_tenant


@pytest.mark.asyncio
async def test_self_serve_registration_and_duplicate_or_weak_rejection(
    client: AsyncClient,
    app_instance: Any,
) -> None:
    suffix = uuid.uuid4().hex[:6]
    email = f"owner.{suffix}@gulmohardining.in"

    # 1. Weak PIN rejected (422)
    weak_resp = await client.post(
        "/api/v1/public/register",
        json={
            "restaurant_name": f"Gulmohar {suffix}",
            "owner_name": "Kishan Patel",
            "email": email,
            "phone": "+919825012345",
            "password": "StrongPassword!2026",
            "pin": "1234",
            "city": "Ahmedabad",
        },
    )
    assert weak_resp.status_code == 422

    # 2. Invalid GSTIN rejected (422)
    bad_gst_resp = await client.post(
        "/api/v1/public/register",
        json={
            "restaurant_name": f"Gulmohar {suffix}",
            "owner_name": "Kishan Patel",
            "email": email,
            "phone": "+919825012345",
            "password": "StrongPassword!2026",
            "pin": "4829",
            "gstin": "INVALIDGST",
        },
    )
    assert bad_gst_resp.status_code == 422

    # 3. Valid registration succeeds (201)
    reg_resp = await client.post(
        "/api/v1/public/register",
        json={
            "restaurant_name": f"Gulmohar Kitchen {suffix}",
            "owner_name": "Kishan Patel",
            "email": email,
            "phone": "+919825012345",
            "password": "StrongPassword!2026",
            "pin": "4829",
            "city": "Ahmedabad",
            "gstin": "24AABCU9603R1ZM",
        },
    )
    assert reg_resp.status_code == 201, reg_resp.text
    reg = reg_resp.json()
    assert reg["ok"] is True
    assert reg["access_token"]
    assert reg["refresh_token"]
    assert reg["pairing_code"].startswith("PG-AHM-")
    assert reg["restaurant"]["subscription_status"] == "trial"
    assert reg["restaurant"]["plan_tier"] == "trial"
    assert reg["restaurant"]["city"] == "Ahmedabad"
    assert reg["restaurant"]["state_code"] == "24"
    assert reg["restaurant"]["onboarding_step"] == "registered"
    assert reg["owner"]["is_owner"] is True
    assert reg["owner"]["email"] == email

    rid = reg["restaurant"]["id"]
    token = reg["access_token"]

    # Starter tables T01..T04 & starter category are immediately available
    tables_resp = await client.get(
        "/api/v1/tables", headers={"Authorization": f"Bearer {token}"}
    )
    assert tables_resp.status_code == 200
    tables = tables_resp.json()
    assert [t["code"] for t in tables] == ["T01", "T02", "T03", "T04"]

    menu_resp = await client.get(
        "/api/v1/menu", headers={"Authorization": f"Bearer {token}"}
    )
    assert menu_resp.status_code == 200
    assert len(menu_resp.json()["categories"]) >= 1

    # Tenant subscription row exists under RLS
    maker = app_instance.state.session_maker
    async with with_tenant(maker, rid) as db:
        sub = (await db.execute(select(TenantSubscription))).scalar_one()
        assert sub.plan_code == "free_trial"
        assert sub.status == "active"

    # 4. Duplicate email rejected (409)
    dup_resp = await client.post(
        "/api/v1/public/register",
        json={
            "restaurant_name": "Another Bistro",
            "owner_name": "Kishan Patel",
            "email": email.upper(),
            "phone": "+919825099999",
            "password": "StrongPassword!2026",
            "pin": "5917",
        },
    )
    assert dup_resp.status_code == 409


@pytest.mark.asyncio
async def test_registration_ip_rate_limit(client: AsyncClient) -> None:
    ip_hdr = {"X-Forwarded-For": "198.51.100.42"}
    for i in range(5):
        s = uuid.uuid4().hex[:6]
        r = await client.post(
            "/api/v1/public/register",
            headers=ip_hdr,
            json={
                "restaurant_name": f"RateLimit Cafe {i} {s}",
                "owner_name": "Test Owner",
                "email": f"rl{i}.{s}@example.in",
                "phone": "+919825000001",
                "password": "StrongPassword!2026",
                "pin": "4927",
            },
        )
        assert r.status_code == 201, r.text

    blocked = await client.post(
        "/api/v1/public/register",
        headers=ip_hdr,
        json={
            "restaurant_name": "Blocked Cafe",
            "owner_name": "Test Owner",
            "email": f"rl.blocked.{uuid.uuid4().hex[:6]}@example.in",
            "phone": "+919825000002",
            "password": "StrongPassword!2026",
            "pin": "4927",
        },
    )
    assert blocked.status_code == 429


@pytest.mark.asyncio
async def test_owner_login_auto_pairs_pc_and_phone_and_locks_out_bad_passwords(
    client: AsyncClient,
    app_instance: Any,
) -> None:
    suffix = uuid.uuid4().hex[:6]
    email = f"direct.{suffix}@dawatos.in"
    reg = (
        await client.post(
            "/api/v1/public/register",
            json={
                "restaurant_name": f"Dawat Corner {suffix}",
                "owner_name": "Aarav Shah",
                "email": email,
                "phone": "+919879012345",
                "password": "OwnerSecret#99",
                "pin": "6482",
            },
        )
    ).json()
    rid = reg["restaurant"]["id"]

    # Wrong password triggers 401 and lockout after 5 failures
    for _ in range(4):
        bad = await client.post(
            "/api/v1/auth/owner-login",
            json={
                "email": email,
                "password": "WrongPassword",
                "device_id": "pc-bad",
                "device_name": "Counter PC",
                "platform": "windows",
            },
        )
        assert bad.status_code == 401

    locked = await client.post(
        "/api/v1/auth/owner-login",
        json={
            "email": email,
            "password": "WrongPassword",
            "device_id": "pc-bad",
            "device_name": "Counter PC",
            "platform": "windows",
        },
    )
    assert locked.status_code == 429

    rate_limiter.reset_memory()

    # Valid owner login on Counter PC auto-pairs terminal & advances onboarding_step
    pc_resp = await client.post(
        "/api/v1/auth/owner-login",
        json={
            "email": email,
            "password": "OwnerSecret#99",
            "device_id": "counter-pc-01",
            "device_name": "Counter Windows PC",
            "platform": "windows",
        },
    )
    assert pc_resp.status_code == 200, pc_resp.text
    pc_data = pc_resp.json()
    assert pc_data["access_token"]
    assert pc_data["pairing_code"] == reg["pairing_code"]
    assert pc_data["restaurant"]["onboarding_step"] == "device_paired"
    assert len(pc_data["staff_directory"]) >= 1

    # Valid owner login on Phone auto-pairs second device
    phone_resp = await client.post(
        "/api/v1/auth/owner-login",
        json={
            "email": email,
            "password": "OwnerSecret#99",
            "device_id": "owner-android-01",
            "device_name": "Owner Galaxy Phone",
            "platform": "android",
        },
    )
    assert phone_resp.status_code == 200, phone_resp.text

    maker = app_instance.state.session_maker
    async with with_tenant(maker, rid) as db:
        devices = (await db.execute(select(PairedDevice))).scalars().all()
        dev_ids = {d.device_id for d in devices}
        assert {"counter-pc-01", "owner-android-01"}.issubset(dev_ids)


@pytest.mark.asyncio
async def test_custom_cloudflare_menu_url_ssrf_qr_switching_and_dynamic_cors(
    client: AsyncClient,
    app_instance: Any,
) -> None:
    suffix = uuid.uuid4().hex[:6]
    reg = (
        await client.post(
            "/api/v1/public/register",
            json={
                "restaurant_name": f"Navrang Dining {suffix}",
                "owner_name": "Meera Desai",
                "email": f"meera.{suffix}@navrang.in",
                "phone": "+919825112233",
                "password": "NavrangSecret#2026",
                "pin": "7391",
            },
        )
    ).json()
    token = reg["access_token"]
    slug = reg["restaurant"]["slug"]
    rid = reg["restaurant"]["id"]
    headers = {"Authorization": f"Bearer {token}"}

    # 1. Invalid / SSRF URLs rejected (422)
    invalid_urls = [
        "javascript:alert(1)",
        "data:text/html,<script>alert(1)</script>",
        "file:///etc/passwd",
        "http://gulmohar.pages.dev",
        "https://localhost/menu",
        "https://127.0.0.1:8443",
        "https://169.254.169.254/latest/meta-data",
        "https://10.0.0.5",
        "https://gulmohar.pages.dev/?r=x",
        "https://gulmohar.pages.dev/#hash",
    ]
    for bad_url in invalid_urls:
        r = await client.put(
            "/api/v1/config",
            headers=headers,
            json={"custom_menu_url": bad_url, "menu_url_mode": "custom_cloudflare"},
        )
        assert r.status_code == 422, f"Expected 422 for {bad_url}, got {r.status_code}"

    # 2. Before setting custom URL, qr_url uses platform default format
    tables_before = (await client.get("/api/v1/tables", headers=headers)).json()
    t1 = tables_before[0]
    assert f"/r/{slug}/t/{t1['code']}?sig={t1['qr_sig']}" in t1["qr_url"]

    # 3. Valid Cloudflare URL saves normalized URL, origins, onboarding_step & updates qr_url
    cf_origin = f"https://navrang-{suffix}.pages.dev"
    cfg_resp = await client.put(
        "/api/v1/config",
        headers=headers,
        json={
            "custom_menu_url": f"{cf_origin}/",
            "menu_url_mode": "custom_cloudflare",
        },
    )
    assert cfg_resp.status_code == 200, cfg_resp.text
    cfg = cfg_resp.json()
    assert cfg["custom_menu_url"] == cf_origin
    assert cfg["menu_url_mode"] == "custom_cloudflare"
    assert cfg["onboarding_step"] == "menu_linked"

    tables_after = (await client.get("/api/v1/tables", headers=headers)).json()
    t1_after = tables_after[0]
    expected_prefix = f"{cf_origin}/?r={slug}&t={t1_after['code']}&sig={t1_after['qr_sig']}"
    assert t1_after["qr_url"] == expected_prefix

    # Verify DB allowed_menu_origins
    maker = app_instance.state.session_maker
    async with with_tenant(maker, rid) as db:
        rest_row = (
            await db.execute(select(Restaurant).where(Restaurant.id == uuid.UUID(rid)))
        ).scalar_one()
        assert cf_origin in rest_row.allowed_menu_origins

    # 4. Dynamic CORS allows registered Cloudflare origin and rejects unknown origins
    dynamic_cors_cache.invalidate()
    preflight_ok = await client.options(
        f"/api/v1/public/r/{slug}/t/{t1_after['code']}",
        headers={
            "Origin": cf_origin,
            "Access-Control-Request-Method": "GET",
            "Access-Control-Request-Headers": "Authorization, X-Table-Sig",
        },
    )
    assert preflight_ok.status_code == 200
    assert preflight_ok.headers.get("access-control-allow-origin") == cf_origin

    get_ok = await client.get(
        f"/api/v1/public/r/{slug}/t/{t1_after['code']}?sig={t1_after['qr_sig']}",
        headers={"Origin": cf_origin},
    )
    assert get_ok.status_code == 200
    assert get_ok.headers.get("access-control-allow-origin") == cf_origin

    evil_origin = "https://unknown-attacker.pages.dev"
    preflight_bad = await client.options(
        f"/api/v1/public/r/{slug}/t/{t1_after['code']}",
        headers={
            "Origin": evil_origin,
            "Access-Control-Request-Method": "GET",
        },
    )
    assert preflight_bad.status_code == 400
    assert "access-control-allow-origin" not in preflight_bad.headers

    get_bad = await client.get(
        f"/api/v1/public/r/{slug}/t/{t1_after['code']}?sig={t1_after['qr_sig']}",
        headers={"Origin": evil_origin},
    )
    assert get_bad.status_code == 200
    assert "access-control-allow-origin" not in get_bad.headers

    # 5. Switching back to platform_default reverts qr_url
    revert_resp = await client.put(
        "/api/v1/config",
        headers=headers,
        json={"menu_url_mode": "platform_default"},
    )
    assert revert_resp.status_code == 200
    tables_reverted = (await client.get("/api/v1/tables", headers=headers)).json()
    assert f"/r/{slug}/t/{tables_reverted[0]['code']}?sig=" in tables_reverted[0]["qr_url"]


@pytest.mark.asyncio
async def test_cross_origin_guest_bearer_token_flow_prep_tags_and_post_settlement_revocation(
    app_instance: Any,
    client: AsyncClient,
) -> None:
    suffix = uuid.uuid4().hex[:6]
    reg = (
        await client.post(
            "/api/v1/public/register",
            json={
                "restaurant_name": f"Saffron Thali {suffix}",
                "owner_name": "Riya Joshi",
                "email": f"riya.{suffix}@saffron.in",
                "phone": "+919825445566",
                "password": "SaffronSecret#2026",
                "pin": "8362",
            },
        )
    ).json()
    staff_token = reg["access_token"]
    slug = reg["restaurant"]["slug"]
    rid = reg["restaurant"]["id"]
    staff_headers = {"Authorization": f"Bearer {staff_token}"}

    # Configure custom Cloudflare menu origin
    cf_origin = f"https://saffron-{suffix}.pages.dev"
    await client.put(
        "/api/v1/config",
        headers=staff_headers,
        json={"custom_menu_url": cf_origin, "menu_url_mode": "custom_cloudflare"},
    )

    menu_data = (await client.get("/api/v1/menu", headers=staff_headers)).json()
    cat_id = menu_data["categories"][0]["id"]
    item_resp = await client.post(
        "/api/v1/menu",
        headers=staff_headers,
        json={
            "category_id": cat_id,
            "name": "Gujarati Dal Fry",
            "price": 190.0,
            "gst_percent": 5.0,
            "dietary_type": "veg",
        },
    )
    assert item_resp.status_code == 200, item_resp.text
    item_id = item_resp.json()["id"]

    tables = (await client.get("/api/v1/tables", headers=staff_headers)).json()
    t1 = tables[0]
    sig = t1["qr_sig"]

    # Open table session to obtain 4-digit table PIN
    open_resp = await client.post(
        f"/api/v1/tables/{t1['id']}/open",
        headers=staff_headers,
        json={"guest_count": 2},
    )
    assert open_resp.status_code == 200
    table_pin = open_resp.json()["session"]["table_pin"]
    session_id = open_resp.json()["session"]["session_id"]

    # Use a fresh cookie-free AsyncClient to simulate iOS Safari blocking third-party cookies
    transport = ASGITransport(app=app_instance)
    async with AsyncClient(transport=transport, base_url="https://testserver") as guest_client:
        join_resp = await guest_client.post(
            f"/api/v1/public/r/{slug}/t/{t1['code']}/join",
            headers={"Origin": cf_origin},
            json={"pin": table_pin, "sig": sig},
        )
        assert join_resp.status_code == 200, join_resp.text
        join_body = join_resp.json()
        guest_token = join_body["guest_token"]
        assert guest_token

        # Clear any cookies so we strictly prove Authorization: Bearer <guest_token> works
        guest_client.cookies.clear()

        # Reload menu with Bearer token -> server reports joined=True
        reload_resp = await guest_client.get(
            f"/api/v1/public/r/{slug}/t/{t1['code']}?sig={sig}",
            headers={"Origin": cf_origin, "Authorization": f"Bearer {guest_token}"},
        )
        assert reload_resp.status_code == 200
        assert reload_resp.json()["joined"] is True

        # Submit order with Ahmedabad prepTags using Bearer token
        order_resp = await guest_client.post(
            f"/api/v1/public/sessions/{session_id}/orders",
            headers={"Origin": cf_origin, "Authorization": f"Bearer {guest_token}"},
            json={
                "idempotency_key": str(uuid.uuid4()),
                "items": [
                    {
                        "menuItemId": item_id,
                        "qty": 2,
                        "prepTags": ["jain", "Less Spicy", "JAIN"],
                    }
                ],
                "note": "Serve hot",
            },
        )
        assert order_resp.status_code == 201, order_resp.text
        kot = order_resp.json()["kot"]
        assert kot["items"][0]["prepTags"] == ["Jain", "Less Spicy"]

        # Verify persisted in DB too
        maker = app_instance.state.session_maker
        async with with_tenant(maker, rid) as db:
            saved_kot = (
                await db.execute(select(KotOrder).where(KotOrder.id == uuid.UUID(kot["id"])))
            ).scalar_one()
            assert saved_kot.items[0]["prepTags"] == ["Jain", "Less Spicy"]

        # Staff settles bill -> closes session & bumps token_version
        bill_resp = await client.post(
            "/api/v1/bills",
            headers=staff_headers,
            json={
                "idempotency_key": str(uuid.uuid4()),
                "order_type": "table",
                "session_id": session_id,
                "payment_mode": "upi",
            },
        )
        assert bill_resp.status_code == 201, bill_resp.text

        # Guest Bearer token must now be revoked (401)
        revoked_status = await guest_client.get(
            f"/api/v1/public/sessions/{session_id}",
            headers={"Origin": cf_origin, "Authorization": f"Bearer {guest_token}"},
        )
        assert revoked_status.status_code == 401

        revoked_order = await guest_client.post(
            f"/api/v1/public/sessions/{session_id}/orders",
            headers={"Origin": cf_origin, "Authorization": f"Bearer {guest_token}"},
            json={
                "idempotency_key": str(uuid.uuid4()),
                "items": [{"menuItemId": item_id, "qty": 1}],
            },
        )
        assert revoked_order.status_code == 401


@pytest.mark.asyncio
async def test_platform_admin_endpoints(
    client: AsyncClient,
    app_instance: Any,
) -> None:
    suffix = uuid.uuid4().hex[:6]
    reg = (
        await client.post(
            "/api/v1/public/register",
            json={
                "restaurant_name": f"Platform Test {suffix}",
                "owner_name": "Dev Owner",
                "email": f"plat.{suffix}@example.in",
                "phone": "+919825098765",
                "password": "PlatformSecret#2026",
                "pin": "5184",
            },
        )
    ).json()
    rid = reg["restaurant"]["id"]

    settings = app_instance.state.settings
    prev_key = settings.platform_admin_api_key
    settings.platform_admin_api_key = "test-platform-admin-key-001"
    try:
        # Missing/wrong key -> 403
        no_key = await client.get("/api/v1/platform/restaurants")
        assert no_key.status_code == 403

        bad_key = await client.get(
            "/api/v1/platform/restaurants",
            headers={"X-Platform-Admin-Key": "wrong-key"},
        )
        assert bad_key.status_code == 403

        admin_hdr = {"X-Platform-Admin-Key": "test-platform-admin-key-001"}

        list_resp = await client.get("/api/v1/platform/restaurants", headers=admin_hdr)
        assert list_resp.status_code == 200
        assert any(r["id"] == rid for r in list_resp.json())

        # Update custom menu URL on restaurant's behalf
        cf_url = f"https://plat-{suffix}.pages.dev"
        menu_resp = await client.patch(
            f"/api/v1/platform/restaurants/{rid}/menu-url",
            headers=admin_hdr,
            json={"custom_menu_url": cf_url, "menu_url_mode": "custom_cloudflare"},
        )
        assert menu_resp.status_code == 200, menu_resp.text
        assert menu_resp.json()["custom_menu_url"] == cf_url
        assert menu_resp.json()["onboarding_step"] == "menu_linked"

        # Activate paid subscription
        ends_at = (datetime.now(UTC) + timedelta(days=365)).isoformat()
        sub_resp = await client.post(
            f"/api/v1/platform/restaurants/{rid}/subscription",
            headers=admin_hdr,
            json={
                "plan_code": "starter_yearly",
                "payment_provider": "manual_upi",
                "provider_ref": "UPI-REF-2026-001",
                "amount_inr": 7999,
                "ends_at": ends_at,
            },
        )
        assert sub_resp.status_code == 200, sub_resp.text
        sub_data = sub_resp.json()
        assert sub_data["restaurant"]["subscription_status"] == "active"
        assert sub_data["restaurant"]["plan_tier"] == "starter"
        assert sub_data["subscription"]["plan_code"] == "starter_yearly"
        assert sub_data["subscription"]["amount_inr"] == 7999.0
    finally:
        settings.platform_admin_api_key = prev_key
