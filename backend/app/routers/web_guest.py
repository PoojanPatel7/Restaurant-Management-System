from __future__ import annotations

from pathlib import Path

from fastapi import APIRouter, HTTPException
from fastapi.responses import FileResponse, JSONResponse, Response

router = APIRouter(tags=["web_guest"])

GUEST_HTML_CSP = (
    "default-src 'self'; "
    "script-src 'self'; "
    "style-src 'self'; "
    "img-src 'self' data:; "
    "connect-src 'self' ws: wss:; "
    "base-uri 'none'; "
    "form-action 'self'; "
    "frame-ancestors 'none'; "
    "object-src 'none'"
)

_ALLOWED_ASSETS: dict[str, str] = {
    "theme-init.js": "application/javascript; charset=utf-8",
    "qr.js": "application/javascript; charset=utf-8",
    "app.js": "application/javascript; charset=utf-8",
    "styles.css": "text/css; charset=utf-8",
    "config.json": "application/json; charset=utf-8",
}


def resolve_web_guest_dir() -> Path:
    # backend/app/routers/web_guest.py -> repo root -> web_guest/
    repo_candidate = Path(__file__).resolve().parents[3] / "web_guest"
    if repo_candidate.is_dir():
        return repo_candidate
    container_candidate = Path("/app/web_guest")
    if container_candidate.is_dir():
        return container_candidate
    backend_candidate = Path(__file__).resolve().parents[2] / "web_guest"
    return backend_candidate


@router.get("/r/{slug}/t/{code}")
async def serve_guest_order_page(slug: str, code: str) -> Response:
    _ = (slug, code)
    guest_dir = resolve_web_guest_dir()
    index_path = guest_dir / "index.html"
    if not index_path.is_file():
        raise HTTPException(status_code=404, detail="Guest web app bundle not found.")
    return FileResponse(
        path=index_path,
        media_type="text/html; charset=utf-8",
        headers={
            "Content-Security-Policy": GUEST_HTML_CSP,
            "Cache-Control": "no-store, no-cache, must-revalidate",
        },
    )


def _serve_asset(asset_name: str) -> Response:
    media_type = _ALLOWED_ASSETS.get(asset_name)
    if media_type is None:
        raise HTTPException(status_code=404, detail="Asset not found.")
    if asset_name == "config.json":
        # FastAPI serves guest pages same-origin; override static CF config so
        # API & WebSocket requests always target this backend host directly.
        return JSONResponse(
            content={
                "apiBaseUrl": "",
                "restaurantSlug": "",
                "brandName": "",
                "accentPreset": "blue",
                "footerNote": "Powered by Dawatos Cloud",
            },
            headers={
                "Content-Security-Policy": "default-src 'none'",
                "Cache-Control": "no-store, no-cache, must-revalidate",
            },
        )
    guest_dir = resolve_web_guest_dir()
    asset_path = (guest_dir / asset_name).resolve()
    if asset_path.parent != guest_dir.resolve() or not asset_path.is_file():
        raise HTTPException(status_code=404, detail="Asset not found.")
    return FileResponse(
        path=asset_path,
        media_type=media_type,
        headers={
            "Content-Security-Policy": "default-src 'none'",
            "Cache-Control": "public, max-age=300",
        },
    )


@router.get("/guest-assets/{asset_name}")
async def serve_guest_asset(asset_name: str) -> Response:
    return _serve_asset(asset_name)


@router.get("/theme-init.js")
async def serve_root_theme_init() -> Response:
    return _serve_asset("theme-init.js")


@router.get("/styles.css")
async def serve_root_styles() -> Response:
    return _serve_asset("styles.css")


@router.get("/qr.js")
async def serve_root_qr_js() -> Response:
    return _serve_asset("qr.js")


@router.get("/app.js")
async def serve_root_app_js() -> Response:
    return _serve_asset("app.js")


@router.get("/config.json")
async def serve_root_config_json() -> Response:
    return _serve_asset("config.json")
