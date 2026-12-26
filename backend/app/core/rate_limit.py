from __future__ import annotations

import asyncio
import logging
import time
from dataclasses import dataclass, field
from typing import Any

from redis.asyncio import Redis

logger = logging.getLogger(__name__)


@dataclass
class _MemLockoutState:
    failures: list[float] = field(default_factory=list)
    locked_until: float = 0.0
    lockout_count: int = 0


class RateLimiterService:
    """Rate limiter and progressive auth lockout backed by Redis with in-memory fallback."""

    def __init__(self, redis_client: Redis | None = None) -> None:
        self._redis = redis_client
        self._lock = asyncio.Lock()
        self._buckets: dict[str, list[float]] = {}
        self._auth_failures: dict[str, _MemLockoutState] = {}
        self._revoked_jtis: dict[str, float] = {}

    def set_redis(self, redis_client: Redis | None) -> None:
        self._redis = redis_client

    async def check_rate_limit(
        self, key: str, *, max_requests: int, window_seconds: int
    ) -> int | None:
        """Increment request counter; returns Retry-After seconds if blocked, else None."""
        now = time.time()
        if self._redis is not None:
            try:
                redis_key = f"pg:rl:{key}"
                cutoff = now - window_seconds
                pipe = self._redis.pipeline()
                pipe.zremrangebyscore(redis_key, 0, cutoff)
                pipe.zcard(redis_key)
                _, current_count = await pipe.execute()
                if int(current_count) >= max_requests:
                    oldest = await self._redis.zrange(redis_key, 0, 0, withscores=True)
                    if oldest:
                        retry = int(window_seconds - (now - oldest[0][1])) + 1
                        return max(1, retry)
                    return max(1, window_seconds)
                member = f"{now}:{id(pipe)}"
                pipe2 = self._redis.pipeline()
                pipe2.zadd(redis_key, {member: now})
                pipe2.expire(redis_key, window_seconds)
                await pipe2.execute()
                return None
            except Exception as exc:
                logger.debug("Redis rate_limit fallback: %s", exc)

        async with self._lock:
            cutoff = now - window_seconds
            bucket = self._buckets.setdefault(key, [])
            bucket[:] = [ts for ts in bucket if ts > cutoff]
            if len(bucket) >= max_requests:
                retry = int(window_seconds - (now - bucket[0])) + 1
                return max(1, retry)
            bucket.append(now)
            return None

    async def check_failure_quota(
        self, key: str, *, max_failures: int, window_seconds: int
    ) -> tuple[int, int | None]:
        """Inspect current failure count & Retry-After without incrementing."""
        now = time.time()
        if self._redis is not None:
            try:
                redis_key = f"pg:fail:{key}"
                cutoff = now - window_seconds
                await self._redis.zremrangebyscore(redis_key, 0, cutoff)
                count = int(await self._redis.zcard(redis_key))
                if count >= max_failures:
                    oldest = await self._redis.zrange(redis_key, 0, 0, withscores=True)
                    retry = (
                        int(window_seconds - (now - oldest[0][1])) + 1
                        if oldest
                        else window_seconds
                    )
                    return count, max(1, retry)
                return count, None
            except Exception as exc:
                logger.debug("Redis failure_quota check fallback: %s", exc)

        async with self._lock:
            cutoff = now - window_seconds
            bucket = self._buckets.setdefault(f"fail:{key}", [])
            bucket[:] = [ts for ts in bucket if ts > cutoff]
            if len(bucket) >= max_failures:
                retry = int(window_seconds - (now - bucket[0])) + 1
                return len(bucket), max(1, retry)
            return len(bucket), None

    async def record_failure_quota(self, key: str, *, window_seconds: int) -> int:
        now = time.time()
        if self._redis is not None:
            try:
                redis_key = f"pg:fail:{key}"
                cutoff = now - window_seconds
                pipe = self._redis.pipeline()
                pipe.zremrangebyscore(redis_key, 0, cutoff)
                pipe.zadd(redis_key, {f"{now}:{time.perf_counter_ns()}": now})
                pipe.expire(redis_key, window_seconds)
                pipe.zcard(redis_key)
                res = await pipe.execute()
                return int(res[-1])
            except Exception as exc:
                logger.debug("Redis record_failure_quota fallback: %s", exc)

        async with self._lock:
            cutoff = now - window_seconds
            bucket = self._buckets.setdefault(f"fail:{key}", [])
            bucket[:] = [ts for ts in bucket if ts > cutoff]
            bucket.append(now)
            return len(bucket)

    async def clear_failure_quota(self, key: str) -> None:
        if self._redis is not None:
            try:
                await self._redis.delete(f"pg:fail:{key}")
            except Exception as exc:
                logger.debug("Redis clear_failure_quota fallback: %s", exc)
        async with self._lock:
            self._buckets.pop(f"fail:{key}", None)

    async def check_staff_lockout(self, keys: list[str]) -> int | None:
        now = time.time()
        if self._redis is not None:
            try:
                max_rem: int | None = None
                for key in keys:
                    ttl = await self._redis.ttl(f"pg:lock:{key}")
                    if ttl and ttl > 0:
                        max_rem = ttl if max_rem is None else max(max_rem, ttl)
                return max_rem
            except Exception as exc:
                logger.debug("Redis check_staff_lockout fallback: %s", exc)

        async with self._lock:
            max_rem_mem: int | None = None
            for key in keys:
                state = self._auth_failures.get(key)
                if state and state.locked_until > now:
                    secs = int(state.locked_until - now) + 1
                    max_rem_mem = secs if max_rem_mem is None else max(max_rem_mem, secs)
            return max_rem_mem

    async def record_staff_failure(
        self,
        keys: list[str],
        *,
        max_failures: int = 5,
        window_seconds: int = 300,
    ) -> int | None:
        """Progressive lockout: 5 failures -> 60s -> 300s (5m) -> 900s (15m)."""
        now = time.time()
        schedule = (60, 300, 900)
        if self._redis is not None:
            try:
                triggered: int | None = None
                for key in keys:
                    fail_key = f"pg:sfail:{key}"
                    lock_key = f"pg:lock:{key}"
                    esc_key = f"pg:sesc:{key}"
                    cutoff = now - window_seconds
                    pipe = self._redis.pipeline()
                    pipe.zremrangebyscore(fail_key, 0, cutoff)
                    pipe.zadd(fail_key, {f"{now}:{time.perf_counter_ns()}": now})
                    pipe.expire(fail_key, window_seconds)
                    pipe.zcard(fail_key)
                    res = await pipe.execute()
                    count = int(res[-1])
                    if count >= max_failures:
                        esc = int(await self._redis.incr(esc_key))
                        await self._redis.expire(esc_key, 3600)
                        lock_secs = schedule[min(esc - 1, len(schedule) - 1)]
                        await self._redis.set(lock_key, "1", ex=lock_secs)
                        await self._redis.delete(fail_key)
                        triggered = (
                            lock_secs if triggered is None else max(triggered, lock_secs)
                        )
                return triggered
            except Exception as exc:
                logger.debug("Redis record_staff_failure fallback: %s", exc)

        async with self._lock:
            triggered_mem: int | None = None
            cutoff = now - window_seconds
            for key in keys:
                state = self._auth_failures.setdefault(key, _MemLockoutState())
                state.failures = [t for t in state.failures if t > cutoff]
                state.failures.append(now)
                if len(state.failures) >= max_failures:
                    state.lockout_count += 1
                    lock_secs = schedule[min(state.lockout_count - 1, len(schedule) - 1)]
                    state.locked_until = now + lock_secs
                    state.failures.clear()
                    triggered_mem = (
                        lock_secs if triggered_mem is None else max(triggered_mem, lock_secs)
                    )
            return triggered_mem

    async def clear_staff_failures(self, keys: list[str]) -> None:
        if self._redis is not None:
            try:
                for key in keys:
                    await self._redis.delete(
                        f"pg:sfail:{key}", f"pg:lock:{key}", f"pg:sesc:{key}"
                    )
            except Exception as exc:
                logger.debug("Redis clear_staff_failures fallback: %s", exc)
        async with self._lock:
            for key in keys:
                self._auth_failures.pop(key, None)

    async def revoke_jti(self, jti: str, ttl_seconds: int = 1200) -> None:
        if self._redis is not None:
            try:
                await self._redis.set(f"pg:revjti:{jti}", "1", ex=ttl_seconds)
            except Exception as exc:
                logger.debug("Redis revoke_jti fallback: %s", exc)
        async with self._lock:
            now = time.time()
            self._revoked_jtis = {
                k: exp for k, exp in self._revoked_jtis.items() if exp > now
            }
            self._revoked_jtis[jti] = now + ttl_seconds

    async def is_jti_revoked(self, jti: str) -> bool:
        if self._redis is not None:
            try:
                val = await self._redis.get(f"pg:revjti:{jti}")
                if val is not None:
                    return True
            except Exception as exc:
                logger.debug("Redis is_jti_revoked fallback: %s", exc)
        async with self._lock:
            exp = self._revoked_jtis.get(jti)
            if exp is None:
                return False
            if exp <= time.time():
                self._revoked_jtis.pop(jti, None)
                return False
            return True

    def reset_memory(self) -> None:
        self._buckets.clear()
        self._auth_failures.clear()
        self._revoked_jtis.clear()


rate_limiter = RateLimiterService()


def extract_client_ip(headers: Any, client_host: str | None) -> str:
    """Use Cloudflare CF-Connecting-IP / X-Forwarded-For only if present, else socket host."""
    cf_ip = headers.get("cf-connecting-ip") if headers else None
    if cf_ip and str(cf_ip).strip():
        return str(cf_ip).strip()
    xff = headers.get("x-forwarded-for") if headers else None
    if xff and str(xff).strip():
        return str(xff).split(",")[0].strip()
    return (client_host or "127.0.0.1").strip()
