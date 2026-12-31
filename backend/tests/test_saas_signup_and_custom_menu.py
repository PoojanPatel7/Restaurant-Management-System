from __future__ import annotations

import uuid
from datetime import UTC, datetime, timedelta
from typing import Any
from unittest.mock import AsyncMock, MagicMock, patch

import pytest
from httpx import ASGITransport, AsyncClient
from sqlalchemy import select

from app.core.cors_cache import dynamic_cors_cache
from app.core.rate_limit import rate_limiter
from app.core.security import (
    hash_secret_async,
    verify_dummy_secret_async,
    verify_secret_async,
)
from app.db.models import (
    AuditLog,
    Expense,
    KotOrder,
    PairedDevice,
    Restaurant,
    SyncEvent,
    TenantSubscription,
    User,
)
from app.db.session import with_tenant
from app.routers import auth as auth_router
from app.seed import seed_demo_restaurant
from app.ws.hub import GuestWsClient, StaffWsClient, ws_hub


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

        # Single restaurant fetch + status update endpoint + FULL_RELOAD on menu-url change
        get_one = await client.get(f"/api/v1/platform/restaurants/{rid}", headers=admin_hdr)
        assert get_one.status_code == 200
        assert get_one.json()["id"] == rid

        status_resp = await client.patch(
            f"/api/v1/platform/restaurants/{rid}/status",
            headers=admin_hdr,
            json={"status": "grace", "grace_days": 5, "notes": "Waiting on NEFT"},
        )
        assert status_resp.status_code == 200, status_resp.text
        assert status_resp.json()["subscription_status"] == "grace"

        async with with_tenant(app_instance.state.session_maker, uuid.UUID(rid)) as db:
            reload_events = (
                await db.execute(
                    select(SyncEvent).where(SyncEvent.event_type == "FULL_RELOAD")
                )
            ).scalars().all()
            assert len(reload_events) >= 2
    finally:
        settings.platform_admin_api_key = prev_key


@pytest.mark.asyncio
async def test_async_argon2_and_owner_login_constant_time() -> None:
    from app.config import get_settings

    settings = get_settings()
    hashed = await hash_secret_async("SuperSecret#2026", settings)
    assert await verify_secret_async("SuperSecret#2026", hashed, settings) is True
    assert await verify_secret_async("WrongPass", hashed, settings) is False
    await verify_dummy_secret_async("SomeAttempt", settings)


@pytest.mark.asyncio
async def test_unknown_owner_email_runs_dummy_verify(
    client: AsyncClient,
) -> None:
    await rate_limiter.clear_staff_failures(["owner:nonexistent@example.in"])
    with patch.object(
        auth_router,
        "verify_dummy_secret_async",
        new=AsyncMock(return_value=None),
    ) as mocked_dummy:
        resp = await client.post(
            "/api/v1/auth/owner-login",
            json={
                "email": f"missing.{uuid.uuid4().hex[:6]}@example.in",
                "password": "SomePassword#2026",
                "device_id": f"pc-{uuid.uuid4().hex[:6]}",
                "device_name": "Counter PC",
                "platform": "windows",
            },
        )
        assert resp.status_code == 401
        mocked_dummy.assert_awaited_once()


@pytest.mark.asyncio
async def test_suspended_grace_enforcement_archive_access_and_guest_block(
    client: AsyncClient,
    app_instance: Any,
) -> None:
    suffix = uuid.uuid4().hex[:6]
    email = f"grace.{suffix}@example.in"
    reg = (
        await client.post(
            "/api/v1/public/register",
            json={
                "restaurant_name": f"Grace Kitchen {suffix}",
                "owner_name": "Neha Shah",
                "email": email,
                "phone": "+919825011122",
                "password": "GracePassword#2026",
                "pin": "4927",
                "city": "Ahmedabad",
            },
        )
    ).json()
    rid = uuid.UUID(reg["restaurant"]["id"])
    slug = reg["restaurant"]["slug"]
    hdr = {"Authorization": f"Bearer {reg['access_token']}"}

    # Add menu item & open guest session before expiring grace
    menu = (await client.get("/api/v1/menu", headers=hdr)).json()
    item = (
        await client.post(
            "/api/v1/menu",
            headers=hdr,
            json={
                "category_id": menu["categories"][0]["id"],
                "name": "Dhokla",
                "price": 120.0,
                "gst_percent": 5.0,
                "dietary_type": "veg",
            },
        )
    ).json()
    tables = (await client.get("/api/v1/tables", headers=hdr)).json()
    t = tables[0]
    opened = (
        await client.post(
            f"/api/v1/tables/{t['id']}/open",
            headers=hdr,
            json={"guest_count": 2},
        )
    ).json()["session"]
    join_resp = await client.post(
        f"/api/v1/public/r/{slug}/t/{t['code']}/join",
        json={"sig": t["qr_sig"], "pin": opened["table_pin"], "guest_count": 2},
    )
    assert join_resp.status_code == 200
    guest_tok = join_resp.json()["guest_token"]
    session_id = opened["session_id"]

    # Expire grace_until -> treated as suspended automatically even if column is 'trial'
    async with with_tenant(app_instance.state.session_maker, rid) as db:
        rest_row = (await db.execute(select(Restaurant).where(Restaurant.id == rid))).scalar_one()
        rest_row.subscription_expires_at = datetime.now(UTC) - timedelta(days=10)
        rest_row.grace_until = datetime.now(UTC) - timedelta(hours=1)
        await db.flush()

    # Existing staff token blocked from mutations/normal endpoints (403)
    blocked_cfg = await client.put(
        "/api/v1/config",
        headers=hdr,
        json={"name": "Blocked Edit"},
    )
    assert blocked_cfg.status_code == 403

    # Guest order blocked while suspended (403)
    blocked_guest_order = await client.post(
        f"/api/v1/public/sessions/{session_id}/orders",
        headers={"Authorization": f"Bearer {guest_tok}"},
        json={
            "idempotency_key": str(uuid.uuid4()),
            "items": [{"menuItemId": item["id"], "qty": 1}],
        },
    )
    assert blocked_guest_order.status_code == 403

    # Owner direct login still succeeds when suspended and can export archive
    owner_login = await client.post(
        "/api/v1/auth/owner-login",
        json={
            "email": email,
            "password": "GracePassword#2026",
            "device_id": f"pc-arch-{suffix}",
            "device_name": "Archive PC",
            "platform": "windows",
        },
    )
    assert owner_login.status_code == 200, owner_login.text
    owner_data = owner_login.json()
    assert owner_data["subscription_status"] == "suspended"
    assert owner_data["restaurant"]["subscription_status"] == "suspended"

    archive_resp = await client.get(
        "/api/v1/backups/archive.json",
        headers={"Authorization": f"Bearer {owner_data['access_token']}"},
    )
    assert archive_resp.status_code == 200, archive_resp.text


@pytest.mark.asyncio
async def test_config_secret_scoping_and_ws_strip(
    client: AsyncClient,
    app_instance: Any,
) -> None:
    suffix = uuid.uuid4().hex[:6]
    reg = (
        await client.post(
            "/api/v1/public/register",
            json={
                "restaurant_name": f"Config Scope {suffix}",
                "owner_name": "Amit Desai",
                "email": f"amit.{suffix}@example.in",
                "phone": "+919825022233",
                "password": "ConfigSecret#2026",
                "pin": "6482",
            },
        )
    ).json()
    rid = uuid.UUID(reg["restaurant"]["id"])
    admin_hdr = {"Authorization": f"Bearer {reg['access_token']}"}

    # Admin sees pairing_code
    admin_cfg = (await client.get("/api/v1/config", headers=admin_hdr)).json()
    assert admin_cfg["pairing_code"] == reg["pairing_code"]

    # Create waiter and log in as waiter
    waiter_create = await client.post(
        "/api/v1/accounts",
        headers=admin_hdr,
        json={
            "username": f"waiter_{suffix}",
            "display_name": "Waiter One",
            "role": "waiter",
            "pin": "7391",
            "password": "WaiterPass#2026",
            "permissions": {},
        },
    )
    assert waiter_create.status_code == 200, waiter_create.text
    waiter_login = await client.post(
        "/api/v1/auth/pin",
        json={
            "restaurant_id": str(rid),
            "username": f"waiter_{suffix}",
            "pin": "7391",
            "device_id": f"waiter-dev-{suffix}",
            "device_name": "Waiter Phone",
            "platform": "android",
        },
    )
    assert waiter_login.status_code == 200, waiter_login.text
    waiter_hdr = {"Authorization": f"Bearer {waiter_login.json()['access_token']}"}

    waiter_cfg = (await client.get("/api/v1/config", headers=waiter_hdr)).json()
    assert "pairing_code" not in waiter_cfg

    # Updating custom_menu_url strips pairing_code from CONFIG_UPDATED & emits FULL_RELOAD
    upd = await client.put(
        "/api/v1/config",
        headers=admin_hdr,
        json={
            "custom_menu_url": f"https://scope-{suffix}.pages.dev",
            "menu_url_mode": "custom_cloudflare",
        },
    )
    assert upd.status_code == 200
    assert upd.json()["pairing_code"] == reg["pairing_code"]

    async with with_tenant(app_instance.state.session_maker, rid) as db:
        cfg_ev = (
            await db.execute(
                select(SyncEvent)
                .where(SyncEvent.event_type == "CONFIG_UPDATED")
                .order_by(SyncEvent.event_seq.desc())
                .limit(1)
            )
        ).scalar_one()
        assert "pairing_code" not in cfg_ev.payload
        full_reload_ev = (
            await db.execute(
                select(SyncEvent)
                .where(SyncEvent.event_type == "FULL_RELOAD")
                .order_by(SyncEvent.event_seq.desc())
                .limit(1)
            )
        ).scalar_one_or_none()
        assert full_reload_ev is not None


@pytest.mark.asyncio
async def test_guest_bearer_precedence_and_cookie_fallback(
    client: AsyncClient,
) -> None:
    suffix = uuid.uuid4().hex[:6]
    reg = (
        await client.post(
            "/api/v1/public/register",
            json={
                "restaurant_name": f"Precedence {suffix}",
                "owner_name": "Meera Nair",
                "email": f"meera.{suffix}@example.in",
                "phone": "+919825033344",
                "password": "PrecSecret#2026",
                "pin": "5829",
            },
        )
    ).json()
    hdr = {"Authorization": f"Bearer {reg['access_token']}"}
    slug = reg["restaurant"]["slug"]
    tables = (await client.get("/api/v1/tables", headers=hdr)).json()
    t1, t2 = tables[0], tables[1]

    s1 = (
        await client.post(f"/api/v1/tables/{t1['id']}/open", headers=hdr, json={})
    ).json()["session"]
    s2 = (
        await client.post(f"/api/v1/tables/{t2['id']}/open", headers=hdr, json={})
    ).json()["session"]

    j1 = (
        await client.post(
            f"/api/v1/public/r/{slug}/t/{t1['code']}/join",
            json={"sig": t1["qr_sig"], "pin": s1["table_pin"], "guest_count": 1},
        )
    ).json()
    j2 = (
        await client.post(
            f"/api/v1/public/r/{slug}/t/{t2['code']}/join",
            json={"sig": t2["qr_sig"], "pin": s2["table_pin"], "guest_count": 1},
        )
    ).json()

    # Valid Bearer (session 2) takes precedence over cookie (session 1)
    transport = client._transport
    async with AsyncClient(transport=transport, base_url="http://testserver") as gclient:
        gclient.cookies.set("pg_guest_session", j1["guest_token"])
        r_s2 = await gclient.get(
            f"/api/v1/public/sessions/{s2['session_id']}",
            headers={"Authorization": f"Bearer {j2['guest_token']}"},
        )
        assert r_s2.status_code == 200

        # Invalid Bearer falls back to valid cookie (session 1)
        r_s1 = await gclient.get(
            f"/api/v1/public/sessions/{s1['session_id']}",
            headers={"Authorization": "Bearer invalid.jwt.token"},
        )
        assert r_s1.status_code == 200


@pytest.mark.asyncio
async def test_signup_turnstile_enforcement_and_ws_redis_disconnect_control(
    client: AsyncClient,
    app_instance: Any,
) -> None:
    settings = app_instance.state.settings
    prev_secret = settings.turnstile_secret_key
    settings.turnstile_secret_key = "1x0000000000000000000000000000000AA"
    try:
        suffix = uuid.uuid4().hex[:6]
        no_tok = await client.post(
            "/api/v1/public/register",
            json={
                "restaurant_name": f"Turnstile {suffix}",
                "owner_name": "Raj Patel",
                "email": f"raj.{suffix}@example.in",
                "phone": "+919825044455",
                "password": "TurnstilePass#2026",
                "pin": "9361",
            },
        )
        assert no_tok.status_code == 403

        with patch("app.core.turnstile.httpx.AsyncClient") as mock_http_cls:
            mock_resp = MagicMock()
            mock_resp.json.return_value = {"success": True}
            mock_client = AsyncMock()
            mock_client.post.return_value = mock_resp
            mock_http_cls.return_value.__aenter__.return_value = mock_client

            ok_reg = await client.post(
                "/api/v1/public/register",
                json={
                    "restaurant_name": f"Turnstile {suffix}",
                    "owner_name": "Raj Patel",
                    "email": f"raj.{suffix}@example.in",
                    "phone": "+919825044455",
                    "password": "TurnstilePass#2026",
                    "pin": "9361",
                    "turnstile_token": "valid-cf-token",
                },
            )
            assert ok_reg.status_code == 201, ok_reg.text
    finally:
        settings.turnstile_secret_key = prev_secret

    # Verify WsHub routes disconnect_* through Redis Pub/Sub control messages and executes locally
    rid = uuid.uuid4()
    uid = uuid.uuid4()
    sid = uuid.uuid4()
    published: list[tuple[str, dict[str, Any]]] = []

    class FakeRedis:
        async def publish(self, channel: str, msg: str) -> None:
            import json

            published.append((channel, json.loads(msg)))

    mock_staff_ws = AsyncMock()
    mock_guest_ws = AsyncMock()
    staff_c = StaffWsClient(
        conn_id="sc-1",
        restaurant_id=str(rid),
        user_id=str(uid),
        device_id="dev-1",
        role="admin",
        permissions={},
        jti="jti-1",
        websocket=mock_staff_ws,
    )
    guest_c = GuestWsClient(
        conn_id="gc-1",
        restaurant_id=str(rid),
        session_id=str(sid),
        table_id="t-1",
        websocket=mock_guest_ws,
    )
    await ws_hub.register_staff(staff_c)
    await ws_hub.register_guest(guest_c)

    prev_redis = ws_hub._redis
    ws_hub._redis = FakeRedis()  # type: ignore[assignment]
    try:
        await ws_hub.disconnect_staff_by_jti(rid, "jti-1")
        await ws_hub.disconnect_staff_by_device(rid, "dev-1")
        await ws_hub.disconnect_staff_by_user(rid, uid)
        await ws_hub.disconnect_guests_for_session(rid, sid, reason="Transfer")
        assert len(published) == 4
        assert [p[1]["target"] for p in published] == [
            "staff_jti",
            "staff_device",
            "staff_user",
            "guest_session",
        ]
        # Applying control messages closes local sockets cleanly
        await ws_hub._apply_disconnect_control(str(rid), published[0][1])
        await ws_hub._apply_disconnect_control(str(rid), published[3][1])
        mock_staff_ws.close.assert_awaited_once()
        mock_guest_ws.close.assert_awaited_once()
    finally:
        ws_hub._redis = prev_redis
        await ws_hub.unregister_staff(str(rid), "sc-1")
        await ws_hub.unregister_guest(str(rid), "gc-1")


@pytest.mark.asyncio
async def test_outbox_expense_settlement_and_table_transfer_disconnect(
    client: AsyncClient,
    app_instance: Any,
) -> None:
    suffix = uuid.uuid4().hex[:6]
    reg = (
        await client.post(
            "/api/v1/public/register",
            json={
                "restaurant_name": f"Outbox Hub {suffix}",
                "owner_name": "Karan Mehta",
                "email": f"karan.{suffix}@example.in",
                "phone": "+919825055566",
                "password": "OutboxPass#2026",
                "pin": "3814",
            },
        )
    ).json()
    rid = uuid.UUID(reg["restaurant"]["id"])
    hdr = {"Authorization": f"Bearer {reg['access_token']}"}
    tables = (await client.get("/api/v1/tables", headers=hdr)).json()
    t1, t2 = tables[0], tables[1]
    s1 = (
        await client.post(f"/api/v1/tables/{t1['id']}/open", headers=hdr, json={})
    ).json()["session"]

    # 1. Table transfer disconnects source session guests
    with patch.object(
        ws_hub, "disconnect_guests_for_session", new=AsyncMock()
    ) as mock_disc_transfer:
        tr = await client.post(
            f"/api/v1/tables/{t1['id']}/transfer",
            headers=hdr,
            json={"target_table_id": t2["id"]},
        )
        assert tr.status_code == 200, tr.text
        mock_disc_transfer.assert_awaited_once()
        assert mock_disc_transfer.call_args.args[1] == uuid.UUID(s1["session_id"])

    # 2. Outbox expense preserves original date, writes audit_log + EXPENSE_UPDATED WS event
    orig_date = "2026-12-01T10:15:00+00:00"
    exp_idem = str(uuid.uuid4())
    with patch.object(ws_hub, "publish_tenant_event", new=AsyncMock()) as mock_pub:
        exp_sync = await client.post(
            "/api/v1/sync/outbox",
            headers=hdr,
            json={
                "items": [
                    {
                        "idempotency_key": exp_idem,
                        "entity": "expense",
                        "payload": {
                            "title": "Gas Cylinder",
                            "category": "Utilities",
                            "amount": 1150,
                            "paymentMode": "cash",
                            "expense_date": orig_date,
                        },
                    }
                ]
            },
        )
        assert exp_sync.status_code == 200, exp_sync.text
        assert exp_sync.json()["results"][0]["status"] == "synced"
        assert any(
            call.kwargs.get("event_type") == "EXPENSE_UPDATED"
            and call.kwargs.get("audience") == "billing"
            for call in mock_pub.call_args_list
        )

    async with with_tenant(app_instance.state.session_maker, rid) as db:
        exp_row = (
            await db.execute(select(Expense).where(Expense.idempotency_key == uuid.UUID(exp_idem)))
        ).scalar_one()
        assert exp_row.expense_date.year == 2026
        assert exp_row.expense_date.month == 12
        assert exp_row.expense_date.day == 1
        audit_row = (
            await db.execute(
                select(AuditLog).where(AuditLog.action == "OFFLINE_OUTBOX_EXPENSE_SYNCED")
            )
        ).scalar_one_or_none()
        assert audit_row is not None

    # 3. Outbox session_settlement sets close_guest_code=4003 & calls disconnect_guests_for_session
    menu = (await client.get("/api/v1/menu", headers=hdr)).json()
    item = (
        await client.post(
            "/api/v1/menu",
            headers=hdr,
            json={
                "category_id": menu["categories"][0]["id"],
                "name": "Poha",
                "price": 80.0,
                "gst_percent": 5.0,
                "dietary_type": "veg",
            },
        )
    ).json()
    with (
        patch.object(ws_hub, "publish_tenant_event", new=AsyncMock()) as mock_pub2,
        patch.object(ws_hub, "disconnect_guests_for_session", new=AsyncMock()) as mock_disc_settle,
    ):
        settle_sync = await client.post(
            "/api/v1/sync/outbox",
            headers=hdr,
            json={
                "items": [
                    {
                        "idempotency_key": str(uuid.uuid4()),
                        "entity": "session_settlement",
                        "payload": {
                            "session_id": s1["session_id"],
                            "bill_number": f"OFF-20261230-{suffix[:4].upper()}",
                            "payment_mode": "cash",
                            "items": [{"menuItemId": item["id"], "qty": 1}],
                        },
                    }
                ]
            },
        )
        assert settle_sync.status_code == 200, settle_sync.text
        assert settle_sync.json()["results"][0]["status"] == "synced"
        assert any(
            call.kwargs.get("event_type") == "SESSION_CLOSED"
            and call.kwargs.get("close_guest_code") == 4003
            for call in mock_pub2.call_args_list
        )
        mock_disc_settle.assert_awaited_once()
        assert mock_disc_settle.call_args.kwargs.get("code") == 4003


@pytest.mark.asyncio
async def test_ahmedabad_demo_seed(app_instance: Any) -> None:
    suffix = uuid.uuid4().hex[:6]
    slug = f"dawat-ahm-{suffix}"
    res = await seed_demo_restaurant(
        app_instance.state.session_maker,
        slug=slug,
        pairing_code=f"AHM-{suffix.upper()}",
        settings=app_instance.state.settings,
    )
    assert res["seeded"] is True
    rid = uuid.UUID(res["restaurant_id"])

    async with with_tenant(app_instance.state.session_maker, rid) as db:
        rest = (await db.execute(select(Restaurant).where(Restaurant.id == rid))).scalar_one()
        assert rest.city == "Ahmedabad"
        assert rest.state_code == "24"
        assert rest.gstin.startswith("24")
        assert rest.owner_email is not None

        admin_user = (
            await db.execute(select(User).where(User.username == "admin"))
        ).scalar_one()
        assert admin_user.is_owner is True
        assert admin_user.email == rest.owner_email
