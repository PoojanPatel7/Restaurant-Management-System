from __future__ import annotations

import asyncio
import contextlib
import json
import logging
import uuid
from dataclasses import dataclass, field
from datetime import UTC, datetime
from typing import Any

from fastapi import WebSocket
from redis.asyncio import Redis

logger = logging.getLogger(__name__)


@dataclass
class StaffWsClient:
    conn_id: str
    websocket: WebSocket
    restaurant_id: str
    user_id: str
    role: str
    permissions: dict[str, Any]
    jti: str
    device_id: str
    connected_at: datetime = field(default_factory=lambda: datetime.now(UTC))


@dataclass
class GuestWsClient:
    conn_id: str
    websocket: WebSocket
    restaurant_id: str
    table_id: str
    session_id: str | None = None
    token_version: int | None = None


def can_staff_receive_event(
    role: str, permissions: dict[str, Any], event_type: str, audience: str
) -> bool:
    is_admin = role == "admin"
    if audience == "all_tenant":
        return True
    if audience == "kitchen":
        return True
    if audience == "billing":
        return (
            is_admin
            or bool(permissions.get("canMakeDirectBill"))
            or bool(permissions.get("canCloseSession"))
            or bool(permissions.get("canAccessReports"))
        )
    if event_type.startswith("BILL_"):
        return (
            is_admin
            or bool(permissions.get("canMakeDirectBill"))
            or bool(permissions.get("canCloseSession"))
            or bool(permissions.get("canAccessReports"))
        )
    if event_type.startswith("EXPENSE_"):
        return is_admin or bool(permissions.get("canAccessReports"))
    if event_type.startswith("LOG_"):
        return (
            is_admin
            or bool(permissions.get("canAccessReports"))
            or bool(permissions.get("canManageLanAndBackups"))
        )
    if event_type in {
        "PIN_AUTO_ROTATED",
        "PIN_ROTATED",
        "SESSION_OPENED",
        "SESSION_UPDATED",
        "TABLE_QR_SCANNED",
        "WAITER_CALLED",
    }:
        return role != "kitchen"
    return True


class WsHub:
    """Tenant-scoped, role-filtered WebSocket hub with optional Redis Pub/Sub fanout."""

    def __init__(self) -> None:
        self._staff_by_tenant: dict[str, dict[str, StaffWsClient]] = {}
        self._guests_by_tenant: dict[str, dict[str, GuestWsClient]] = {}
        self._lock = asyncio.Lock()
        self._redis: Redis | None = None
        self._pubsub_task: asyncio.Task[None] | None = None

    async def configure_redis(self, redis_client: Redis | None) -> None:
        self._redis = redis_client
        if self._pubsub_task is not None:
            self._pubsub_task.cancel()
            with contextlib.suppress(asyncio.CancelledError):
                await self._pubsub_task
            self._pubsub_task = None
        if redis_client is not None:
            self._pubsub_task = asyncio.create_task(self._redis_subscriber_loop(redis_client))

    async def shutdown(self) -> None:
        if self._pubsub_task is not None:
            self._pubsub_task.cancel()
            with contextlib.suppress(asyncio.CancelledError):
                await self._pubsub_task
            self._pubsub_task = None
        async with self._lock:
            for clients in self._staff_by_tenant.values():
                for c in list(clients.values()):
                    with contextlib.suppress(Exception):
                        await c.websocket.close(code=1001, reason="Server shutting down")
            for g_clients in self._guests_by_tenant.values():
                for gc in list(g_clients.values()):
                    with contextlib.suppress(Exception):
                        await gc.websocket.close(code=1001, reason="Server shutting down")
            self._staff_by_tenant.clear()
            self._guests_by_tenant.clear()

    async def register_staff(self, client: StaffWsClient) -> None:
        async with self._lock:
            self._staff_by_tenant.setdefault(client.restaurant_id, {})[client.conn_id] = client

    async def unregister_staff(self, restaurant_id: str, conn_id: str) -> None:
        async with self._lock:
            bucket = self._staff_by_tenant.get(restaurant_id)
            if bucket:
                bucket.pop(conn_id, None)
                if not bucket:
                    self._staff_by_tenant.pop(restaurant_id, None)

    async def register_guest(self, client: GuestWsClient) -> None:
        async with self._lock:
            self._guests_by_tenant.setdefault(client.restaurant_id, {})[client.conn_id] = client

    async def update_guest_session(
        self,
        restaurant_id: str,
        conn_id: str,
        *,
        session_id: str,
        token_version: int,
    ) -> None:
        async with self._lock:
            client = self._guests_by_tenant.get(restaurant_id, {}).get(conn_id)
            if client is not None:
                client.session_id = session_id
                client.token_version = token_version

    async def unregister_guest(self, restaurant_id: str, conn_id: str) -> None:
        async with self._lock:
            bucket = self._guests_by_tenant.get(restaurant_id)
            if bucket:
                bucket.pop(conn_id, None)
                if not bucket:
                    self._guests_by_tenant.pop(restaurant_id, None)

    async def publish_tenant_event(
        self,
        *,
        restaurant_id: uuid.UUID | str,
        event_type: str,
        payload: dict[str, Any],
        audience: str = "staff",
        event_seq: int | None = None,
        guest_payload: dict[str, Any] | None = None,
        guest_table_id: str | None = None,
        guest_session_id: str | None = None,
        guest_broadcast: bool = False,
        close_guest_code: int | None = None,
        close_guest_reason: str = "Session closed",
    ) -> None:
        rid = str(restaurant_id)
        envelope = {
            "type": event_type,
            "audience": audience,
            "event_seq": event_seq,
            "payload": {} if event_type == "FULL_RELOAD" else payload,
            "timestamp": datetime.now(UTC).isoformat(),
            "guest_payload": guest_payload,
            "guest_table_id": guest_table_id,
            "guest_session_id": guest_session_id,
            "guest_broadcast": guest_broadcast,
            "close_guest_code": close_guest_code,
            "close_guest_reason": close_guest_reason,
        }
        if self._redis is not None:
            try:
                await self._redis.publish(f"tenant:{rid}", json.dumps(envelope, default=str))
                return
            except Exception:
                logger.warning("Redis publish failed; falling back to local WS fanout")

        await self._fanout_local(rid, envelope)

    async def _redis_subscriber_loop(self, redis_client: Redis) -> None:
        from app.core.cors_cache import CORS_INVALIDATE_CHANNEL, dynamic_cors_cache

        pubsub = redis_client.pubsub()
        await pubsub.psubscribe("tenant:*", "platform:*")
        try:
            async for message in pubsub.listen():
                if message.get("type") != "pmessage":
                    continue
                channel = str(message.get("channel") or "")
                raw_data = message.get("data")
                if channel == CORS_INVALIDATE_CHANNEL:
                    dynamic_cors_cache.invalidate()
                    continue
                rid = channel.removeprefix("tenant:")
                if not rid or not raw_data:
                    continue
                try:
                    envelope = json.loads(raw_data)
                except json.JSONDecodeError:
                    continue
                if envelope.get("type") == "CORS_INVALIDATE":
                    dynamic_cors_cache.invalidate()
                elif envelope.get("control") == "disconnect":
                    await self._apply_disconnect_control(rid, envelope)
                else:
                    await self._fanout_local(rid, envelope)
        except asyncio.CancelledError:
            with contextlib.suppress(Exception):
                await pubsub.punsubscribe("tenant:*", "platform:*")
                await pubsub.close()
            raise
        except Exception:
            logger.exception("Redis Pub/Sub subscriber exited unexpectedly")

    async def _fanout_local(self, rid: str, envelope: dict[str, Any]) -> None:
        event_type = str(envelope.get("type") or "")
        audience = str(envelope.get("audience") or "staff")
        staff_msg = json.dumps(
            {
                "type": event_type,
                "event_seq": envelope.get("event_seq"),
                "payload": {} if event_type == "FULL_RELOAD" else envelope.get("payload", {}),
                "timestamp": envelope.get("timestamp"),
            },
            default=str,
        )

        async with self._lock:
            staff_clients = list(self._staff_by_tenant.get(rid, {}).values())
            guest_clients = list(self._guests_by_tenant.get(rid, {}).values())

        async def _send_staff(client: StaffWsClient) -> str | None:
            try:
                await asyncio.wait_for(client.websocket.send_text(staff_msg), timeout=2.0)
                return None
            except Exception:
                return client.conn_id

        staff_targets = [
            c
            for c in staff_clients
            if can_staff_receive_event(c.role, c.permissions, event_type, audience)
        ]
        if staff_targets:
            staff_results = await asyncio.gather(*(_send_staff(c) for c in staff_targets))
            for conn_id in staff_results:
                if conn_id is not None:
                    await self.unregister_staff(rid, conn_id)

        guest_payload = envelope.get("guest_payload")
        if guest_payload is None:
            return

        target_tid = envelope.get("guest_table_id")
        target_sid = envelope.get("guest_session_id")
        guest_broadcast = bool(envelope.get("guest_broadcast", False))
        close_code = envelope.get("close_guest_code")
        close_reason = str(envelope.get("close_guest_reason") or "Session closed")
        guest_msg = json.dumps(
            {
                "type": event_type,
                "payload": guest_payload,
                "timestamp": envelope.get("timestamp"),
            },
            default=str,
        )

        async def _send_guest(
            g: GuestWsClient, *, should_close: bool
        ) -> tuple[str | None, GuestWsClient | None]:
            try:
                await asyncio.wait_for(g.websocket.send_text(guest_msg), timeout=2.0)
                return (None, g if should_close else None)
            except Exception:
                return (g.conn_id, None)

        guest_tasks = []
        for g in guest_clients:
            matches_session = target_sid is not None and g.session_id == target_sid
            matches_table = (
                target_tid is not None
                and g.table_id == target_tid
                and (
                    target_sid is None
                    or g.session_id is None
                    or g.session_id == target_sid
                )
            )
            if not (guest_broadcast or matches_session or matches_table):
                continue
            should_close = bool(close_code is not None and matches_session)
            guest_tasks.append(_send_guest(g, should_close=should_close))

        dead_guests: list[str] = []
        close_after_send: list[GuestWsClient] = []
        if guest_tasks:
            for dead_id, to_close in await asyncio.gather(*guest_tasks):
                if dead_id is not None:
                    dead_guests.append(dead_id)
                if to_close is not None:
                    close_after_send.append(to_close)

        for conn_id in dead_guests:
            await self.unregister_guest(rid, conn_id)

        if close_code is not None:
            for g in close_after_send:
                await self.unregister_guest(rid, g.conn_id)
                with contextlib.suppress(Exception):
                    await g.websocket.close(code=int(close_code), reason=close_reason)

    async def _publish_or_apply_disconnect(
        self,
        rid: str,
        control_envelope: dict[str, Any],
    ) -> None:
        if self._redis is not None:
            try:
                await self._redis.publish(f"tenant:{rid}", json.dumps(control_envelope))
                return
            except Exception:
                logger.warning("Redis publish failed; applying local WS disconnect")

        await self._apply_disconnect_control(rid, control_envelope)

    async def _apply_disconnect_control(self, rid: str, envelope: dict[str, Any]) -> None:
        target = str(envelope.get("target") or "")
        code = int(envelope.get("code") or 4003)
        reason = str(envelope.get("reason") or "Session closed")

        if target == "staff_user":
            uid = str(envelope.get("user_id") or "")
            async with self._lock:
                clients = [
                    c for c in self._staff_by_tenant.get(rid, {}).values() if c.user_id == uid
                ]
            for c in clients:
                await self.unregister_staff(rid, c.conn_id)
                with contextlib.suppress(Exception):
                    await c.websocket.close(code=code, reason=reason)
        elif target == "staff_device":
            did = str(envelope.get("device_id") or "")
            async with self._lock:
                clients = [
                    c for c in self._staff_by_tenant.get(rid, {}).values() if c.device_id == did
                ]
            for c in clients:
                await self.unregister_staff(rid, c.conn_id)
                with contextlib.suppress(Exception):
                    await c.websocket.close(code=code, reason=reason)
        elif target == "staff_jti":
            jti = str(envelope.get("jti") or "")
            async with self._lock:
                clients = [c for c in self._staff_by_tenant.get(rid, {}).values() if c.jti == jti]
            for c in clients:
                await self.unregister_staff(rid, c.conn_id)
                with contextlib.suppress(Exception):
                    await c.websocket.close(code=code, reason=reason)
        elif target == "guest_session":
            sid = str(envelope.get("session_id") or "")
            async with self._lock:
                guests = [
                    g for g in self._guests_by_tenant.get(rid, {}).values() if g.session_id == sid
                ]
            for g in guests:
                await self.unregister_guest(rid, g.conn_id)
                with contextlib.suppress(Exception):
                    await g.websocket.close(code=code, reason=reason)

    async def disconnect_staff_by_user(
        self,
        restaurant_id: uuid.UUID | str,
        user_id: uuid.UUID | str,
        *,
        code: int = 4003,
        reason: str = "Session revoked",
    ) -> None:
        await self._publish_or_apply_disconnect(
            str(restaurant_id),
            {
                "control": "disconnect",
                "target": "staff_user",
                "user_id": str(user_id),
                "code": int(code),
                "reason": reason,
            },
        )

    async def disconnect_staff_by_device(
        self,
        restaurant_id: uuid.UUID | str,
        device_id: str,
        *,
        code: int = 4003,
        reason: str = "Device revoked",
    ) -> None:
        await self._publish_or_apply_disconnect(
            str(restaurant_id),
            {
                "control": "disconnect",
                "target": "staff_device",
                "device_id": device_id,
                "code": int(code),
                "reason": reason,
            },
        )

    async def disconnect_staff_by_jti(
        self,
        restaurant_id: uuid.UUID | str,
        jti: str,
        *,
        code: int = 4003,
        reason: str = "Token revoked",
    ) -> None:
        await self._publish_or_apply_disconnect(
            str(restaurant_id),
            {
                "control": "disconnect",
                "target": "staff_jti",
                "jti": jti,
                "code": int(code),
                "reason": reason,
            },
        )

    async def disconnect_guests_for_session(
        self,
        restaurant_id: uuid.UUID | str,
        session_id: uuid.UUID | str,
        *,
        code: int = 4003,
        reason: str = "Session closed",
    ) -> None:
        await self._publish_or_apply_disconnect(
            str(restaurant_id),
            {
                "control": "disconnect",
                "target": "guest_session",
                "session_id": str(session_id),
                "code": int(code),
                "reason": reason,
            },
        )


ws_hub = WsHub()
