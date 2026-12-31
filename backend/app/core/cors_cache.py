from __future__ import annotations

import asyncio
import json
import logging
import time
from collections.abc import Sequence

from fastapi import FastAPI
from redis.asyncio import Redis
from sqlalchemy import select
from starlette.datastructures import Headers, MutableHeaders
from starlette.responses import PlainTextResponse
from starlette.types import ASGIApp, Message, Receive, Scope, Send

from app.config import Settings
from app.core.url_validation import extract_origin
from app.db.models import Restaurant
from app.db.session import with_public_lookup

CORS_INVALIDATE_CHANNEL = "platform:cors"
logger = logging.getLogger(__name__)


class DynamicCorsOriginCache:
    """Short-TTL in-memory cache of tenant `allowed_menu_origins` for dynamic CORS."""

    def __init__(self, ttl_seconds: float = 20.0) -> None:
        self._base_ttl_seconds = ttl_seconds
        self._redis_ttl_seconds = 60.0
        self._origins: set[str] = set()
        self._expires_at: float = 0.0
        self._lock = asyncio.Lock()
        self._redis: Redis | None = None

    def set_redis(self, redis_client: Redis | None) -> None:
        self._redis = redis_client

    @property
    def ttl_seconds(self) -> float:
        return self._redis_ttl_seconds if self._redis is not None else self._base_ttl_seconds

    def invalidate(self) -> None:
        self._expires_at = 0.0

    async def invalidate_all(self) -> None:
        """Invalidate local CORS cache and broadcast `CORS_INVALIDATE` across workers."""
        self.invalidate()
        if self._redis is not None:
            try:
                await self._redis.publish(
                    CORS_INVALIDATE_CHANNEL,
                    json.dumps({"type": "CORS_INVALIDATE"}),
                )
            except Exception:
                logger.warning("Redis CORS_INVALIDATE publish failed; local cache invalidated.")

    @staticmethod
    def _static_origins(settings: Settings) -> set[str]:
        origins = {o.strip().rstrip("/") for o in settings.cors_origins_list if o.strip()}
        pub_base = settings.public_order_base_url.strip()
        if pub_base:
            try:
                origins.add(extract_origin(pub_base))
            except ValueError:
                logging.getLogger(__name__).debug("Skipping invalid public_order_base_url origin")
        return origins

    async def is_origin_allowed(self, origin: str, app: FastAPI) -> bool:
        normalized = origin.strip().rstrip("/")
        if not normalized:
            return False

        settings: Settings = app.state.settings
        if normalized in self._static_origins(settings):
            return True

        now = time.monotonic()
        if now < self._expires_at:
            return normalized in self._origins

        session_maker = getattr(app.state, "session_maker", None)
        if session_maker is None:
            return False

        async with self._lock:
            now = time.monotonic()
            if now < self._expires_at:
                return normalized in self._origins
            loaded: set[str] = set()
            async with with_public_lookup(session_maker) as pub_db:
                rows = (
                    await pub_db.execute(
                        select(Restaurant.allowed_menu_origins).where(
                            Restaurant.menu_url_mode == "custom_cloudflare"
                        )
                    )
                ).scalars().all()
                for origin_list in rows:
                    if not origin_list:
                        continue
                    for entry in origin_list:
                        clean = str(entry or "").strip().rstrip("/")
                        if clean:
                            loaded.add(clean)
            self._origins = loaded
            self._expires_at = time.monotonic() + self.ttl_seconds
            return normalized in self._origins


dynamic_cors_cache = DynamicCorsOriginCache(ttl_seconds=20.0)


class DynamicCORSMiddleware:
    """ASGI CORS middleware permitting static origins plus tenant Cloudflare menu origins."""

    def __init__(
        self,
        app: ASGIApp,
        *,
        fastapi_app: FastAPI,
        allow_methods: Sequence[str],
        allow_headers: Sequence[str],
        allow_credentials: bool = True,
        max_age: int = 600,
    ) -> None:
        self.app = app
        self.fastapi_app = fastapi_app
        self.allow_methods = ", ".join(allow_methods)
        self.allow_headers = ", ".join(allow_headers)
        self.allow_credentials = allow_credentials
        self.max_age = str(max_age)

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        headers = Headers(scope=scope)
        origin = headers.get("origin")
        if not origin:
            await self.app(scope, receive, send)
            return

        method = scope.get("method", "GET").upper()
        is_preflight = (
            method == "OPTIONS" and "access-control-request-method" in headers
        )
        allowed = await dynamic_cors_cache.is_origin_allowed(origin, self.fastapi_app)

        if is_preflight:
            if not allowed:
                resp = PlainTextResponse(
                    "Disallowed CORS origin",
                    status_code=400,
                    headers={"Vary": "Origin"},
                )
                await resp(scope, receive, send)
                return

            preflight_headers: dict[str, str] = {
                "Access-Control-Allow-Origin": origin,
                "Access-Control-Allow-Methods": self.allow_methods,
                "Access-Control-Allow-Headers": self.allow_headers,
                "Access-Control-Max-Age": self.max_age,
                "Vary": "Origin",
            }
            if self.allow_credentials:
                preflight_headers["Access-Control-Allow-Credentials"] = "true"
            resp = PlainTextResponse("OK", status_code=200, headers=preflight_headers)
            await resp(scope, receive, send)
            return

        async def _send_wrapper(message: Message) -> None:
            if message["type"] == "http.response.start" and allowed:
                hdrs = MutableHeaders(scope=message)
                hdrs["Access-Control-Allow-Origin"] = origin
                if self.allow_credentials:
                    hdrs["Access-Control-Allow-Credentials"] = "true"
                existing_vary = hdrs.get("Vary")
                if existing_vary:
                    if "origin" not in existing_vary.lower():
                        hdrs["Vary"] = f"{existing_vary}, Origin"
                else:
                    hdrs["Vary"] = "Origin"
            await send(message)

        await self.app(scope, receive, _send_wrapper)
