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
from fastapi import FastAPI
from fastapi.responses import FileResponse, JSONResponse
from playwright.async_api import async_playwright

from app.config import Settings
from app.core.email_sender import email_sender
from app.main import create_app

WEB_PORTAL_DIR = Path(__file__).resolve().parents[2] / "web_portal"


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


async def _start_server(app_obj: Any, port: int) -> tuple[_NoSignalServer, asyncio.Task[None]]:
    cfg = uvicorn.Config(app_obj, host="127.0.0.1", port=port, log_level="warning", lifespan="off")
    server = _NoSignalServer(cfg)
    task = asyncio.create_task(server.serve())
    deadline = asyncio.get_running_loop().time() + 5.0
    while not server.started:  # noqa: ASYNC110
        if asyncio.get_running_loop().time() > deadline:
            raise TimeoutError("Server failed to start in time")
        await asyncio.sleep(0.05)
    return server, task


def _parse_cloudflare_headers(raw_text: str) -> dict[str, dict[str, str]]:
    """Strictly validate Cloudflare Pages _headers formatting and rules."""
    rules: dict[str, dict[str, str]] = {}
    current_path: str | None = None

    for lineno, raw_line in enumerate(raw_text.splitlines(), start=1):
        if not raw_line.strip() or raw_line.lstrip().startswith("#"):
            continue
        if not raw_line.startswith(" "):
            assert "\t" not in raw_line, f"Tab found on path line {lineno}"
            current_path = raw_line.strip()
            rules.setdefault(current_path, {})
        else:
            assert current_path is not None, f"Header line {lineno} precedes any path rule"
            assert raw_line.startswith("  ") and not raw_line.startswith("   "), (
                f"Header line {lineno} must use exact 2-space indent: {raw_line!r}"
            )
            assert "\t" not in raw_line, f"Tab found on header line {lineno}"
            key, sep, val = raw_line.strip().partition(":")
            assert sep == ":", f"Missing ':' on header line {lineno}: {raw_line!r}"
            rules[current_path][key.strip().lower()] = val.strip()
    return rules


def test_web_portal_static_assets_and_strict_headers() -> None:
    expected_files = [
        "config.json",
        "theme-init.js",
        "styles.css",
        "qr.js",
        "index.html",
        "app.js",
        "admin.html",
        "admin.js",
        "_headers",
        "_redirects",
    ]
    for name in expected_files:
        path = WEB_PORTAL_DIR / name
        assert path.is_file(), f"Missing web_portal/{name}"

    cfg = json.loads((WEB_PORTAL_DIR / "config.json").read_text(encoding="utf-8"))
    for key in (
        "apiBaseUrl",
        "defaultMenuBaseUrl",
        "turnstileSiteKey",
        "windowsDownloadUrl",
        "androidDownloadUrl",
        "supportWhatsapp",
        "brandName",
    ):
        assert key in cfg
    assert cfg["brandName"] == "Dawatos"

    # Zero inline script/style and zero external CDN references in static HTML
    for html_name in ("index.html", "admin.html"):
        html = (WEB_PORTAL_DIR / html_name).read_text(encoding="utf-8")
        assert not re.search(r"<script(?![^>]*\bsrc=)[^>]*>", html, re.I), (
            f"Inline <script> not allowed in {html_name}"
        )
        assert not re.search(r"<style\b", html, re.I), f"Inline <style> found in {html_name}"
        assert not re.search(r"\son[a-z]+\s*=", html, re.I), f"Inline event handler in {html_name}"
        assert not re.search(r"\bstyle\s*=", html, re.I), f"Inline style attr in {html_name}"
        assert not re.search(
            r"<(?:script|link|img)[^>]*(?:src|href)\s*=\s*['\"]https?://",
            html,
            re.I,
        ), f"External CDN URL found in {html_name}"

    # Secrets / keys / tokens must NEVER touch localStorage
    app_js = (WEB_PORTAL_DIR / "app.js").read_text(encoding="utf-8")
    admin_js = (WEB_PORTAL_DIR / "admin.js").read_text(encoding="utf-8")
    for js_name, src in (("app.js", app_js), ("admin.js", admin_js)):
        for match in re.finditer(r"localStorage\.(?:setItem|getItem)\(([^)]+)\)", src):
            arg = match.group(1)
            assert "THEME_KEY" in arg or "theme" in arg.lower(), (
                f"Non-theme localStorage access in {js_name}: {match.group(0)}"
            )
    assert "sessionStorage" in app_js
    assert "sessionStorage" in admin_js

    # Cloudflare Pages strict _headers rules
    rules = _parse_cloudflare_headers((WEB_PORTAL_DIR / "_headers").read_text(encoding="utf-8"))
    assert "/*" in rules
    assert "cache-control" not in rules["/*"], "Do not duplicate Cache-Control on /*"
    assert "content-security-policy" in rules["/*"]
    assert "unsafe-inline" not in rules["/*"]["content-security-policy"]
    assert "https:" in rules["/*"]["content-security-policy"]
    for specific in ("/index.html", "/admin.html", "/config.json", "/*.js", "/*.css"):
        assert "cache-control" in rules[specific]
    assert rules["/admin"].get("x-robots-tag") == "noindex, nofollow"
    assert rules["/admin.html"].get("x-robots-tag") == "noindex, nofollow"

    redirects = (WEB_PORTAL_DIR / "_redirects").read_text(encoding="utf-8")
    assert "/admin /admin.html 200" in redirects


@pytest.mark.asyncio
async def test_web_portal_browser_e2e_register_dashboard_reset_and_admin(
    pg_urls: tuple[str, str],
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    app_url, mig_url = pg_urls
    portal_port = _free_port()
    api_port = _free_port()
    portal_origin = f"http://127.0.0.1:{portal_port}"
    admin_key = "founder-e2e-platform-key-2026"

    captured_otps: dict[str, str] = {}

    async def _capture_otp(
        *,
        to_email: str,
        otp: str,
        restaurant_name: str,
        settings: Settings,
    ) -> bool:
        captured_otps[to_email.lower()] = otp
        return True

    monkeypatch.setattr(email_sender, "send_password_reset_otp", _capture_otp)

    api_settings = Settings(
        environment="test",
        database_url=app_url,
        migration_database_url=mig_url,
        redis_url=None,
        jwt_secret_key="portal-e2e-jwt-secret-key-at-least-32-bytes",
        guest_cookie_secret="portal-e2e-guest-cookie-secret-32-bytes",
        table_pin_pepper="portal-e2e-table-pin-pepper-at-least-32",
        pin_encryption_key="portal-e2e-pin-encryption-key-at-least-32",
        platform_admin_api_key=admin_key,
        cors_allowed_origins=portal_origin,
        public_order_base_url="https://order.dawatos.in",
        cookie_secure=True,
        argon2_time_cost=1,
        argon2_memory_cost=8192,
        argon2_parallelism=1,
    )
    api_app = create_app(api_settings)

    portal_static = FastAPI()

    @portal_static.get("/")
    @portal_static.get("/index.html")
    async def portal_index() -> FileResponse:
        return FileResponse(WEB_PORTAL_DIR / "index.html", media_type="text/html; charset=utf-8")

    @portal_static.get("/admin")
    @portal_static.get("/admin.html")
    async def portal_admin() -> FileResponse:
        return FileResponse(WEB_PORTAL_DIR / "admin.html", media_type="text/html; charset=utf-8")

    @portal_static.get("/config.json")
    async def portal_cfg() -> JSONResponse:
        return JSONResponse(
            {
                "apiBaseUrl": f"http://127.0.0.1:{api_port}",
                "defaultMenuBaseUrl": "https://order.dawatos.in",
                "turnstileSiteKey": "",
                "windowsDownloadUrl": "https://downloads.dawatos.in/dawatos-win.exe",
                "androidDownloadUrl": "https://downloads.dawatos.in/dawatos-waiter.apk",
                "supportWhatsapp": "+91 98250 11223",
                "brandName": "Dawatos",
            }
        )

    @portal_static.get("/{asset}")
    async def portal_asset(asset: str) -> FileResponse:
        media = (
            "text/css; charset=utf-8"
            if asset.endswith(".css")
            else "application/javascript; charset=utf-8"
        )
        return FileResponse(WEB_PORTAL_DIR / asset, media_type=media)

    async with api_app.router.lifespan_context(api_app):
        api_server, api_task = await _start_server(api_app, api_port)
        portal_server, portal_task = await _start_server(portal_static, portal_port)
        try:
            suffix = uuid.uuid4().hex[:6]
            owner_email = f"owner.{suffix}@manekchowk.in"
            rest_name = f"Manekchowk Kitchen {suffix}"
            custom_menu = f"https://menu-{suffix}.pages.dev"

            async with async_playwright() as p:
                exe = _browser_executable()
                browser = await p.chromium.launch(executable_path=exe, headless=True)
                context = await browser.new_context(accept_downloads=True)
                page = await context.new_page()
                page_errors: list[str] = []
                page.on("pageerror", lambda e: page_errors.append(str(e)))

                # 1. Register Restaurant via Portal
                await page.goto(f"{portal_origin}/index.html")
                await page.locator("#regRestaurantName").fill(rest_name)
                await page.locator("#regOwnerName").fill("Kishan Mehta")
                await page.locator("#regPhone").fill("+919825012345")
                await page.locator("#regEmail").fill(owner_email)
                await page.locator("#regPassword").fill("DawatosPass#2026")
                await page.locator("#regPin").fill("4829")
                await page.locator("#regGstin").fill("24ABCDE1234F1Z5")
                await page.locator("#registerSubmitBtn").click()

                await page.set_viewport_size({"width": 967, "height": 746})
                await page.locator("#dashboardShell:not(.hidden)").wait_for(timeout=8000)
                assert await page.locator("#dashRestName").inner_text() == rest_name
                badge_box = await page.locator("#menuModeBadge").bounding_box()
                assert badge_box is not None and badge_box["height"] <= 34
                pairing_code = (await page.locator("#dashPairingCode").inner_text()).strip()
                assert pairing_code.startswith("PG-")
                assert await page.locator("#pairQrContainer svg").count() == 1

                # Ensure tokens live only in sessionStorage, never localStorage
                ls_keys = await page.evaluate("Object.keys(window.localStorage)")
                assert all("token" not in k.lower() and "key" not in k.lower() for k in ls_keys)
                ss_session = await page.evaluate(
                    "window.sessionStorage.getItem('dawatos_portal_session')"
                )
                assert ss_session and pairing_code in ss_session

                # 2. Save Custom Cloudflare Menu URL from Owner Dashboard
                await page.locator("#customMenuUrlInput").fill(custom_menu)
                await page.locator("#saveCustomMenuBtn").click()
                await page.locator("#menuModeBadge", has_text="Custom Cloudflare").wait_for(
                    timeout=5000
                )
                cust_badge_box = await page.locator("#menuModeBadge").bounding_box()
                assert cust_badge_box is not None and cust_badge_box["height"] <= 34
                toast_box = await page.locator("#toastRoot .toast").first.bounding_box()
                arch_box = await page.locator("#downloadArchiveBtn").bounding_box()
                if toast_box is not None and arch_box is not None:
                    assert (toast_box["y"] + toast_box["height"]) < arch_box["y"]
                eff_text = await page.locator("#effectiveMenuLink").inner_text()
                assert eff_text.startswith(custom_menu)

                # 3. Export Full JSON Archive
                async with page.expect_download() as dl_info:
                    await page.locator("#downloadArchiveBtn").click()
                dl = await dl_info.value
                assert dl.suggested_filename.startswith("dawatos-")
                assert dl.suggested_filename.endswith(".json")
                dl_path = await dl.path()
                assert dl_path is not None
                raw_archive = await asyncio.to_thread(Path(dl_path).read_text, encoding="utf-8")
                archive_json = json.loads(raw_archive)
                assert archive_json["restaurant"]["name"] == rest_name

                # 4. Sign out & complete Forgot Password OTP Flow
                await page.locator("#signOutBtn").click()
                await page.locator("#authShell:not(.hidden)").wait_for(timeout=5000)
                assert (
                    await page.evaluate("window.sessionStorage.getItem('dawatos_portal_session')")
                    is None
                )

                await page.locator("#tabResetBtn").click()
                await page.locator("#resetEmail").fill(owner_email)
                await page.locator("#resetRequestBtn").click()
                await page.locator("#resetConfirmForm:not(.hidden)").wait_for(timeout=5000)
                otp = captured_otps[owner_email]
                assert len(otp) == 6

                await page.locator("#resetOtp").fill(otp)
                await page.locator("#resetNewPassword").fill("NewSecret#2026")
                await page.locator("#resetConfirmPassword").fill("NewSecret#2026")
                await page.locator("#resetConfirmBtn").click()

                # Switches back to Owner Sign In; sign in with new password
                await page.locator("#panelLogin:not(.hidden)").wait_for(timeout=5000)
                await page.locator("#loginPassword").fill("NewSecret#2026")
                await page.locator("#loginSubmitBtn").click()
                await page.locator("#dashboardShell:not(.hidden)").wait_for(timeout=5000)

                # 5. Open Founder Platform Admin Console (/admin.html)
                await page.goto(f"{portal_origin}/admin.html")
                await page.locator("#platformAdminKeyInput").fill(admin_key)
                await page.locator("#unlockAdminBtn").click()
                await page.locator("#adminMainShell:not(.hidden)").wait_for(timeout=5000)

                # Trial accounts with active subscription_status must count under Trial, NOT Active Paid
                active_before = int(await page.locator("#kpiActive").inner_text())
                trial_before = int(await page.locator("#kpiTrial").inner_text())
                assert trial_before >= 1

                await page.locator("#adminSearchInput").fill(pairing_code)
                row = page.locator("#restaurantsTableBody tr", has_text=rest_name)
                await row.wait_for(timeout=5000)
                await row.locator("button", has_text="Manage").click()
                await page.locator("#manageModalBackdrop:not(.hidden)").wait_for(timeout=5000)

                # Set Custom Cloudflare Menu URL via Admin Modal
                await page.locator("#admCustomMenuUrl").fill(f"https://vip-{suffix}.pages.dev")
                await page.locator("#admSaveMenuBtn").click()
                await page.locator("#manageModalBackdrop").wait_for(state="hidden", timeout=5000)

                # Activate Paid Plan
                await page.locator(
                    f'#restaurantsTableBody tr:has-text("{rest_name}") button:has-text("Manage")'
                ).click()
                await page.locator("#manageModalBackdrop").wait_for(state="visible", timeout=5000)
                await page.locator("#admPlanCode").select_option("pro_yearly")
                await page.locator("#admProviderRef").fill(f"UPI-{suffix.upper()}")
                await page.locator("#admSubNotes").fill("Verified annual UPI payment")
                await page.locator("#admActivateSubBtn").click()
                await page.locator("#manageModalBackdrop").wait_for(state="hidden", timeout=5000)

                await page.locator(
                    f'#restaurantsTableBody tr:has-text("{rest_name}") .badge.active'
                ).wait_for(timeout=5000)
                active_after = int(await page.locator("#kpiActive").inner_text())
                trial_after = int(await page.locator("#kpiTrial").inner_text())
                assert active_after == active_before + 1
                assert trial_after == trial_before - 1

                # Suspend restaurant & verify Archive Export still works for suspended owner
                await page.locator(
                    f'#restaurantsTableBody tr:has-text("{rest_name}") button:has-text("Manage")'
                ).click()
                await page.locator("#manageModalBackdrop").wait_for(state="visible", timeout=5000)
                await page.locator("#admStatusSelect").select_option("suspended")
                await page.locator("#admStatusNotes").fill("Test suspension banner")
                await page.locator("#admSaveStatusBtn").click()
                await page.locator("#manageModalBackdrop").wait_for(state="hidden", timeout=5000)

                # Lock Admin clears X-Platform-Admin-Key from sessionStorage
                await page.locator("#lockAdminBtn").click()
                await page.locator("#adminAuthCard:not(.hidden)").wait_for(timeout=5000)
                admin_sess = await page.evaluate(
                    "window.sessionStorage.getItem('dawatos_platform_admin_key')"
                )
                assert admin_sess is None

                # Returning to /index.html detects suspension on config check
                await page.goto(f"{portal_origin}/index.html")
                await page.locator("#subAlertBanner.danger:not(.hidden)").wait_for(timeout=5000)
                await page.locator("#signOutBtn").click()
                await page.locator("#authShell:not(.hidden)").wait_for(timeout=5000)

                # Suspended owner signs in fresh on /index.html -> alert shown, archive works
                await page.locator("#tabLoginBtn").click()
                await page.locator("#loginEmail").fill(owner_email)
                await page.locator("#loginPassword").fill("NewSecret#2026")
                await page.locator("#loginSubmitBtn").click()
                await page.locator("#subAlertBanner.danger:not(.hidden)").wait_for(timeout=5000)
                assert await page.locator("#saveCustomMenuBtn").is_disabled()

                async with page.expect_download() as susp_dl_info:
                    await page.locator("#downloadArchiveBtn").click()
                susp_dl = await susp_dl_info.value
                assert susp_dl.suggested_filename.endswith(".json")

                assert page_errors == []
                await browser.close()
        finally:
            for srv, tsk in ((portal_server, portal_task), (api_server, api_task)):
                srv.should_exit = True
                srv.force_exit = True
                try:
                    await asyncio.wait_for(tsk, timeout=5.0)
                except TimeoutError:
                    tsk.cancel()
                    await asyncio.gather(tsk, return_exceptions=True)
