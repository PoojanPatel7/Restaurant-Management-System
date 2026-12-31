from __future__ import annotations

import asyncio
import contextlib
import json
import uuid
from datetime import UTC, datetime, timedelta
from typing import Any

from fastapi import APIRouter, WebSocket, WebSocketDisconnect
from sqlalchemy import func, select

from app.config import Settings
from app.core.rate_limit import rate_limiter
from app.core.security import (
    decode_access_token,
    decode_guest_cookie_token,
    decode_table_ctx_cookie,
    verify_table_qr,
)
from app.db.models import PairedDevice, Restaurant, RestaurantTable, SyncEvent, TableSession, User
from app.db.session import with_public_lookup, with_tenant
from app.ws.hub import GuestWsClient, StaffWsClient, can_staff_receive_event, ws_hub

router = APIRouter(tags=["ws"])


async def _authenticate_staff_token(
    raw_token: str,
    *,
    session_maker: Any,
    settings: Settings,
) -> tuple[StaffWsClient | None, int, str]:
    claims = decode_access_token(raw_token, settings)
    if claims is None:
        return None, 4001, "Invalid or expired access token"

    jti = str(claims["jti"])
    if await rate_limiter.is_jti_revoked(jti):
        return None, 4003, "Token revoked"

    try:
        rid = uuid.UUID(str(claims["rid"]))
        uid = uuid.UUID(str(claims["sub"]))
    except ValueError:
        return None, 4003, "Malformed token claims"

    device_id = str(claims.get("did") or "")
    iat = int(claims.get("iat") or 0)
    raw_iat_us = claims.get("iat_us")
    iat_us = int(raw_iat_us) if raw_iat_us is not None else None

    async with with_tenant(session_maker, rid) as db:
        rest = (
            await db.execute(select(Restaurant).where(Restaurant.id == rid))
        ).scalar_one_or_none()
        if rest is None or rest.subscription_status == "suspended":
            return None, 4003, "Restaurant unavailable"

        user = (await db.execute(select(User).where(User.id == uid))).scalar_one_or_none()
        if user is None or not user.is_active or user.role != str(claims.get("role")):
            return None, 4003, "Staff account revoked"
        if user.token_revoked_after is not None:
            revoked_dt = user.token_revoked_after.astimezone(UTC)
            is_revoked = (
                iat_us < int(revoked_dt.timestamp() * 1_000_000)
                if iat_us is not None
                else iat < int(revoked_dt.timestamp())
            )
            if is_revoked:
                return None, 4003, "Credentials updated"

        if device_id:
            dev = (
                await db.execute(
                    select(PairedDevice).where(PairedDevice.device_id == device_id)
                )
            ).scalar_one_or_none()
            if dev is not None and dev.revoked_at is not None:
                return None, 4003, "Device revoked"

        return (
            StaffWsClient(
                conn_id=str(uuid.uuid4()),
                websocket=None,  # type: ignore[arg-type]
                restaurant_id=str(rid),
                user_id=str(uid),
                role=user.role,
                permissions=dict(user.permissions or {}),
                jti=jti,
                device_id=device_id,
            ),
            0,
            "",
        )


@router.websocket("/ws")
async def staff_websocket(websocket: WebSocket) -> None:
    await websocket.accept()
    settings: Settings = websocket.app.state.settings
    session_maker = websocket.app.state.session_maker

    auth_header = websocket.headers.get("authorization", "")
    raw_token = ""
    if auth_header.lower().startswith("bearer "):
        raw_token = auth_header[7:].strip()

    client: StaffWsClient | None = None
    if raw_token:
        client, code, reason = await _authenticate_staff_token(
            raw_token, session_maker=session_maker, settings=settings
        )
        if client is None:
            await websocket.send_json({"type": "AUTH_ERROR", "error": reason})
            await websocket.close(code=code, reason=reason)
            return
    else:
        try:
            raw_frame = await asyncio.wait_for(websocket.receive_text(), timeout=10.0)
            frame = json.loads(raw_frame)
            if not isinstance(frame, dict) or str(frame.get("type", "")).upper() not in {
                "AUTH",
                "REGISTER",
            }:
                await websocket.close(code=4008, reason="Expected AUTH frame")
                return
            frame_tok = str(frame.get("token") or "").strip()
            client, code, reason = await _authenticate_staff_token(
                frame_tok, session_maker=session_maker, settings=settings
            )
            if client is None:
                await websocket.send_json({"type": "AUTH_ERROR", "error": reason})
                await websocket.close(code=code, reason=reason)
                return
        except TimeoutError:
            await websocket.close(code=4008, reason="Authentication handshake timeout")
            return
        except Exception:
            await websocket.close(code=4003, reason="Invalid authentication frame")
            return

    client.websocket = websocket
    await ws_hub.register_staff(client)

    try:
        await websocket.send_json(
            {
                "type": "REGISTERED",
                "restaurant_id": client.restaurant_id,
                "user_id": client.user_id,
                "role": client.role,
                "timestamp": datetime.now(UTC).isoformat(),
            }
        )

        since_raw = websocket.query_params.get("since")
        if since_raw is not None and since_raw.isdigit():
            since = int(since_raw)
            cutoff = datetime.now(UTC) - timedelta(days=settings.sync_event_retention_days)
            async with with_tenant(session_maker, client.restaurant_id) as db:
                oldest_expired = (
                    await db.execute(
                        select(func.max(SyncEvent.event_seq)).where(
                            SyncEvent.created_at < cutoff
                        )
                    )
                ).scalar_one()
                if oldest_expired is not None and since < int(oldest_expired):
                    await websocket.send_json({"type": "FULL_RELOAD", "payload": {}})
                else:
                    evs = (
                        await db.execute(
                            select(SyncEvent)
                            .where(SyncEvent.event_seq > since)
                            .order_by(SyncEvent.event_seq.asc())
                            .limit(500)
                        )
                    ).scalars().all()
                    for ev in evs:
                        if can_staff_receive_event(
                            client.role, client.permissions, ev.event_type, ev.audience
                        ):
                            await websocket.send_json(
                                {
                                    "type": ev.event_type,
                                    "event_seq": ev.event_seq,
                                    "payload": {}
                                    if ev.event_type == "FULL_RELOAD"
                                    else ev.payload,
                                    "timestamp": ev.created_at.astimezone(UTC).isoformat(),
                                }
                            )

        while True:
            msg_text = await asyncio.wait_for(websocket.receive_text(), timeout=60.0)
            with contextlib.suppress(json.JSONDecodeError):
                data = json.loads(msg_text)
                if isinstance(data, dict) and str(data.get("type", "")).upper() in {
                    "PING",
                    "HEARTBEAT",
                }:
                    await websocket.send_json(
                        {"type": "PONG", "timestamp": datetime.now(UTC).isoformat()}
                    )
    except TimeoutError:
        with contextlib.suppress(Exception):
            await websocket.close(code=4001, reason="Heartbeat timeout")
    except WebSocketDisconnect:
        pass
    finally:
        await ws_hub.unregister_staff(client.restaurant_id, client.conn_id)


@router.websocket("/ws/public")
async def public_guest_websocket(websocket: WebSocket) -> None:
    await websocket.accept()
    settings: Settings = websocket.app.state.settings
    session_maker = websocket.app.state.session_maker

    slug = (websocket.query_params.get("slug") or "").strip().lower()
    table_code = (websocket.query_params.get("table_code") or "").strip().lower()
    sig = (websocket.query_params.get("sig") or "").strip()

    if not slug or not table_code:
        await websocket.close(code=4003, reason="Missing table parameters")
        return

    async with with_public_lookup(session_maker) as pub_db:
        rest = (
            await pub_db.execute(select(Restaurant).where(func.lower(Restaurant.slug) == slug))
        ).scalar_one_or_none()
    if rest is None:
        await websocket.close(code=4003, reason="Restaurant not found")
        return

    ctx_claims = decode_table_ctx_cookie(websocket.cookies.get("pg_tbl_ctx"), settings)
    ctx_sig = (
        str(ctx_claims.get("sig") or "")
        if ctx_claims
        and str(ctx_claims.get("rid")) == str(rest.id)
        and str(ctx_claims.get("code") or "").lower() == table_code
        else ""
    )
    eff_sig = (sig or ctx_sig).strip()

    guest_session_id: str | None = None
    guest_tv: int | None = None
    table_id_str = ""
    raw_guest_tok = (
        websocket.query_params.get("guest_token")
        or websocket.cookies.get("pg_guest_session")
        or ""
    ).strip()

    async def _resolve_guest_auth(raw_tok: str) -> tuple[str | None, int | None]:
        if not raw_tok:
            return None, None
        claims = decode_guest_cookie_token(raw_tok, settings)
        if not claims or str(claims.get("rid")) != str(rest.id):
            return None, None
        try:
            sid = uuid.UUID(str(claims["sid"]))
            tv = int(claims["tv"])
        except (ValueError, TypeError):
            return None, None
        async with with_tenant(session_maker, rest.id) as db_chk:
            sess = (
                await db_chk.execute(
                    select(TableSession).where(TableSession.session_id == sid)
                )
            ).scalar_one_or_none()
            if (
                sess is not None
                and str(sess.table_id) == table_id_str
                and sess.status != "closed"
                and sess.token_version == tv
            ):
                return str(sess.session_id), tv
        return None, None

    async with with_tenant(session_maker, rest.id) as db:
        table = (
            await db.execute(
                select(RestaurantTable).where(func.lower(RestaurantTable.code) == table_code)
            )
        ).scalar_one_or_none()
        if table is None or not verify_table_qr(
            rest.qr_signing_secret, table.id, rest.qr_key_version, eff_sig
        ):
            await websocket.close(code=4003, reason="Invalid table QR signature")
            return
        table_id_str = str(table.id)

    if raw_guest_tok:
        guest_session_id, guest_tv = await _resolve_guest_auth(raw_guest_tok)

    guest_client = GuestWsClient(
        conn_id=str(uuid.uuid4()),
        websocket=websocket,
        restaurant_id=str(rest.id),
        table_id=table_id_str,
        session_id=guest_session_id,
        token_version=guest_tv,
    )
    await ws_hub.register_guest(guest_client)

    try:
        await websocket.send_json(
            {
                "type": "REGISTERED",
                "role": "customer",
                "table_id": table_id_str,
                "session_id": guest_session_id,
                "timestamp": datetime.now(UTC).isoformat(),
            }
        )
        while True:
            msg_text = await asyncio.wait_for(websocket.receive_text(), timeout=90.0)
            with contextlib.suppress(json.JSONDecodeError):
                data = json.loads(msg_text)
                if not isinstance(data, dict):
                    continue
                msg_type = str(data.get("type", "")).upper()
                if msg_type in {"PING", "HEARTBEAT"}:
                    await websocket.send_json(
                        {"type": "PONG", "timestamp": datetime.now(UTC).isoformat()}
                    )
                elif msg_type == "AUTH":
                    frame_tok = str(
                        data.get("guest_token") or data.get("token") or ""
                    ).strip()
                    sid_out, tv_out = await _resolve_guest_auth(frame_tok)
                    if sid_out is not None and tv_out is not None:
                        await ws_hub.update_guest_session(
                            str(rest.id),
                            guest_client.conn_id,
                            session_id=sid_out,
                            token_version=tv_out,
                        )
                        await websocket.send_json(
                            {
                                "type": "AUTHENTICATED",
                                "table_id": table_id_str,
                                "session_id": sid_out,
                                "timestamp": datetime.now(UTC).isoformat(),
                            }
                        )
                    else:
                        await websocket.send_json(
                            {"type": "AUTH_ERROR", "error": "Invalid or expired guest token"}
                        )
    except (TimeoutError, WebSocketDisconnect):
        pass
    finally:
        await ws_hub.unregister_guest(str(rest.id), guest_client.conn_id)
