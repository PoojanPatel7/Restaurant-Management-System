from __future__ import annotations

import asyncio
import os
import shutil
import socket
import subprocess
import uuid
from pathlib import Path
from typing import Any

import pytest
import uvicorn
from httpx import AsyncClient

from app.seed import seed_demo_restaurant
from tests.conftest import login_staff

REPO_ROOT = Path(__file__).resolve().parents[2]
CONTRACT_DART_REL = "backend/tests/flutter_live_contract.dart"


def _free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


class _NoSignalServer(uvicorn.Server):
    def install_signal_handlers(self) -> None:
        return None


def _run_subprocess(cmd: list[str], env: dict[str, str], cwd: Path) -> subprocess.CompletedProcess[str]:
    return subprocess.run(  # noqa: S603
        cmd,
        cwd=str(cwd),
        env=env,
        capture_output=True,
        text=True,
        timeout=180,
    )


@pytest.mark.asyncio
async def test_flutter_client_live_http_and_ws_contract_against_fastapi(
    app_instance: Any,
    test_settings: Any,
    client: AsyncClient,
) -> None:
    """Boot a real Uvicorn FastAPI + PostgreSQL 18 server and execute Flutter's real
    `CloudSyncService`, `AppDataRepository`, `CustomerQrService`, and `BillCalculator`
    end-to-end against it over TCP HTTP & WebSocket (zero mocked delegates)."""
    flutter_exe = shutil.which("flutter")
    assert flutter_exe is not None, "Flutter CLI must be installed on PATH to run contract tests."

    maker = app_instance.state.session_maker
    suffix = uuid.uuid4().hex[:6]
    pairing_code = f"C-{suffix.upper()}"
    seeded = await seed_demo_restaurant(
        maker,
        slug=f"contract-{suffix}",
        pairing_code=pairing_code,
        name=f"Contract Cafe {suffix}",
        settings=test_settings,
    )
    rid = seeded["restaurant_id"]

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
            raise TimeoutError("Contract FastAPI server did not start in time")
        await asyncio.sleep(0.05)

    try:
        env = dict(os.environ)
        env["PLATEGRID_CONTRACT_URL"] = f"http://127.0.0.1:{port}"
        env["PLATEGRID_PAIRING_CODE"] = pairing_code

        proc = await asyncio.to_thread(
            _run_subprocess,
            [flutter_exe, "test", "--no-pub", CONTRACT_DART_REL],
            env,
            REPO_ROOT,
        )
        assert proc.returncode == 0, (
            f"Flutter live contract test failed (exit={proc.returncode}):\n"
            f"STDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}"
        )

        # Independently verify PostgreSQL persistence of every mutation committed by Flutter
        admin_tok, _ = await login_staff(
            client, restaurant_id=rid, username="admin", pin="1234", device_id="verify-contract"
        )
        hdr = {"Authorization": f"Bearer {admin_tok}"}

        menu_data = (await client.get("/api/v1/menu", headers=hdr)).json()
        assert any(
            m["name"] == "Contract Truffle Kulcha" and float(m["price"]) == 215.0
            for m in menu_data["items"]
        )
        assert not any(m["name"] == "Alias Saffron Lassi" for m in menu_data["items"])

        accts = (await client.get("/api/v1/accounts", headers=hdr)).json()
        assert any(
            a["username"] == "contract.waiter" and a["display_name"] == "Contract Waiter Updated"
            for a in accts
        )

        expenses = (await client.get("/api/v1/expenses", headers=hdr)).json()
        assert any(
            e["title"] == "Fresh Mint & Herbs"
            and float(e["amount"]) == 420.0
            and e["payment_mode"] == "upi"
            for e in expenses
        )

        kots = (await client.get("/api/v1/kots", headers=hdr)).json()
        assert any(k["status"] == "voided" for k in kots)
        assert any(
            any(it["name"] == "Chef Special Platter" for it in k["items"])
            for k in kots
        )

        bills = (await client.get("/api/v1/bills", headers=hdr)).json()
        assert any(
            float(b["grand_total"]) == 420.0
            and any(it["name"] == "Catering Box" for it in b["items"])
            for b in bills
        )

        cfg = (await client.get("/api/v1/config", headers=hdr)).json()
        assert cfg["enable_customer_self_order"] is False
        assert cfg["hide_menu_when_closed"] is False
    finally:
        server.should_exit = True
        server.force_exit = True
        try:
            await asyncio.wait_for(task, timeout=5.0)
        except TimeoutError:
            task.cancel()
            await asyncio.gather(task, return_exceptions=True)
