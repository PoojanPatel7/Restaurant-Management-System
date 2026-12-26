from __future__ import annotations

import asyncio
import json
import socket
import uuid
from typing import Any

import pytest
import uvicorn
import websockets
from httpx import AsyncClient

from tests.conftest import login_staff


def _free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


@pytest.mark.asyncio
async def test_kot_rollback_clears_downstream_timestamps_and_locks_after_settlement(
    client: AsyncClient, seeded_tenants: dict[str, dict[str, str]]
) -> None:
    rid = seeded_tenants["a"]["restaurant_id"]
    admin_tok, _ = await login_staff(
        client, restaurant_id=rid, username="admin", pin="1234"
    )
    kitchen_tok, _ = await login_staff(
        client, restaurant_id=rid, username="kitchen", pin="4444"
    )

    tables = (
        await client.get("/api/v1/tables", headers={"Authorization": f"Bearer {admin_tok}"})
    ).json()
    menu = (
        await client.get("/api/v1/menu", headers={"Authorization": f"Bearer {admin_tok}"})
    ).json()
    table_id = tables[2]["id"]
    item_id = menu["items"][0]["id"]

    opened = await client.post(
        f"/api/v1/tables/{table_id}/open",
        json={"guest_count": 2},
        headers={"Authorization": f"Bearer {admin_tok}"},
    )
    session_id = opened.json()["session"]["session_id"]

    kot_resp = await client.post(
        "/api/v1/kots",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "session_id": session_id,
            "items": [{"menuItemId": item_id, "qty": 1}],
        },
        headers={"Authorization": f"Bearer {admin_tok}"},
    )
    assert kot_resp.status_code == 201
    kot_id = kot_resp.json()["id"]

    # Advance newOrder -> preparing -> ready -> served
    for st in ("preparing", "ready", "served"):
        r = await client.post(
            f"/api/v1/kots/{kot_id}/status",
            json={"status": st},
            headers={"Authorization": f"Bearer {kitchen_tok}"},
        )
        assert r.status_code == 200
    served_kot = r.json()
    assert served_kot["prepared_at"] is not None
    assert served_kot["ready_at"] is not None
    assert served_kot["served_at"] is not None

    # Rollback served -> ready clears served_at
    rb_ready = (
        await client.post(
            f"/api/v1/kots/{kot_id}/status",
            json={"status": "ready"},
            headers={"Authorization": f"Bearer {kitchen_tok}"},
        )
    ).json()
    assert rb_ready["status"] == "ready"
    assert rb_ready["served_at"] is None
    assert rb_ready["ready_at"] is not None

    # Rollback ready -> preparing clears BOTH ready_at and served_at
    rb_prep = (
        await client.post(
            f"/api/v1/kots/{kot_id}/status",
            json={"status": "preparing"},
            headers={"Authorization": f"Bearer {kitchen_tok}"},
        )
    ).json()
    assert rb_prep["status"] == "preparing"
    assert rb_prep["ready_at"] is None
    assert rb_prep["served_at"] is None

    # Rollback preparing -> newOrder clears prepared_at too
    rb_new = (
        await client.post(
            f"/api/v1/kots/{kot_id}/status",
            json={"status": "newOrder"},
            headers={"Authorization": f"Bearer {kitchen_tok}"},
        )
    ).json()
    assert rb_new["status"] == "newOrder"
    assert rb_new["prepared_at"] is None
    assert rb_new["ready_at"] is None
    assert rb_new["served_at"] is None

    # Settle bill -> KOT mutations locked (409)
    await client.post(
        "/api/v1/bills",
        json={
            "idempotency_key": str(uuid.uuid4()),
            "order_type": "table",
            "session_id": session_id,
            "payment_mode": "cash",
        },
        headers={"Authorization": f"Bearer {admin_tok}"},
    )
    locked = await client.post(
        f"/api/v1/kots/{kot_id}/items/0/ready",
        headers={"Authorization": f"Bearer {kitchen_tok}"},
    )
    assert locked.status_code == 409


@pytest.mark.asyncio
async def test_role_scoped_ws_fanout_and_4003_revocation_and_outbox_sync(
    app_instance: Any,
    client: AsyncClient,
    seeded_tenants: dict[str, dict[str, str]],
) -> None:
    rid = seeded_tenants["a"]["restaurant_id"]
    admin_tok, _ = await login_staff(
        client, restaurant_id=rid, username="admin", pin="1234", device_id="admin-ws"
    )
    kitchen_tok, _ = await login_staff(
        client, restaurant_id=rid, username="kitchen", pin="4444", device_id="kds-ws"
    )

    menu = (
        await client.get("/api/v1/menu", headers={"Authorization": f"Bearer {admin_tok}"})
    ).json()
    item_id = menu["items"][0]["id"]

    port = _free_port()
    config = uvicorn.Config(
        app_instance,
        host="127.0.0.1",
        port=port,
        log_level="warning",
        lifespan="off",
    )

    class _NoSignalServer(uvicorn.Server):
        def install_signal_handlers(self) -> None:
            return None

    server = _NoSignalServer(config)
    server_task = asyncio.create_task(server.serve())
    deadline = asyncio.get_running_loop().time() + 5.0
    while not server.started:  # noqa: ASYNC110
        if asyncio.get_running_loop().time() > deadline:
            raise TimeoutError("Test uvicorn server did not start in time")
        await asyncio.sleep(0.05)

    try:
        async with (
            websockets.connect(
                f"ws://127.0.0.1:{port}/ws",
                additional_headers={"Authorization": f"Bearer {admin_tok}"},
            ) as ws_admin,
            websockets.connect(
                f"ws://127.0.0.1:{port}/ws",
                additional_headers={"Authorization": f"Bearer {kitchen_tok}"},
            ) as ws_kitchen,
        ):
            reg_a = json.loads(await ws_admin.recv())
            reg_k = json.loads(await ws_kitchen.recv())
            assert reg_a["type"] == "REGISTERED"
            assert reg_k["type"] == "REGISTERED"

            # Create direct bill -> Admin receives BILL_CREATED, Kitchen MUST NOT receive it
            bill_resp = await client.post(
                "/api/v1/bills",
                json={
                    "idempotency_key": str(uuid.uuid4()),
                    "order_type": "directCounter",
                    "items": [{"menuItemId": item_id, "qty": 1}],
                    "payment_mode": "cash",
                },
                headers={"Authorization": f"Bearer {admin_tok}"},
            )
            assert bill_resp.status_code == 201

            admin_msg = json.loads(await asyncio.wait_for(ws_admin.recv(), timeout=2.0))
            assert admin_msg["type"] == "BILL_CREATED"

            # Create KOT -> BOTH Admin and Kitchen receive KOT_CREATED
            kot_resp = await client.post(
                "/api/v1/kots",
                json={
                    "idempotency_key": str(uuid.uuid4()),
                    "source": "takeawayDirectBill",
                    "items": [{"menuItemId": item_id, "qty": 1}],
                },
                headers={"Authorization": f"Bearer {admin_tok}"},
            )
            assert kot_resp.status_code == 201

            # Kitchen's next message MUST be KOT_CREATED (skipping BILL_CREATED completely!)
            k_msg = json.loads(await asyncio.wait_for(ws_kitchen.recv(), timeout=2.0))
            assert k_msg["type"] == "KOT_CREATED"

            # Revoke kitchen session via logout -> kitchen WS closes with code 4003
            await client.post(
                "/api/v1/auth/logout",
                headers={"Authorization": f"Bearer {kitchen_tok}"},
            )
            with pytest.raises(websockets.exceptions.ConnectionClosed) as exc_info:
                await asyncio.wait_for(ws_kitchen.recv(), timeout=2.0)
            assert exc_info.value.rcvd is not None
            assert exc_info.value.rcvd.code == 4003
    finally:
        server.should_exit = True
        await server_task

    # Verify offline outbox batch drain + duplicate detection
    off_idem = str(uuid.uuid4())
    outbox_resp = await client.post(
        "/api/v1/sync/outbox",
        json={
            "items": [
                {
                    "idempotency_key": off_idem,
                    "entity": "bill",
                    "op": "create",
                    "payload": {
                        "bill_number": f"OFF-20261225-{uuid.uuid4().hex[:4].upper()}",
                        "order_type": "directCounter",
                        "items": [{"menuItemId": item_id, "qty": 1}],
                        "payment_mode": "cash",
                    },
                }
            ]
        },
        headers={"Authorization": f"Bearer {admin_tok}"},
    )
    assert outbox_resp.status_code == 200
    assert outbox_resp.json()["results"][0]["status"] == "synced"

    # Re-drain same outbox item -> returns 'duplicate'
    outbox_dup = await client.post(
        "/api/v1/sync/outbox",
        json={
            "items": [
                {
                    "idempotency_key": off_idem,
                    "entity": "bill",
                    "op": "create",
                    "payload": {
                        "bill_number": "OFF-20261225-9999",
                        "order_type": "directCounter",
                        "items": [{"menuItemId": item_id, "qty": 1}],
                        "payment_mode": "cash",
                    },
                }
            ]
        },
        headers={"Authorization": f"Bearer {admin_tok}"},
    )
    assert outbox_dup.status_code == 200
    assert outbox_dup.json()["results"][0]["status"] == "duplicate"
