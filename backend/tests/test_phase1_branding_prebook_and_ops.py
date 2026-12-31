from __future__ import annotations

import asyncio
import base64
import json
import uuid
from datetime import UTC, datetime, timedelta
from decimal import Decimal
from pathlib import Path
from typing import Any
from unittest.mock import AsyncMock, MagicMock, patch

import pytest
from alembic.config import Config
from httpx import AsyncClient
from sqlalchemy import select, text

from alembic import command
from app.config import Settings
from app.core.cors_cache import CORS_INVALIDATE_CHANNEL, DynamicCorsOriginCache, dynamic_cors_cache
from app.core.maintenance import prune_expired_records
from app.core.rate_limit import rate_limiter
from app.db.models import (
    AuditLog,
    Bill,
    PendingQrOrder,
    RefreshToken,
    SignupVerification,
    SyncEvent,
)
from app.db.session import with_public_lookup, with_tenant
from app.routers import password_reset as password_reset_router
from app.ws.hub import WsHub

BACKEND_DIR = Path(__file__).resolve().parents[1]

# Minimal valid 1x1 PNG (67 bytes) and JPEG header bytes
_VALID_PNG_BYTES = (
    b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01"
    b"\x08\x06\x00\x00\x00\x1f\x15c4\x00\x00\x00\nIDATx\x9cc\x00\x01\x00"
    b"\x00\x05\x00\x01\r\n-\xb4\x00\x00\x00\x00IEND\xaeB`\x82"
)
_VALID_JPEG_BYTES = b"\xff\xd8\xff\xe0\x00\x10JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00\xff\xd9"


@pytest.mark.asyncio
async def test_migration_0003_upgrade_downgrade_upgrade(
    test_settings: Settings,
    admin_engine: tuple[Any, Any],
) -> None:
    alembic_cfg = Config(str(BACKEND_DIR / "alembic.ini"))
    alembic_cfg.set_main_option("script_location", str(BACKEND_DIR / "alembic"))
    alembic_cfg.set_main_option("sqlalchemy.url", test_settings.effective_migration_url)

    engine, _ = admin_engine

    await asyncio.to_thread(command.downgrade, alembic_cfg, "20261229_0002")
    try:
        async with engine.connect() as conn:
            rest_cols = (
                await conn.execute(
                    text(
                        "SELECT column_name FROM information_schema.columns "
                        "WHERE table_name = 'restaurants'"
                    )
                )
            ).scalars().all()
            assert "tagline" not in rest_cols
            assert "logo_base64" not in rest_cols

            tbl_cols = (
                await conn.execute(
                    text(
                        "SELECT column_name FROM information_schema.columns "
                        "WHERE table_name = 'tables'"
                    )
                )
            ).scalars().all()
            assert "pre_booked_guest_name" not in tbl_cols
            assert "pre_booked_at" not in tbl_cols
    finally:
        await asyncio.to_thread(command.upgrade, alembic_cfg, "head")

    async with engine.connect() as conn:
        rest_cols_after = (
            await conn.execute(
                text(
                    "SELECT column_name FROM information_schema.columns "
                    "WHERE table_name = 'restaurants'"
                )
            )
        ).scalars().all()
        for col in ("tagline", "owner_name", "email", "website", "logo_base64"):
            assert col in rest_cols_after

        tbl_cols_after = (
            await conn.execute(
                text(
                    "SELECT column_name FROM information_schema.columns "
                    "WHERE table_name = 'tables'"
                )
            )
        ).scalars().all()
        for col in (
            "pre_booked_guest_name",
            "pre_booked_time",
            "pre_booked_note",
            "pre_booked_by",
            "pre_booked_at",
        ):
            assert col in tbl_cols_after


@pytest.mark.asyncio
async def test_branding_logo_validation_persistence_and_public_menu(
    client: AsyncClient,
) -> None:
    suffix = uuid.uuid4().hex[:6]
    reg = (
        await client.post(
            "/api/v1/public/register",
            json={
                "restaurant_name": f"Patang Cafe {suffix}",
                "owner_name": "Karan Mehta",
                "email": f"karan.{suffix}@patang.in",
                "phone": "+919825010101",
                "password": "PatangSecret#2026",
                "pin": "5824",
                "city": "Ahmedabad",
            },
        )
    ).json()
    headers = {"Authorization": f"Bearer {reg['access_token']}"}
    slug = reg["restaurant"]["slug"]

    # 1. Invalid base64 rejected (422)
    bad_b64 = await client.put(
        "/api/v1/config",
        headers=headers,
        json={"logo_base64": "not-valid-base64!!!"},
    )
    assert bad_b64.status_code == 422

    # 2. Valid base64 but non-PNG/JPEG magic bytes (e.g., SVG/HTML) rejected (422)
    bad_magic = base64.b64encode(b"<svg><script>alert(1)</script></svg>").decode("ascii")
    resp_magic = await client.put(
        "/api/v1/config",
        headers=headers,
        json={"logo_base64": bad_magic},
    )
    assert resp_magic.status_code == 422

    # 3. Oversized (> 300 KB decoded) PNG rejected (422)
    oversized = _VALID_PNG_BYTES[:8] + (b"\x00" * (301 * 1024))
    oversized_b64 = base64.b64encode(oversized).decode("ascii")
    resp_big = await client.put(
        "/api/v1/config",
        headers=headers,
        json={"logo_base64": oversized_b64},
    )
    assert resp_big.status_code == 422

    # 4. Valid PNG + branding fields persisted in PostgreSQL & returned in public QR menu
    png_b64 = base64.b64encode(_VALID_PNG_BYTES).decode("ascii")
    update_resp = await client.put(
        "/api/v1/config",
        headers=headers,
        json={
            "tagline": "Wood-Fired Pizza & Specialty Coffee",
            "ownerName": "Karan M. Mehta",
            "email": "hello@patang.in",
            "website": "https://patang.in",
            "logoBase64": png_b64,
        },
    )
    assert update_resp.status_code == 200, update_resp.text
    cfg = update_resp.json()
    assert cfg["tagline"] == "Wood-Fired Pizza & Specialty Coffee"
    assert cfg["owner_name"] == "Karan M. Mehta"
    assert cfg["email"] == "hello@patang.in"
    assert cfg["website"] == "https://patang.in"
    assert cfg["logo_base64"] == png_b64

    get_cfg = (await client.get("/api/v1/config", headers=headers)).json()
    assert get_cfg["tagline"] == "Wood-Fired Pizza & Specialty Coffee"
    assert get_cfg["logo_base64"] == png_b64

    tables = (await client.get("/api/v1/tables", headers=headers)).json()
    t1 = tables[0]
    pub_menu = (
        await client.get(f"/api/v1/public/r/{slug}/t/{t1['code']}?sig={t1['qr_sig']}")
    ).json()
    assert pub_menu["restaurant"]["tagline"] == "Wood-Fired Pizza & Specialty Coffee"
    assert pub_menu["restaurant"]["logo_base64"] == png_b64

    # 5. Valid JPEG with data URL prefix normalized cleanly, then empty string clears logo
    jpeg_data_url = "data:image/jpeg;base64," + base64.b64encode(_VALID_JPEG_BYTES).decode("ascii")
    jpeg_resp = await client.put(
        "/api/v1/config",
        headers=headers,
        json={"logo_base64": jpeg_data_url},
    )
    assert jpeg_resp.status_code == 200
    assert jpeg_resp.json()["logo_base64"] == base64.b64encode(_VALID_JPEG_BYTES).decode("ascii")

    clear_resp = await client.put(
        "/api/v1/config",
        headers=headers,
        json={"logo_base64": ""},
    )
    assert clear_resp.status_code == 200
    assert clear_resp.json()["logo_base64"] is None


@pytest.mark.asyncio
async def test_table_prebook_clear_and_autoclear_on_open(
    client: AsyncClient,
    app_instance: Any,
) -> None:
    suffix = uuid.uuid4().hex[:6]
    reg = (
        await client.post(
            "/api/v1/public/register",
            json={
                "restaurant_name": f"Agashiye Bistro {suffix}",
                "owner_name": "Dev Patel",
                "email": f"dev.{suffix}@agashiye.in",
                "phone": "+919825020202",
                "password": "AgashiyeSecret#2026",
                "pin": "4917",
            },
        )
    ).json()
    rid = reg["restaurant"]["id"]
    slug = reg["restaurant"]["slug"]
    admin_hdr = {"Authorization": f"Bearer {reg['access_token']}"}

    # Create kitchen user and verify kitchen cannot pre-book (403)
    k_create = await client.post(
        "/api/v1/accounts",
        headers=admin_hdr,
        json={
            "username": "chef1",
            "display_name": "Chef",
            "role": "kitchen",
            "pin": "7418",
            "password": "KitchenSecret#2026",
        },
    )
    assert k_create.status_code == 200
    k_login = await client.post(
        "/api/v1/auth/pin",
        json={"restaurant_id": rid, "username": "chef1", "pin": "7418", "device_id": "kds-1"},
    )
    kitchen_hdr = {"Authorization": f"Bearer {k_login.json()['access_token']}"}

    tables = (await client.get("/api/v1/tables", headers=admin_hdr)).json()
    t1 = tables[0]

    forbidden_pre = await client.post(
        f"/api/v1/tables/{t1['id']}/prebook",
        headers=kitchen_hdr,
        json={"guest_name": "Should Fail"},
    )
    assert forbidden_pre.status_code == 403

    # Pre-book table T01
    pre_resp = await client.post(
        f"/api/v1/tables/{t1['id']}/prebook",
        headers=admin_hdr,
        json={"guest_name": "Rahul Sharma", "booking_time": "8:30 PM", "note": "Window seat"},
    )
    assert pre_resp.status_code == 200, pre_resp.text
    pre_tbl = pre_resp.json()
    assert pre_tbl["status"] == "preBooked"
    assert pre_tbl["pre_booked_guest_name"] == "Rahul Sharma"
    assert pre_tbl["pre_booked_time"] == "8:30 PM"
    assert pre_tbl["pre_booked_note"] == "Window seat"
    assert pre_tbl["pre_booked_by"] == "Dev Patel"
    assert pre_tbl["pre_booked_at"] is not None

    # Public QR menu reflects preBooked table_state
    pub_pre = (
        await client.get(f"/api/v1/public/r/{slug}/t/{t1['code']}?sig={t1['qr_sig']}")
    ).json()
    assert pub_pre["table_state"] == "preBooked"
    assert pub_pre["table"]["status"] == "preBooked"
    assert pub_pre["table"]["pre_booked_time"] == "8:30 PM"

    # Explicit clear resets table back to free
    clr_resp = await client.post(
        f"/api/v1/tables/{t1['id']}/prebook/clear",
        headers=admin_hdr,
    )
    assert clr_resp.status_code == 200, clr_resp.text
    clr_tbl = clr_resp.json()
    assert clr_tbl["status"] == "free"
    assert clr_tbl["pre_booked_guest_name"] == ""
    assert clr_tbl["pre_booked_at"] is None

    # Pre-book again and open session -> pre-booking fields auto-clear
    pre_resp2 = await client.post(
        f"/api/v1/tables/{t1['id']}/prebook",
        headers=admin_hdr,
        json={"guest_name": "Neha Shah", "booking_time": "9:00 PM", "note": "Birthday"},
    )
    assert pre_resp2.status_code == 200

    open_resp = await client.post(
        f"/api/v1/tables/{t1['id']}/open",
        headers=admin_hdr,
        json={"guest_count": 4},
    )
    assert open_resp.status_code == 200, open_resp.text
    opened_tbl = open_resp.json()["table"]
    assert opened_tbl["status"] == "activeSession"
    assert opened_tbl["pre_booked_guest_name"] == ""
    assert opened_tbl["pre_booked_time"] == ""
    assert opened_tbl["pre_booked_note"] == ""
    assert opened_tbl["pre_booked_by"] == ""
    assert opened_tbl["pre_booked_at"] is None

    # Reject pre-book while active session is open (409)
    busy_pre = await client.post(
        f"/api/v1/tables/{t1['id']}/prebook",
        headers=admin_hdr,
        json={"guest_name": "Late Walk-in"},
    )
    assert busy_pre.status_code == 409

    # Verify audit logs & sync events recorded
    async with with_tenant(app_instance.state.session_maker, uuid.UUID(rid)) as db:
        actions = (await db.execute(select(AuditLog.action))).scalars().all()
        assert "TABLE_PREBOOKED" in actions
        assert "TABLE_PREBOOK_CLEARED" in actions
        tbl_events = (
            await db.execute(select(SyncEvent).where(SyncEvent.event_type == "TABLE_UPDATED"))
        ).scalars().all()
        assert len(tbl_events) >= 3


@pytest.mark.asyncio
async def test_forgot_password_otp_attempts_confirm_and_token_revocation(
    client: AsyncClient,
    app_instance: Any,
) -> None:
    suffix = uuid.uuid4().hex[:6]
    email = f"reset.{suffix}@dawatos.in"
    old_pw = "InitialSecret#2026"
    new_pw = "RotatedSecret#2026"

    reg = (
        await client.post(
            "/api/v1/public/register",
            json={
                "restaurant_name": f"Reset Cafe {suffix}",
                "owner_name": "Priya Patel",
                "email": email,
                "phone": "+919825030303",
                "password": old_pw,
                "pin": "6482",
            },
        )
    ).json()
    rid = uuid.UUID(reg["restaurant"]["id"])
    old_access = reg["access_token"]
    old_refresh = reg["refresh_token"]

    # 1. Unknown email still returns generic 200 (no enumeration)
    with patch.object(
        password_reset_router.email_sender,
        "send_password_reset_otp",
        new=AsyncMock(return_value=True),
    ) as mock_send:
        unknown_resp = await client.post(
            "/api/v1/public/password-reset/request",
            headers={"X-Forwarded-For": "203.0.113.10"},
            json={"email": f"nobody.{suffix}@dawatos.in"},
        )
        assert unknown_resp.status_code == 200
        assert "If an owner account exists" in unknown_resp.json()["message"]
        mock_send.assert_not_awaited()

    rate_limiter.reset_memory()

    # 2. Request OTP for active owner -> captures 6-digit OTP via mocked EmailSender
    captured_otps: list[str] = []

    async def _capture_otp(
        *, to_email: str, otp: str, restaurant_name: str, settings: Settings
    ) -> bool:
        captured_otps.append(otp)
        return True

    with patch.object(
        password_reset_router.email_sender,
        "send_password_reset_otp",
        side_effect=_capture_otp,
    ):
        req_resp = await client.post(
            "/api/v1/public/password-reset/request",
            headers={"X-Forwarded-For": "203.0.113.11"},
            json={"email": email},
        )
        assert req_resp.status_code == 200
        assert len(captured_otps) == 1
        otp1 = captured_otps[0]
        assert len(otp1) == 6 and otp1.isdigit()

        # 3. 5 wrong attempts lock that OTP row (429 on 5th failure + subsequent tries)
        wrong_otp = "000000" if otp1 != "000000" else "999999"
        for idx in range(4):
            bad_confirm = await client.post(
                "/api/v1/public/password-reset/confirm",
                json={"email": email, "otp": wrong_otp, "new_password": new_pw},
            )
            assert bad_confirm.status_code == 400, f"Try {idx}: {bad_confirm.text}"

        fifth_confirm = await client.post(
            "/api/v1/public/password-reset/confirm",
            json={"email": email, "otp": wrong_otp, "new_password": new_pw},
        )
        assert fifth_confirm.status_code == 429

        # Even valid otp1 must now be rejected after 5 failed attempts
        locked_confirm = await client.post(
            "/api/v1/public/password-reset/confirm",
            json={"email": email, "otp": otp1, "new_password": new_pw},
        )
        assert locked_confirm.status_code == 429

        # 4. Rate limit (3 req / 15 min per email / IP) blocks 4th request
        r2 = await client.post(
            "/api/v1/public/password-reset/request",
            headers={"X-Forwarded-For": "203.0.113.12"},
            json={"email": email},
        )
        assert r2.status_code == 200
        otp2 = captured_otps[-1]

        r3 = await client.post(
            "/api/v1/public/password-reset/request",
            headers={"X-Forwarded-For": "203.0.113.13"},
            json={"email": email},
        )
        assert r3.status_code == 200
        otp3 = captured_otps[-1]

        r4_email_limited = await client.post(
            "/api/v1/public/password-reset/request",
            headers={"X-Forwarded-For": "203.0.113.14"},
            json={"email": email},
        )
        assert r4_email_limited.status_code == 429

    # 5. Confirm with latest valid OTP -> resets password, revokes tokens & disconnects WS
    with patch.object(
        password_reset_router.ws_hub,
        "disconnect_staff_by_user",
        new=AsyncMock(return_value=None),
    ) as mock_ws_dc:
        ok_confirm = await client.post(
            "/api/v1/public/password-reset/confirm",
            json={"email": email, "otp": otp3, "new_password": new_pw},
        )
        assert ok_confirm.status_code == 200, ok_confirm.text
        mock_ws_dc.assert_awaited_once()

    # Cannot replay already-used otp3 or superseded otp2
    replay = await client.post(
        "/api/v1/public/password-reset/confirm",
        json={"email": email, "otp": otp3, "new_password": "AnotherPassword#1"},
    )
    assert replay.status_code == 400
    superseded = await client.post(
        "/api/v1/public/password-reset/confirm",
        json={"email": email, "otp": otp2, "new_password": "AnotherPassword#1"},
    )
    assert superseded.status_code == 400

    # Old access token & old refresh token are immediately revoked
    old_cfg = await client.get(
        "/api/v1/config", headers={"Authorization": f"Bearer {old_access}"}
    )
    assert old_cfg.status_code == 401

    old_ref = await client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": old_refresh},
    )
    assert old_ref.status_code == 401

    # Old password fails, new password succeeds immediately
    old_pw_login = await client.post(
        "/api/v1/auth/owner-login",
        json={"email": email, "password": old_pw, "device_id": "pc-reset-test"},
    )
    assert old_pw_login.status_code == 401

    new_pw_login = await client.post(
        "/api/v1/auth/owner-login",
        json={"email": email, "password": new_pw, "device_id": "pc-reset-test"},
    )
    assert new_pw_login.status_code == 200, new_pw_login.text

    async with with_tenant(app_instance.state.session_maker, rid) as db:
        actions = (await db.execute(select(AuditLog.action))).scalars().all()
        assert "PASSWORD_RESET_COMPLETED" in actions


@pytest.mark.asyncio
async def test_db_pruning_deletes_only_expired_ephemeral_records(
    client: AsyncClient,
    app_instance: Any,
    test_settings: Settings,
) -> None:
    suffix = uuid.uuid4().hex[:6]
    reg = (
        await client.post(
            "/api/v1/public/register",
            json={
                "restaurant_name": f"Prune Bistro {suffix}",
                "owner_name": "Prune Owner",
                "email": f"prune.{suffix}@dawatos.in",
                "phone": "+919825040404",
                "password": "PruneSecret#2026",
                "pin": "5917",
            },
        )
    ).json()
    rid = uuid.UUID(reg["restaurant"]["id"])
    owner_id = uuid.UUID(reg["owner"]["id"])
    maker = app_instance.state.session_maker

    now = datetime.now(UTC)
    old_sync_id: int
    fresh_sync_id: int
    old_rt_exp = uuid.uuid4()
    old_rt_rev = uuid.uuid4()
    fresh_rt = uuid.uuid4()
    old_qr_id = uuid.uuid4()
    fresh_qr_id = uuid.uuid4()
    bill_id = uuid.uuid4()
    old_sv_id = uuid.uuid4()
    fresh_sv_id = uuid.uuid4()

    # Seed expired & fresh rows
    async with with_public_lookup(maker) as pub_db:
        pub_db.add_all(
            [
                SignupVerification(
                    id=old_sv_id,
                    email=f"old.{suffix}@example.in",
                    otp_hash="h",
                    purpose="reset_password",
                    expires_at=now - timedelta(days=3),
                    created_at=now - timedelta(days=3),
                ),
                SignupVerification(
                    id=fresh_sv_id,
                    email=f"fresh.{suffix}@example.in",
                    otp_hash="h",
                    purpose="reset_password",
                    expires_at=now + timedelta(minutes=10),
                    created_at=now,
                ),
            ]
        )

    async with with_tenant(maker, rid) as db:
        old_ev = SyncEvent(
            restaurant_id=rid,
            event_type="TABLE_UPDATED",
            audience="all_tenant",
            payload={},
            created_at=now - timedelta(days=9),
        )
        fresh_ev = SyncEvent(
            restaurant_id=rid,
            event_type="TABLE_UPDATED",
            audience="all_tenant",
            payload={},
            created_at=now - timedelta(days=1),
        )
        db.add_all([old_ev, fresh_ev])
        await db.flush()
        old_sync_id = old_ev.event_seq
        fresh_sync_id = fresh_ev.event_seq

        db.add_all(
            [
                RefreshToken(
                    jti=old_rt_exp,
                    family_id=uuid.uuid4(),
                    restaurant_id=rid,
                    user_id=owner_id,
                    device_id="d1",
                    token_hash="h1",
                    expires_at=now - timedelta(days=15),
                ),
                RefreshToken(
                    jti=old_rt_rev,
                    family_id=uuid.uuid4(),
                    restaurant_id=rid,
                    user_id=owner_id,
                    device_id="d2",
                    token_hash="h2",
                    expires_at=now + timedelta(days=5),
                    revoked_at=now - timedelta(days=15),
                ),
                RefreshToken(
                    jti=fresh_rt,
                    family_id=uuid.uuid4(),
                    restaurant_id=rid,
                    user_id=owner_id,
                    device_id="d3",
                    token_hash="h3",
                    expires_at=now + timedelta(days=5),
                ),
            ]
        )

        # Create a session and table for PendingQrOrder FKs
        tables_resp = await client.get(
            "/api/v1/tables", headers={"Authorization": f"Bearer {reg['access_token']}"}
        )
        tables = tables_resp.json()
        t_id = uuid.UUID(tables[0]["id"])
        open_resp = (
            await client.post(
                f"/api/v1/tables/{t_id}/open",
                headers={"Authorization": f"Bearer {reg['access_token']}"},
                json={"guest_count": 2},
            )
        ).json()
        sid = uuid.UUID(open_resp["session"]["session_id"])

        db.add_all(
            [
                PendingQrOrder(
                    id=old_qr_id,
                    restaurant_id=rid,
                    idempotency_key=uuid.uuid4(),
                    session_id=sid,
                    table_id=t_id,
                    table_code="T01",
                    items=[],
                    estimated_total=Decimal("100.00"),
                    status="expired",
                    expires_at=now - timedelta(days=8),
                ),
                PendingQrOrder(
                    id=fresh_qr_id,
                    restaurant_id=rid,
                    idempotency_key=uuid.uuid4(),
                    session_id=sid,
                    table_id=t_id,
                    table_code="T01",
                    items=[],
                    estimated_total=Decimal("100.00"),
                    status="pending",
                    expires_at=now + timedelta(minutes=20),
                ),
                Bill(
                    id=bill_id,
                    restaurant_id=rid,
                    idempotency_key=uuid.uuid4(),
                    bill_number=f"PG-PRUNE-{suffix}",
                    origin_mode="cloud",
                    order_type="directCounter",
                    items=[],
                    subtotal=Decimal("100.00"),
                    grand_total=Decimal("105.00"),
                    payment_mode="cash",
                    created_by_user_id=str(owner_id),
                    created_by_name="Prune Owner",
                    created_at=now - timedelta(days=400),
                ),
            ]
        )

    counts = await prune_expired_records(maker, test_settings, now=now)
    assert counts["sync_events"] >= 1
    assert counts["refresh_tokens"] >= 2
    assert counts["pending_qr_orders"] >= 1
    assert counts["signup_verifications"] >= 1

    async with with_public_lookup(maker) as pub_db:
        sv_ids = set((await pub_db.execute(select(SignupVerification.id))).scalars().all())
        assert old_sv_id not in sv_ids
        assert fresh_sv_id in sv_ids

    async with with_tenant(maker, rid) as db:
        sync_ids = set((await db.execute(select(SyncEvent.event_seq))).scalars().all())
        assert old_sync_id not in sync_ids
        assert fresh_sync_id in sync_ids

        rt_ids = set((await db.execute(select(RefreshToken.jti))).scalars().all())
        assert old_rt_exp not in rt_ids
        assert old_rt_rev not in rt_ids
        assert fresh_rt in rt_ids

        qr_ids = set((await db.execute(select(PendingQrOrder.id))).scalars().all())
        assert old_qr_id not in qr_ids
        assert fresh_qr_id in qr_ids

        # Financial records are NEVER pruned
        bill_ids = set((await db.execute(select(Bill.id))).scalars().all())
        assert bill_id in bill_ids


@pytest.mark.asyncio
async def test_redis_cors_invalidation_and_local_20s_ttl_fallback() -> None:
    cache = DynamicCorsOriginCache()
    assert cache.ttl_seconds == 20.0
    cache._expires_at = 999999999.0
    await cache.invalidate_all()
    assert cache._expires_at == 0.0

    fake_redis = MagicMock()
    fake_redis.publish = AsyncMock(return_value=1)
    cache.set_redis(fake_redis)
    assert cache.ttl_seconds == 60.0
    cache._expires_at = 999999999.0
    await cache.invalidate_all()
    assert cache._expires_at == 0.0
    fake_redis.publish.assert_awaited_once_with(
        CORS_INVALIDATE_CHANNEL,
        json.dumps({"type": "CORS_INVALIDATE"}),
    )

    # Verify WsHub subscriber invalidates global dynamic_cors_cache on CORS_INVALIDATE pmessage
    hub = WsHub()
    dynamic_cors_cache._expires_at = 999999999.0

    class _FakePubSub:
        async def psubscribe(self, *patterns: str) -> None:
            _ = patterns

        async def punsubscribe(self, *patterns: str) -> None:
            _ = patterns

        async def close(self) -> None:
            return None

        async def listen(self) -> Any:
            yield {
                "type": "pmessage",
                "channel": CORS_INVALIDATE_CHANNEL,
                "data": json.dumps({"type": "CORS_INVALIDATE"}),
            }

    fake_sub_redis = MagicMock()
    fake_sub_redis.pubsub.return_value = _FakePubSub()
    await hub._redis_subscriber_loop(fake_sub_redis)
    assert dynamic_cors_cache._expires_at == 0.0
