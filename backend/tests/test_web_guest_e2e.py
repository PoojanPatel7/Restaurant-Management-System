from __future__ import annotations

import asyncio
import json
import os
import re
import socket
import uuid
from pathlib import Path
from typing import Any

import pytest
import uvicorn
from httpx import AsyncClient
from playwright.async_api import ConsoleMessage, async_playwright

from tests.conftest import login_staff

WEB_GUEST_DIR = Path(__file__).resolve().parents[2] / "web_guest"


def _free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def _browser_executable() -> str | None:
    candidates = [
        r"C:\Program Files\Google\Chrome\Application\chrome.exe",
        r"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe",
        r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
        r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
    ]
    for path in candidates:
        if os.path.exists(path):
            return path
    return None


class _NoSignalServer(uvicorn.Server):
    def install_signal_handlers(self) -> None:
        return None


async def _start_uvicorn(app_instance: Any) -> tuple[int, _NoSignalServer, asyncio.Task[None]]:
    port = _free_port()
    config = uvicorn.Config(
        app_instance,
        host="127.0.0.1",
        port=port,
        log_level="warning",
        lifespan="off",
    )
    server = _NoSignalServer(config)
    task = asyncio.create_task(server.serve())
    deadline = asyncio.get_running_loop().time() + 5.0
    while not server.started:  # noqa: ASYNC110
        if asyncio.get_running_loop().time() > deadline:
            raise TimeoutError("Test uvicorn server did not start in time")
        await asyncio.sleep(0.05)
    return port, server, task


@pytest.mark.asyncio
async def test_web_guest_strict_csp_assets_and_xss_neutralization(
    app_instance: Any,
    client: AsyncClient,
    seeded_tenants: dict[str, dict[str, Any]],
) -> None:
    rid = seeded_tenants["a"]["restaurant_id"]
    slug = seeded_tenants["a"]["slug"]
    admin_tok, _ = await login_staff(
        client, restaurant_id=rid, username="admin", pin="1234", device_id="admin-csp"
    )

    menu_resp = (
        await client.get("/api/v1/menu", headers={"Authorization": f"Bearer {admin_tok}"})
    ).json()
    cat_id = menu_resp["categories"][0]["id"]

    # Inject classic XSS vector into menu item name & description
    xss_payload = '<img src=x onerror="window.__pg_xss_fired=1">'
    create_item = await client.post(
        "/api/v1/menu",
        json={
            "category_id": cat_id,
            "name": f"XSS-Dish {xss_payload}",
            "description": f"Chef special {xss_payload}",
            "price": 240.0,
            "gst_percent": 5.0,
            "dietary_type": "veg",
            "is_available": True,
        },
        headers={"Authorization": f"Bearer {admin_tok}"},
    )
    assert create_item.status_code == 200

    tables = (
        await client.get("/api/v1/tables", headers={"Authorization": f"Bearer {admin_tok}"})
    ).json()
    t01 = next(t for t in tables if t["code"] == "T01")
    sig = t01["qr_sig"]

    # 1. Verify strict CSP headers & zero inline HTML attributes/scripts
    html_resp = await client.get(f"/r/{slug}/t/T01?sig={sig}")
    assert html_resp.status_code == 200
    csp = html_resp.headers.get("content-security-policy", "")
    assert "script-src 'self'" in csp
    assert "style-src 'self'" in csp
    assert "'unsafe-inline'" not in csp
    assert "'unsafe-eval'" not in csp
    assert "frame-ancestors 'none'" in csp
    assert html_resp.headers.get("x-content-type-options") == "nosniff"
    assert not re.search(r"\son\w+\s*=", html_resp.text, flags=re.IGNORECASE)
    assert not re.search(r"\sstyle\s*=", html_resp.text, flags=re.IGNORECASE)

    # 2. Verify guest assets & path traversal protection
    for asset, ctype in [
        ("theme-init.js", "javascript"),
        ("styles.css", "text/css"),
        ("qr.js", "javascript"),
        ("app.js", "javascript"),
    ]:
        ar = await client.get(f"/guest-assets/{asset}")
        assert ar.status_code == 200
        assert ctype in ar.headers.get("content-type", "")
    trav = await client.get("/guest-assets/%2e%2e%2fbackend%2f.env")
    assert trav.status_code == 404

    # 3. Verify real headless Chromium enforces CSP cleanly with zero XSS & works across F5 reload
    port, server, task = await _start_uvicorn(app_instance)
    try:
        async with async_playwright() as p:
            exe = _browser_executable()
            browser = await p.chromium.launch(executable_path=exe, headless=True)
            context = await browser.new_context()
            page = await context.new_page()

            csp_violations: list[str] = []
            page_errors: list[str] = []
            console_errors: list[str] = []

            await page.add_init_script(
                "window.__cspList = [];"
                "document.addEventListener('securitypolicyviolation', function(e) {"
                "  window.__cspList.push(e.violatedDirective + ':' + e.blockedURI);"
                "});"
            )
            page.on("pageerror", lambda err: page_errors.append(str(err)))

            def _on_console(msg: ConsoleMessage) -> None:
                if msg.type == "error":
                    console_errors.append(msg.text)

            page.on("console", _on_console)

            await page.goto(f"http://127.0.0.1:{port}/r/{slug}/t/T01?sig={sig}")
            await page.locator(".dish-name", has_text="XSS-Dish").wait_for(timeout=5000)

            # Confirm ?sig= was stripped cleanly from address bar
            assert "sig=" not in page.url
            # Confirm zero XSS execution and literal escaped text visible
            assert await page.evaluate("window.__pg_xss_fired === undefined") is True
            assert await page.locator("img[onerror]").count() == 0

            # Confirm reload works cleanly using HttpOnly pg_tbl_ctx cookie after ?sig= stripped
            await page.reload()
            await page.locator(".dish-name", has_text="XSS-Dish").wait_for(timeout=5000)

            csp_violations = await page.evaluate("window.__cspList")
            assert csp_violations == []
            assert page_errors == []
            assert console_errors == []
            await browser.close()
    finally:
        server.should_exit = True
        server.force_exit = True
        try:
            await asyncio.wait_for(task, timeout=5.0)
        except TimeoutError:
            task.cancel()
            await asyncio.gather(task, return_exceptions=True)


@pytest.mark.asyncio
async def test_web_guest_browser_e2e_browse_pin_review_cancel_dispatch_and_settlement(
    app_instance: Any,
    client: AsyncClient,
    seeded_tenants: dict[str, dict[str, Any]],
) -> None:
    rid = seeded_tenants["a"]["restaurant_id"]
    slug = seeded_tenants["a"]["slug"]
    admin_tok, _ = await login_staff(
        client, restaurant_id=rid, username="admin", pin="1234", device_id="admin-e2e"
    )
    kitchen_tok, _ = await login_staff(
        client, restaurant_id=rid, username="kitchen", pin="4444", device_id="kds-e2e"
    )

    tables = (
        await client.get("/api/v1/tables", headers={"Authorization": f"Bearer {admin_tok}"})
    ).json()
    t01 = next(t for t in tables if t["code"] == "T01")
    t01_id = t01["id"]
    sig = t01["qr_sig"]

    port, server, task = await _start_uvicorn(app_instance)
    try:
        async with async_playwright() as p:
            exe = _browser_executable()
            browser = await p.chromium.launch(executable_path=exe, headless=True)
            context = await browser.new_context()
            page = await context.new_page()

            page_errors: list[str] = []
            order_requests: list[dict[str, Any]] = []
            await page.add_init_script(
                "window.__cspList = [];"
                "document.addEventListener('securitypolicyviolation', function(e) {"
                "  window.__cspList.push(e.violatedDirective);"
                "});"
            )
            page.on("pageerror", lambda err: page_errors.append(str(err)))

            def _track_req(req: Any) -> None:
                if req.method == "POST" and req.url.endswith("/orders"):
                    try:
                        body = json.loads(req.post_data or "{}")
                    except Exception:
                        body = {}
                    order_requests.append({"url": req.url, "body": body})

            page.on("request", _track_req)

            # 1. Browse-First Mode on vacant table + localStorage cart persistence
            await page.goto(f"http://127.0.0.1:{port}/r/{slug}/t/T01?sig={sig}")
            await page.locator("#connLabel", has_text="Available").wait_for(timeout=5000)

            paneer_add = page.locator(
                '.dish-card:has-text("Charcoal Paneer Tikka") [data-add-item]'
            )
            await paneer_add.click()
            # Customizable item -> add per-item note & complete variant/add-on modal
            await page.locator("#modalNoteInput").fill("Extra crispy")
            await page.locator("#modalConfirmBtn").click()
            await page.locator("#stickyCartBtn").wait_for(timeout=5000)
            await page.locator("#stickyCartBtn").click()
            await page.locator("#generateOrderQrBtn").wait_for(timeout=5000)
            assert len(order_requests) == 0

            # Reload browser -> cart persisted in localStorage!
            await page.reload()
            await page.locator("#stickyCartBtn").wait_for(timeout=5000)
            assert await page.locator("#stickyCartBtn").inner_text()

            # 2. Staff opens Table T01 -> browser auto-updates over /ws/public!
            open_resp = await client.post(
                f"/api/v1/tables/{t01_id}/open",
                json={"guest_count": 3},
                headers={"Authorization": f"Bearer {admin_tok}"},
            )
            assert open_resp.status_code == 200
            opened_data = open_resp.json()
            table_pin = opened_data["session"]["table_pin"]
            session_id = opened_data["session"]["session_id"]

            await page.locator("#connLabel", has_text="Table Open").wait_for(timeout=5000)

            # 3. Click sticky cart bar -> enter optional note -> tap PIN unlock (no auto-submit!)
            await page.locator("#stickyCartBtn").click()
            await page.locator("#tableNoteInput").fill("Less spicy please")
            await page.locator('[data-action="open-pin"]').click()
            await page.locator("#pinDialogTitle").wait_for(timeout=5000)

            # Wrong PIN first -> inline error
            for digit in "0000":
                await page.locator(f'[data-pin-key="{digit}"]').click()
            await page.locator("#pinErrorMsg", has_text="Incorrect").wait_for(timeout=5000)
            assert len(order_requests) == 0

            # Correct 4-digit PIN -> sets HttpOnly cookie & opens Check Your Order (never auto)
            for digit in table_pin:
                await page.locator(f'[data-pin-key="{digit}"]').click()
            await page.locator("#reviewDialogTitle", has_text="Check Your Order").wait_for(
                timeout=5000
            )
            await page.locator(
                "text=Once sent to the kitchen, orders cannot be cancelled"
            ).wait_for(timeout=3000)
            # Sticky footer button stays visible above the fold inside the viewport
            confirm_box = await page.locator("#reviewConfirmBtn").bounding_box()
            vp = page.viewport_size or {"height": 720}
            assert confirm_box is not None
            assert (confirm_box["y"] + confirm_box["height"]) <= vp["height"]
            assert len(order_requests) == 0

            # 4. Inline review edit + 7s countdown + Cancel & Edit abort
            await page.locator('[data-rev-key][data-delta="1"]').first.click()
            await page.locator("#reviewConfirmBtn").click()

            await page.locator("#undoProgressBar").wait_for(timeout=3000)
            await asyncio.sleep(1.1)
            assert len(order_requests) == 0  # Still in 7s grace window!

            # Cancel & Edit returns cleanly to Check Your Order without sending anything
            await page.locator("#undoCancelBtn").click()
            await page.locator("#reviewDialogTitle", has_text="Check Your Order").wait_for(
                timeout=3000
            )
            await asyncio.sleep(0.4)
            assert len(order_requests) == 0

            # 5. Let natural 7-second countdown auto-dispatch order -> Live KOT Tracker
            await page.locator('[data-rev-key][data-delta="1"]').first.click()  # qty -> 3
            await page.locator("#reviewConfirmBtn").click()
            await page.locator("#undoProgressBar").wait_for(timeout=3000)

            await page.locator(".kot-num", has_text="KOT-0001").wait_for(timeout=10000)
            await page.locator(".kot-card .cart-item-note", has_text="Extra crispy").wait_for(
                timeout=5000
            )
            assert len(order_requests) == 1
            sent_body = order_requests[0]["body"]
            uuid.UUID(sent_body["idempotency_key"])
            assert sent_body["note"] == "Less spicy please"
            assert sent_body["items"][0]["qty"] == 3

            # Verify live KOT update over /ws/public when kitchen moves ticket -> preparing
            kots_list = (
                await client.get("/api/v1/kots", headers={"Authorization": f"Bearer {admin_tok}"})
            ).json()
            kot_id = kots_list[0]["id"]
            st_resp = await client.post(
                f"/api/v1/kots/{kot_id}/status",
                json={"status": "preparing"},
                headers={"Authorization": f"Bearer {kitchen_tok}"},
            )
            assert st_resp.status_code == 200
            await page.locator(".kot-card .badge", has_text="Preparing").wait_for(timeout=5000)

            # 6. Round 2 repeat order -> cart continues directly into Check Your Order -> Send Now
            await page.locator('[data-action="order-more"]').click()
            await page.locator(
                '.dish-card:has-text("Artisan Espresso Tonic") [data-add-item]'
            ).click()
            await page.locator("#stickyCartBtn").click()
            await page.locator("#cartContinueBtn").click()
            await page.locator("#reviewDialogTitle", has_text="Check Your Order").wait_for(
                timeout=5000
            )
            await page.locator("#reviewConfirmBtn").click()
            await page.locator("#undoSendNowBtn").click()
            await page.locator(".kot-num", has_text="KOT-0002").wait_for(timeout=5000)
            assert len(order_requests) == 2

            # 7. Settlement -> Digital Receipt Screen + Post-Settlement 401 Cookie Revocation
            bill_resp = await client.post(
                "/api/v1/bills",
                json={
                    "idempotency_key": str(uuid.uuid4()),
                    "order_type": "table",
                    "session_id": session_id,
                    "payment_mode": "upi",
                },
                headers={"Authorization": f"Bearer {admin_tok}"},
            )
            assert bill_resp.status_code == 201
            bill_number = bill_resp.json()["bill_number"]

            await page.locator(".receipt-title", has_text="Session Settled").wait_for(timeout=5000)
            await page.locator(".badge", has_text=bill_number).wait_for(timeout=5000)
            await page.locator("text=UPI").wait_for(timeout=5000)

            # Verify old guest session cookie is immediately revoked (401) from browser context
            revoked_status = await page.evaluate(
                """async (sid) => {
                    const r = await fetch(
                        '/api/v1/public/sessions/' + sid,
                        {credentials: 'same-origin'}
                    );
                    return r.status;
                }""",
                session_id,
            )
            assert revoked_status == 401

            revoked_post = await page.evaluate(
                """async (args) => {
                    const r = await fetch('/api/v1/public/sessions/' + args.sid + '/orders', {
                        method: 'POST',
                        credentials: 'same-origin',
                        headers: {'Content-Type': 'application/json'},
                        body: JSON.stringify({
                            idempotency_key: args.idem,
                            items: [{menuItemId: args.itemId, qty: 1}],
                            note: ''
                        })
                    });
                    return r.status;
                }""",
                {
                    "sid": session_id,
                    "idem": str(uuid.uuid4()),
                    "itemId": sent_body["items"][0]["menuItemId"],
                },
            )
            assert revoked_post == 401

            csp_violations = await page.evaluate("window.__cspList")
            assert csp_violations == []
            assert page_errors == []
            await browser.close()
    finally:
        server.should_exit = True
        server.force_exit = True
        try:
            await asyncio.wait_for(task, timeout=5.0)
        except TimeoutError:
            task.cancel()
            await asyncio.gather(task, return_exceptions=True)


@pytest.mark.asyncio
async def test_web_guest_cross_origin_cloudflare_query_mode_e2e(
    app_instance: Any,
    client: AsyncClient,
    seeded_tenants: dict[str, dict[str, Any]],
) -> None:
    """Verify the static `web_guest/` bundle running on a separate origin (Cloudflare Pages
    simulation via localhost:<cf_port>) works end-to-end against FastAPI on a different port
    using `?r=slug&t=code&sig=...`, `sessionStorage` `guest_token` Bearer auth, `prepTags`,
    and dynamic CORS."""
    from fastapi import FastAPI
    from fastapi.responses import FileResponse, JSONResponse

    rid = seeded_tenants["a"]["restaurant_id"]
    slug = seeded_tenants["a"]["slug"]
    admin_tok, _ = await login_staff(
        client, restaurant_id=rid, username="admin", pin="1234", device_id="admin-cf-e2e"
    )

    api_port, api_server, api_task = await _start_uvicorn(app_instance)
    cf_port = _free_port()
    cf_origin = f"http://127.0.0.1:{cf_port}"

    # Register the static site origin via dynamic CORS cache
    from app.core.cors_cache import dynamic_cors_cache
    from app.db.models import Restaurant
    from app.db.session import with_tenant

    async with with_tenant(app_instance.state.session_maker, rid) as db:
        from sqlalchemy import select

        rest = (
            await db.execute(select(Restaurant).where(Restaurant.id == uuid.UUID(rid)))
        ).scalar_one()
        rest.menu_url_mode = "custom_cloudflare"
        rest.allowed_menu_origins = [cf_origin]
    dynamic_cors_cache.invalidate()

    cf_app = FastAPI()

    @cf_app.get("/")
    async def cf_index() -> FileResponse:
        return FileResponse(WEB_GUEST_DIR / "index.html", media_type="text/html; charset=utf-8")

    @cf_app.get("/config.json")
    async def cf_config() -> JSONResponse:
        return JSONResponse(
            {
                "apiBaseUrl": f"http://127.0.0.1:{api_port}",
                "restaurantSlug": slug,
                "brandName": "Bistro Alpha Cloud",
            }
        )

    @cf_app.get("/{asset}")
    async def cf_asset(asset: str) -> FileResponse:
        media = (
            "text/css; charset=utf-8"
            if asset.endswith(".css")
            else "application/javascript; charset=utf-8"
        )
        return FileResponse(WEB_GUEST_DIR / asset, media_type=media)

    cf_cfg = uvicorn.Config(
        cf_app, host="127.0.0.1", port=cf_port, log_level="warning", lifespan="off"
    )
    cf_server = _NoSignalServer(cf_cfg)
    cf_task = asyncio.create_task(cf_server.serve())
    deadline = asyncio.get_running_loop().time() + 5.0
    while not cf_server.started:  # noqa: ASYNC110
        if asyncio.get_running_loop().time() > deadline:
            raise TimeoutError("CF static server did not start")
        await asyncio.sleep(0.05)

    try:
        tables = (
            await client.get("/api/v1/tables", headers={"Authorization": f"Bearer {admin_tok}"})
        ).json()
        t02 = next(t for t in tables if t["code"] == "T02")
        sig = t02["qr_sig"]

        open_resp = await client.post(
            f"/api/v1/tables/{t02['id']}/open",
            json={"guest_count": 2},
            headers={"Authorization": f"Bearer {admin_tok}"},
        )
        assert open_resp.status_code == 200
        table_pin = open_resp.json()["session"]["table_pin"]
        session_id = open_resp.json()["session"]["session_id"]

        async with async_playwright() as p:
            exe = _browser_executable()
            browser = await p.chromium.launch(executable_path=exe, headless=True)
            context = await browser.new_context()
            page = await context.new_page()
            page_errors: list[str] = []
            page.on("pageerror", lambda err: page_errors.append(str(err)))

            await page.goto(f"{cf_origin}/?r={slug}&t=T02&sig={sig}")
            await page.locator("#connLabel", has_text="Table Open").wait_for(timeout=5000)
            assert "sig=" not in page.url
            assert "r=" in page.url and "t=T02" in page.url

            # Add beverage + food item, pick prepTags in cart, then unlock via 4-digit PIN
            await page.locator(
                '.dish-card:has-text("Artisan Espresso Tonic") [data-add-item]'
            ).click()
            await page.locator(
                '.dish-card:has-text("Charcoal Paneer Tikka") [data-add-item]'
            ).click()
            await page.locator("#modalConfirmBtn").click()
            await page.locator("#stickyCartBtn").click()

            # Verify beverage shows drink tags (Less Sugar) & NOT food tags, while Paneer shows Jain
            bev_row = page.locator('.cart-item-row:has-text("Artisan Espresso Tonic")')
            assert await bev_row.locator('[data-tag="Less Sugar"]').count() == 1
            assert await bev_row.locator('[data-tag="Extra Spicy"]').count() == 0
            assert await bev_row.locator('[data-tag="Jain"]').count() == 0

            await bev_row.locator('[data-tag="Less Sugar"]').click()
            await page.locator('[data-cart-tag-key][data-tag="Jain"]').first.click()
            await page.locator('[data-action="open-pin"]').click()
            await page.locator("#pinDialogTitle").wait_for(timeout=5000)
            for digit in table_pin:
                await page.locator(f'[data-pin-key="{digit}"]').click()

            await page.locator("#reviewDialogTitle", has_text="Check Your Order").wait_for(
                timeout=5000
            )
            await page.locator("#reviewConfirmBtn").click()
            await page.locator("#undoSendNowBtn").click()

            await page.locator(".kot-num", has_text="KOT-0001").wait_for(timeout=5000)
            await page.locator(".kot-card", has_text="Jain").wait_for(timeout=5000)
            await page.locator(".kot-card", has_text="Less Sugar").wait_for(timeout=5000)

            # Settle bill -> closes session & triggers post-settlement revocation
            bill_resp = await client.post(
                "/api/v1/bills",
                json={
                    "idempotency_key": str(uuid.uuid4()),
                    "order_type": "table",
                    "session_id": session_id,
                    "payment_mode": "cash",
                },
                headers={"Authorization": f"Bearer {admin_tok}"},
            )
            assert bill_resp.status_code == 201
            await page.locator(".receipt-title", has_text="Session Settled").wait_for(
                timeout=5000
            )
            assert page_errors == []
            await browser.close()
    finally:
        for srv, tsk in ((cf_server, cf_task), (api_server, api_task)):
            srv.should_exit = True
            srv.force_exit = True
            try:
                await asyncio.wait_for(tsk, timeout=5.0)
            except TimeoutError:
                tsk.cancel()
                await asyncio.gather(tsk, return_exceptions=True)


@pytest.mark.asyncio
async def test_web_guest_config_slug_sig_ws_auth_frame_and_pin_input(
    app_instance: Any,
    client: AsyncClient,
    seeded_tenants: dict[str, dict[str, Any]],
) -> None:
    from fastapi import FastAPI
    from fastapi.responses import FileResponse, JSONResponse

    rid = seeded_tenants["a"]["restaurant_id"]
    slug = seeded_tenants["a"]["slug"]
    admin_tok, _ = await login_staff(
        client, restaurant_id=rid, username="admin", pin="1234", device_id="admin-ws-auth"
    )

    api_port, api_server, api_task = await _start_uvicorn(app_instance)
    cf_port = _free_port()
    cf_origin = f"http://127.0.0.1:{cf_port}"

    from app.core.cors_cache import dynamic_cors_cache
    from app.db.models import Restaurant
    from app.db.session import with_tenant

    async with with_tenant(app_instance.state.session_maker, uuid.UUID(rid)) as db:
        from sqlalchemy import select

        rest = (
            await db.execute(select(Restaurant).where(Restaurant.id == uuid.UUID(rid)))
        ).scalar_one()
        rest.menu_url_mode = "custom_cloudflare"
        rest.allowed_menu_origins = [cf_origin]
    dynamic_cors_cache.invalidate()

    cf_app = FastAPI()

    @cf_app.get("/")
    async def cf_index() -> FileResponse:
        return FileResponse(WEB_GUEST_DIR / "index.html", media_type="text/html; charset=utf-8")

    @cf_app.get("/config.json")
    async def cf_config() -> JSONResponse:
        return JSONResponse(
            {
                "apiBaseUrl": f"http://127.0.0.1:{api_port}",
                "restaurantSlug": slug,
                "brandName": "Bistro Config Slug",
            }
        )

    @cf_app.get("/{asset}")
    async def cf_asset(asset: str) -> FileResponse:
        media = (
            "text/css; charset=utf-8"
            if asset.endswith(".css")
            else "application/javascript; charset=utf-8"
        )
        return FileResponse(WEB_GUEST_DIR / asset, media_type=media)

    cf_cfg = uvicorn.Config(
        cf_app, host="127.0.0.1", port=cf_port, log_level="warning", lifespan="off"
    )
    cf_server = _NoSignalServer(cf_cfg)
    cf_task = asyncio.create_task(cf_server.serve())
    deadline = asyncio.get_running_loop().time() + 5.0
    while not cf_server.started:  # noqa: ASYNC110
        if asyncio.get_running_loop().time() > deadline:
            raise TimeoutError("CF static server did not start")
        await asyncio.sleep(0.05)

    try:
        tables = (
            await client.get("/api/v1/tables", headers={"Authorization": f"Bearer {admin_tok}"})
        ).json()
        t04 = next(t for t in tables if t["code"] == "T04")
        sig = t04["qr_sig"]

        open_resp = await client.post(
            f"/api/v1/tables/{t04['id']}/open",
            json={"guest_count": 2},
            headers={"Authorization": f"Bearer {admin_tok}"},
        )
        assert open_resp.status_code == 200
        table_pin = open_resp.json()["session"]["table_pin"]
        session_id = open_resp.json()["session"]["session_id"]

        async with async_playwright() as p:
            exe = _browser_executable()
            browser = await p.chromium.launch(executable_path=exe, headless=True)
            context = await browser.new_context()
            page = await context.new_page()

            page_errors: list[str] = []
            ws_urls: list[str] = []
            ws_sent_frames: list[str] = []
            ws_recv_frames: list[str] = []
            page.on("pageerror", lambda err: page_errors.append(str(err)))

            def _on_ws(ws_obj: Any) -> None:
                ws_urls.append(ws_obj.url)
                ws_obj.on(
                    "framesent",
                    lambda payload: ws_sent_frames.append(str(payload)),
                )
                ws_obj.on(
                    "framereceived",
                    lambda payload: ws_recv_frames.append(str(payload)),
                )

            page.on("websocket", _on_ws)

            # Simulate initial Render Free 503 cold start once -> must keep #coldStartBanner & retry
            hit_count = {"n": 0}

            async def _cold_once(route: Any) -> None:
                if hit_count["n"] == 0 and route.request.method == "GET":
                    hit_count["n"] += 1
                    await route.fulfill(status=503, body="Service Waking Up")
                    return
                await route.continue_()

            await page.route(f"**/api/v1/public/r/{slug}/t/T04*", _cold_once)

            # Visit with ?t=T04&sig=... ONLY (restaurantSlug comes from /config.json)
            await page.goto(f"{cf_origin}/?t=T04&sig={sig}")
            await page.locator("#coldStartBanner:not(.hidden)").wait_for(timeout=4000)
            await page.locator("#connLabel", has_text="Table Open").wait_for(timeout=6000)
            await page.unroute(f"**/api/v1/public/r/{slug}/t/T04*", _cold_once)
            assert "sig=" not in page.url
            assert "t=T04" in page.url

            # Reload without ?sig= -> must still work using sessionStorage under config.json slug
            await page.reload()
            await page.locator("#connLabel", has_text="Table Open").wait_for(timeout=5000)

            # Add 1 item, open cart -> open PIN modal -> verify #pinDirectInput & toast
            await page.locator(
                '.dish-card:has-text("Artisan Espresso Tonic") [data-add-item]'
            ).click()
            await page.locator("#stickyCartBtn").click()
            await page.locator('[data-action="open-pin"]').click()
            await page.locator("#pinDialogTitle").wait_for(timeout=5000)
            dots_box = await page.locator(".pin-dots").bounding_box()
            pin_input = page.locator("#pinDirectInput")
            inp_box = await pin_input.bounding_box()
            assert dots_box is not None and inp_box is not None
            assert abs(inp_box["y"] - dots_box["y"]) <= 4
            assert await pin_input.evaluate("el => getComputedStyle(el).opacity") == "0"
            toast_top = await page.locator("#toastRoot").evaluate(
                "el => el.getBoundingClientRect().top"
            )
            assert toast_top > 300
            await pin_input.click()
            await page.keyboard.type(table_pin[:2])
            assert await page.locator(".pin-dots .pin-slot.filled").count() == 2
            assert (
                await page.evaluate("document.activeElement && document.activeElement.id")
                == "pinDirectInput"
            )
            await page.keyboard.type(table_pin[2:])

            await page.locator("#modeStripText", has_text="Table T04 session active").wait_for(
                timeout=5000
            )

            # Wait briefly for post-unlock WS reconnect + AUTH frame exchange
            for _ in range(25):
                if any('"AUTHENTICATED"' in f for f in ws_recv_frames):
                    break
                await asyncio.sleep(0.1)

            assert ws_urls, "Expected /ws/public connection"
            assert all("guest_token=" not in u for u in ws_urls), ws_urls
            assert any('"type":"AUTH"' in f and "guest_token" in f for f in ws_sent_frames), (
                ws_sent_frames
            )
            assert any('"type":"AUTHENTICATED"' in f for f in ws_recv_frames), ws_recv_frames

            # Complete pending cart review that auto-opened on PIN unlock
            await page.locator("#reviewDialogTitle", has_text="Check Your Order").wait_for(
                timeout=5000
            )
            await page.locator("#reviewConfirmBtn").click()
            await page.locator("#undoSendNowBtn").click()
            await page.locator(".kot-num", has_text="KOT-0001").wait_for(timeout=5000)

            # Settle bill -> verifies WS authenticated session receives SESSION_CLOSED
            bill_resp = await client.post(
                "/api/v1/bills",
                json={
                    "idempotency_key": str(uuid.uuid4()),
                    "order_type": "table",
                    "session_id": session_id,
                    "payment_mode": "cash",
                },
                headers={"Authorization": f"Bearer {admin_tok}"},
            )
            assert bill_resp.status_code == 201
            await page.locator(".receipt-title", has_text="Session Settled").wait_for(
                timeout=5000
            )
            assert page_errors == []
            await browser.close()
    finally:
        for srv, tsk in ((cf_server, cf_task), (api_server, api_task)):
            srv.should_exit = True
            srv.force_exit = True
            try:
                await asyncio.wait_for(tsk, timeout=5.0)
            except TimeoutError:
                tsk.cancel()
                await asyncio.gather(tsk, return_exceptions=True)


@pytest.mark.asyncio
async def test_web_guest_renders_logo_tagline_and_prebooked_banner(
    app_instance: Any,
    client: AsyncClient,
) -> None:
    suffix = uuid.uuid4().hex[:6]
    reg = (
        await client.post(
            "/api/v1/public/register",
            json={
                "restaurant_name": f"Dawatos Haveli {suffix}",
                "owner_name": "Rohan Shah",
                "email": f"rohan.{suffix}@haveli.in",
                "phone": "+919825099887",
                "password": "HaveliSecret#2026",
                "pin": "6482",
            },
        )
    ).json()
    hdr = {"Authorization": f"Bearer {reg['access_token']}"}
    slug = reg["restaurant"]["slug"]

    # Valid 1x1 PNG (RGBA) generated with valid IHDR/IDAT CRCs
    png_b64 = (
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/"
        "iZk9HQAAAABJRU5ErkJggg=="
    )
    cfg_resp = await client.put(
        "/api/v1/config",
        headers=hdr,
        json={
            "tagline": "Royal Thali & Filter Coffee",
            "logo_base64": png_b64,
        },
    )
    assert cfg_resp.status_code == 200

    tables = (await client.get("/api/v1/tables", headers=hdr)).json()
    t01 = tables[0]
    pre_resp = await client.post(
        f"/api/v1/tables/{t01['id']}/prebook",
        headers=hdr,
        json={"guest_name": "VIP", "booking_time": "8:30 PM", "note": "Window"},
    )
    assert pre_resp.status_code == 200

    port, server, task = await _start_uvicorn(app_instance)
    try:
        async with async_playwright() as p:
            exe = _browser_executable()
            browser = await p.chromium.launch(executable_path=exe, headless=True)
            page = await browser.new_page()
            csp_violations: list[str] = []
            await page.add_init_script(
                "window.__cspList = [];"
                "document.addEventListener('securitypolicyviolation', function(e) {"
                "  window.__cspList.push(e.violatedDirective + ':' + e.blockedURI);"
                "});"
            )
            await page.goto(f"http://127.0.0.1:{port}/r/{slug}/t/{t01['code']}?sig={t01['qr_sig']}")
            await page.locator("#preBookedTableBanner").wait_for(timeout=5000)

            assert "Dawatos" in await page.title()
            assert await page.locator("#cafeTagline").inner_text() == "Royal Thali & Filter Coffee"
            assert await page.locator("#brandMark img").count() == 1
            assert "8:30 PM" in await page.locator("#preBookedTableBanner").inner_text()
            # Pre-booked tables must hide the menu until released
            assert await page.locator(".dish-name").count() == 0
            assert await page.locator("#callWaiterPrebookedBtn").count() == 1
            csp_violations = await page.evaluate("window.__cspList")
            assert csp_violations == []
            await browser.close()

            # Verify waiter call endpoint accepts valid signed calls cleanly
            call_resp = await client.post(
                f"/api/v1/public/r/{slug}/t/{t01['code']}/call-waiter",
                json={
                    "sig": t01["qr_sig"],
                    "order_ref": "ORD-TEST01",
                    "item_count": 2,
                    "estimated_total": 450.0,
                    "reason": "order_qr_ready",
                },
            )
            assert call_resp.status_code == 200
            assert call_resp.json()["ok"] is True
    finally:
        server.should_exit = True
        server.force_exit = True
        try:
            await asyncio.wait_for(task, timeout=5.0)
        except TimeoutError:
            task.cancel()
            await asyncio.gather(task, return_exceptions=True)


@pytest.mark.asyncio
async def test_web_guest_order_qr_live_tracking_cart_lock_and_round_two(
    app_instance: Any,
    client: AsyncClient,
    seeded_tenants: dict[str, dict[str, Any]],
) -> None:
    from fastapi import FastAPI
    from fastapi.responses import FileResponse, JSONResponse
    from sqlalchemy import select

    from app.core.cors_cache import dynamic_cors_cache
    from app.db.models import Restaurant
    from app.db.session import with_tenant

    rid = seeded_tenants["a"]["restaurant_id"]
    slug = seeded_tenants["a"]["slug"]
    admin_tok, _ = await login_staff(
        client, restaurant_id=rid, username="admin", pin="1234", device_id="admin-oqr-e2e"
    )
    kitchen_tok, _ = await login_staff(
        client, restaurant_id=rid, username="kitchen", pin="4444", device_id="kds-oqr-e2e"
    )
    admin_hdr = {"Authorization": f"Bearer {admin_tok}"}
    kitchen_hdr = {"Authorization": f"Bearer {kitchen_tok}"}

    tables = (await client.get("/api/v1/tables", headers=admin_hdr)).json()
    menu = (await client.get("/api/v1/menu", headers=admin_hdr)).json()
    t03 = next(t for t in tables if t["code"] == "T03")
    sig = t03["qr_sig"]
    espresso = next(i for i in menu["items"] if "Espresso" in i["name"])
    paneer = next(i for i in menu["items"] if "Paneer" in i["name"])

    api_port, api_server, api_task = await _start_uvicorn(app_instance)
    cf_port = _free_port()
    cf_origin = f"http://127.0.0.1:{cf_port}"

    async with with_tenant(app_instance.state.session_maker, uuid.UUID(rid)) as db:
        rest = (
            await db.execute(select(Restaurant).where(Restaurant.id == uuid.UUID(rid)))
        ).scalar_one()
        rest.menu_url_mode = "custom_cloudflare"
        rest.allowed_menu_origins = [cf_origin]
    dynamic_cors_cache.invalidate()

    cf_app = FastAPI()

    @cf_app.get("/")
    async def cf_index() -> FileResponse:
        return FileResponse(WEB_GUEST_DIR / "index.html", media_type="text/html; charset=utf-8")

    @cf_app.get("/config.json")
    async def cf_config() -> JSONResponse:
        return JSONResponse(
            {
                "apiBaseUrl": f"http://127.0.0.1:{api_port}",
                "restaurantSlug": slug,
                "brandName": "Bistro Alpha Cloud",
            }
        )

    @cf_app.get("/{asset}")
    async def cf_asset(asset: str) -> FileResponse:
        media = (
            "text/css; charset=utf-8"
            if asset.endswith(".css")
            else "application/javascript; charset=utf-8"
        )
        return FileResponse(WEB_GUEST_DIR / asset, media_type=media)

    cf_cfg = uvicorn.Config(
        cf_app, host="127.0.0.1", port=cf_port, log_level="warning", lifespan="off"
    )
    cf_server = _NoSignalServer(cf_cfg)
    cf_task = asyncio.create_task(cf_server.serve())
    deadline = asyncio.get_running_loop().time() + 5.0
    while not cf_server.started:  # noqa: ASYNC110
        if asyncio.get_running_loop().time() > deadline:
            raise TimeoutError("CF static server did not start")
        await asyncio.sleep(0.05)

    try:
        async with async_playwright() as p:
            exe = _browser_executable()
            browser = await p.chromium.launch(executable_path=exe, headless=True)
            context = await browser.new_context()
            page = await context.new_page()
            page_errors: list[str] = []
            page.on("pageerror", lambda err: page_errors.append(str(err)))

            # 1. Guest scans table QR (unjoined, no PIN), builds cart, generates Order QR
            await page.goto(f"{cf_origin}/?r={slug}&t=T03&sig={sig}")
            await page.locator(
                '.dish-card:has-text("Artisan Espresso Tonic") [data-add-item]'
            ).click()
            await page.locator("#stickyCartBtn").click()
            await page.locator("#generateOrderQrBtn").click()
            await page.locator("#qrSvgContainer svg").wait_for(timeout=5000)

            cart_key = f"pg_guest_cart::{slug}::t03"
            assert (
                await page.evaluate("(k) => window.localStorage.getItem(k)", cart_key)
                is not None
            )

            # 2. Waiter opens table & scans Order QR -> creates KOT-0001
            open_resp = await client.post(
                f"/api/v1/tables/{t03['id']}/open",
                json={"guest_count": 2},
                headers=admin_hdr,
            )
            assert open_resp.status_code == 200
            session_id = open_resp.json()["session"]["session_id"]

            kot1_resp = await client.post(
                "/api/v1/kots",
                json={
                    "idempotency_key": str(uuid.uuid4()),
                    "session_id": session_id,
                    "items": [{"menuItemId": espresso["id"], "qty": 1}],
                },
                headers=admin_hdr,
            )
            assert kot1_resp.status_code == 201
            kot1_id = kot1_resp.json()["id"]
            kot1_num = kot1_resp.json()["kot_number"]

            # Browser auto-clears cart/localStorage, clears QR, switches to Live KOT Tracker
            await page.locator(".kot-num", has_text=kot1_num).wait_for(timeout=5000)
            await page.locator("#modeStrip:not(.hidden)").wait_for(timeout=5000)
            assert await page.locator("#qrSvgContainer").count() == 0
            assert (
                await page.evaluate("(k) => window.localStorage.getItem(k)", cart_key)
                is None
            )

            # 3. Live dish status updates (Preparing -> Ready -> Served) over /ws/public
            assert (
                await client.post(
                    f"/api/v1/kots/{kot1_id}/status",
                    json={"status": "preparing"},
                    headers=kitchen_hdr,
                )
            ).status_code == 200
            await page.locator(".kot-card .badge", has_text="Preparing").wait_for(timeout=5000)

            assert (
                await client.post(
                    f"/api/v1/kots/{kot1_id}/items/0/ready",
                    headers=kitchen_hdr,
                )
            ).status_code == 200
            await page.locator(".kot-card .badge", has_text="Ready").first.wait_for(timeout=5000)

            assert (
                await client.post(
                    f"/api/v1/kots/{kot1_id}/items/0/serve",
                    headers=admin_hdr,
                )
            ).status_code == 200
            await page.locator(".kot-card .badge", has_text="Served").first.wait_for(timeout=5000)

            # Reloading page keeps Live KOT Tracker visible without PIN & with empty cart
            await page.reload()
            await page.locator(".kot-num", has_text=kot1_num).wait_for(timeout=5000)
            assert await page.locator("#stickyCartBtn").count() == 0

            # 4. Round 2: tap "Add More Dishes", build fresh cart, generate Round 2 Order QR
            await page.locator('[data-action="order-more"]').click()
            await page.locator(
                '.dish-card:has-text("Charcoal Paneer Tikka") [data-add-item]'
            ).click()
            await page.locator("#modalConfirmBtn").click()
            await page.locator("#stickyCartBtn").click()
            await page.locator("#generateOrderQrBtn").click()
            await page.locator("#qrSvgContainer svg").wait_for(timeout=5000)

            kot2_resp = await client.post(
                "/api/v1/kots",
                json={
                    "idempotency_key": str(uuid.uuid4()),
                    "session_id": session_id,
                    "items": [{"menuItemId": paneer["id"], "qty": 1}],
                },
                headers=admin_hdr,
            )
            assert kot2_resp.status_code == 201
            kot2_num = kot2_resp.json()["kot_number"]

            await page.locator(".kot-num", has_text=kot2_num).wait_for(timeout=5000)
            assert await page.locator(".kot-num", has_text=kot1_num).count() == 1
            assert (
                await page.evaluate("(k) => window.localStorage.getItem(k)", cart_key)
                is None
            )
            assert page_errors == []
            await browser.close()
    finally:
        for srv, tsk in ((cf_server, cf_task), (api_server, api_task)):
            srv.should_exit = True
            srv.force_exit = True
            try:
                await asyncio.wait_for(tsk, timeout=5.0)
            except TimeoutError:
                tsk.cancel()
                await asyncio.gather(tsk, return_exceptions=True)
