from __future__ import annotations

import logging
import time
import uuid
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from fastapi import FastAPI, HTTPException, Request
from fastapi.responses import JSONResponse
from redis.asyncio import Redis
from starlette.datastructures import MutableHeaders
from starlette.types import ASGIApp, Message, Receive, Scope, Send

from app.config import Settings, get_settings
from app.core.cors_cache import DynamicCORSMiddleware, dynamic_cors_cache
from app.core.rate_limit import rate_limiter
from app.db.session import create_engine_and_sessionmaker
from app.logging_config import (
    configure_logging,
    request_id_ctx,
    restaurant_id_ctx,
    user_id_ctx,
)
from app.routers import (
    accounts,
    auth,
    bills,
    health,
    kots,
    menu,
    password_reset,
    platform_admin,
    public_qr,
    registration,
    reports,
    stock,
    sync,
    tables,
    web_guest,
    ws_routes,
)
from app.routers import config as config_router
from app.ws.hub import ws_hub

logger = logging.getLogger(__name__)


class _SecurityAndLoggingMiddleware:
    """Zero-allocation pure ASGI middleware for security headers & structured request logging."""

    def __init__(self, app: ASGIApp) -> None:
        self.app = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        req_id = str(uuid.uuid4())
        for hdr_name, hdr_val in scope.get("headers") or ():
            if hdr_name == b"x-request-id":
                req_id = hdr_val.decode("latin-1") or req_id
                break

        tok_req = request_id_ctx.set(req_id)
        tok_rid = restaurant_id_ctx.set(None)
        tok_uid = user_id_ctx.set(None)
        start = time.perf_counter()
        status_code = 500
        path: str = scope.get("path", "")
        method: str = scope.get("method", "GET")
        is_api = path.startswith("/api/")

        async def _send_wrapper(message: Message) -> None:
            nonlocal status_code
            if message["type"] == "http.response.start":
                status_code = int(message["status"])
                hdrs = MutableHeaders(scope=message)
                hdrs["X-Request-Id"] = req_id
                hdrs["X-Content-Type-Options"] = "nosniff"
                hdrs["X-Frame-Options"] = "DENY"
                hdrs["Referrer-Policy"] = "no-referrer"
                hdrs["Permissions-Policy"] = (
                    "camera=(), microphone=(), geolocation=(), payment=()"
                )
                if is_api:
                    hdrs["Cache-Control"] = "no-store, no-cache, must-revalidate"
                    hdrs["Content-Security-Policy"] = (
                        "default-src 'none'; frame-ancestors 'none'"
                    )
            await send(message)

        try:
            await self.app(scope, receive, _send_wrapper)
        finally:
            latency_ms = round((time.perf_counter() - start) * 1000.0, 2)
            log_fn = (
                logger.info
                if (method != "GET" or status_code >= 400 or latency_ms >= 250.0)
                else logger.debug
            )
            log_fn(
                "HTTP request",
                extra={
                    "extra_fields": {
                        "method": method,
                        "path": path,
                        "status_code": status_code,
                        "latency_ms": latency_ms,
                    }
                },
            )
            request_id_ctx.reset(tok_req)
            restaurant_id_ctx.reset(tok_rid)
            user_id_ctx.reset(tok_uid)


def create_app(settings_override: Settings | None = None) -> FastAPI:
    settings = settings_override or get_settings()
    settings.validate_production_safety()
    configure_logging()

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        engine, session_maker = create_engine_and_sessionmaker(
            settings.database_url,
            pooler_mode=settings.db_pooler_mode,
            pool_size=settings.db_pool_size,
            max_overflow=settings.db_max_overflow,
        )
        app.state.engine = engine
        app.state.session_maker = session_maker

        redis_client: Redis | None = None
        if settings.redis_url:
            try:
                redis_client = Redis.from_url(settings.redis_url, decode_responses=True)
                await redis_client.ping()
                rate_limiter.set_redis(redis_client)
                dynamic_cors_cache.set_redis(redis_client)
                await ws_hub.configure_redis(redis_client)
            except Exception:
                logger.warning("Redis unavailable; using single-node in-memory fallback.")
                redis_client = None
                rate_limiter.set_redis(None)
                dynamic_cors_cache.set_redis(None)

        app.state.redis = redis_client
        try:
            yield
        finally:
            dynamic_cors_cache.set_redis(None)
            await ws_hub.shutdown()
            if redis_client is not None:
                await redis_client.aclose()
            await engine.dispose()

    app = FastAPI(
        title=settings.app_name,
        version="2.0.0",
        docs_url="/docs" if settings.environment != "production" else None,
        redoc_url=None,
        lifespan=lifespan,
    )
    app.state.settings = settings
    app.dependency_overrides[get_settings] = lambda: settings

    app.add_middleware(
        DynamicCORSMiddleware,
        fastapi_app=app,
        allow_credentials=True,
        allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
        allow_headers=[
            "Authorization",
            "Content-Type",
            "X-Device-Id",
            "X-Table-Sig",
            "X-Request-Id",
            "X-Platform-Admin-Key",
        ],
    )

    app.add_middleware(_SecurityAndLoggingMiddleware)

    @app.exception_handler(HTTPException)
    async def http_exc_handler(request: Request, exc: HTTPException) -> JSONResponse:
        return JSONResponse(
            status_code=exc.status_code,
            content={"error": exc.detail, "detail": exc.detail},
            headers=exc.headers,
        )

    @app.exception_handler(Exception)
    async def unhandled_exc_handler(request: Request, exc: Exception) -> JSONResponse:
        logger.exception("Unhandled server exception")
        return JSONResponse(
            status_code=500,
            content={"error": "Internal server error."},
        )

    app.include_router(health.router)
    app.include_router(auth.router)
    app.include_router(accounts.router)
    app.include_router(config_router.router)
    app.include_router(menu.router)
    app.include_router(tables.router)
    app.include_router(kots.router)
    app.include_router(bills.router)
    app.include_router(reports.router)
    app.include_router(stock.router)
    app.include_router(sync.router)
    app.include_router(public_qr.router)
    app.include_router(registration.router)
    app.include_router(password_reset.router)
    app.include_router(platform_admin.router)
    app.include_router(web_guest.router)
    app.include_router(ws_routes.router)

    return app


app = create_app()
