from __future__ import annotations

import os
import shutil
import socket
import subprocess
import tempfile
import uuid
from collections.abc import AsyncIterator, Iterator
from pathlib import Path
from typing import Any

import psycopg
import pytest
import pytest_asyncio
from alembic.config import Config
from httpx import ASGITransport, AsyncClient
from sqlalchemy.ext.asyncio import AsyncEngine, AsyncSession, async_sessionmaker

from alembic import command
from app.config import Settings
from app.core.rate_limit import rate_limiter
from app.db.session import create_engine_and_sessionmaker
from app.main import create_app
from app.seed import seed_demo_restaurant

BACKEND_DIR = Path(__file__).resolve().parent.parent


def _find_pg_bin(exe: str) -> str:
    found = shutil.which(exe)
    if found:
        return found
    candidate = Path(r"C:\Program Files\PostgreSQL\18\bin") / exe
    if candidate.exists():
        return str(candidate)
    raise RuntimeError(f"PostgreSQL binary not found: {exe}")


def _free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


@pytest.fixture(scope="session")
def pg_urls() -> Iterator[tuple[str, str]]:
    """Provide (app_url, migration_url) backed by real PostgreSQL 18 + FORCE RLS."""
    env_app = os.environ.get("TEST_DATABASE_URL")
    env_mig = os.environ.get("TEST_MIGRATION_DATABASE_URL")
    if env_app and env_mig:
        yield env_app, env_mig
        return

    initdb = _find_pg_bin("initdb.exe" if os.name == "nt" else "initdb")
    pg_ctl = _find_pg_bin("pg_ctl.exe" if os.name == "nt" else "pg_ctl")
    port = _free_port()
    tmp_dir = Path(tempfile.mkdtemp(prefix="pg_test_"))
    data_dir = tmp_dir / "data"
    log_file = tmp_dir / "postgres.log"

    subprocess.run(  # noqa: S603
        [
            initdb,
            "-D",
            str(data_dir),
            "-U",
            "postgres",
            "-A",
            "trust",
            "--encoding=UTF8",
            "--locale=C",
            "--no-sync",
        ],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    subprocess.run(  # noqa: S603
        [
            pg_ctl,
            "-D",
            str(data_dir),
            "-l",
            str(log_file),
            "-o",
            f"-p {port} -c listen_addresses=127.0.0.1 -F -c synchronous_commit=off",
            "-w",
            "start",
        ],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )

    try:
        with psycopg.connect(
            f"postgresql://postgres@127.0.0.1:{port}/postgres", autocommit=True
        ) as conn:
            conn.execute("CREATE DATABASE plategrid_test;")

        mig_url = f"postgresql+asyncpg://postgres@127.0.0.1:{port}/plategrid_test"
        app_url = (
            "postgresql+asyncpg://plategrid_app:plategrid_app_dev_secret"
            f"@127.0.0.1:{port}/plategrid_test"
        )

        alembic_cfg = Config(str(BACKEND_DIR / "alembic.ini"))
        alembic_cfg.set_main_option("script_location", str(BACKEND_DIR / "alembic"))
        alembic_cfg.set_main_option("sqlalchemy.url", mig_url)
        command.upgrade(alembic_cfg, "head")

        yield app_url, mig_url
    finally:
        subprocess.run(  # noqa: S603
            [pg_ctl, "-D", str(data_dir), "-m", "immediate", "-w", "stop"],
            check=False,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        shutil.rmtree(tmp_dir, ignore_errors=True)


@pytest.fixture(scope="session")
def test_settings(pg_urls: tuple[str, str]) -> Settings:
    app_url, mig_url = pg_urls
    return Settings(
        environment="test",
        database_url=app_url,
        migration_database_url=mig_url,
        redis_url=None,
        jwt_secret_key="test-jwt-secret-key-at-least-32-bytes-long-001",
        guest_cookie_secret="test-guest-cookie-secret-at-least-32-bytes-002",
        table_pin_pepper="test-table-pin-pepper-at-least-32-bytes-long-003",
        pin_encryption_key="test-pin-encryption-key-at-least-32-bytes-004",
        cookie_secure=True,
        argon2_time_cost=1,
        argon2_memory_cost=8192,
        argon2_parallelism=1,
    )


@pytest_asyncio.fixture(scope="session")
async def app_instance(test_settings: Settings) -> AsyncIterator[Any]:
    app = create_app(test_settings)
    async with app.router.lifespan_context(app):
        yield app


@pytest_asyncio.fixture(scope="session")
async def admin_engine(
    test_settings: Settings,
) -> AsyncIterator[tuple[AsyncEngine, async_sessionmaker[AsyncSession]]]:
    engine, maker = create_engine_and_sessionmaker(test_settings.effective_migration_url)
    try:
        yield engine, maker
    finally:
        await engine.dispose()


@pytest.fixture(autouse=True)
def _reset_rate_limiter() -> None:
    rate_limiter.reset_memory()


@pytest_asyncio.fixture
async def client(app_instance: Any) -> AsyncIterator[AsyncClient]:
    transport = ASGITransport(app=app_instance)
    async with AsyncClient(transport=transport, base_url="https://testserver") as ac:
        yield ac


@pytest_asyncio.fixture
async def seeded_tenants(
    app_instance: Any, test_settings: Settings
) -> dict[str, dict[str, Any]]:
    maker = app_instance.state.session_maker
    suffix = uuid.uuid4().hex[:6]
    a = await seed_demo_restaurant(
        maker,
        slug=f"bistro-a-{suffix}",
        pairing_code=f"A-{suffix.upper()}",
        name="Bistro Alpha",
        settings=test_settings,
    )
    b = await seed_demo_restaurant(
        maker,
        slug=f"bistro-b-{suffix}",
        pairing_code=f"B-{suffix.upper()}",
        name="Bistro Beta",
        settings=test_settings,
    )
    return {"a": a, "b": b}


async def login_staff(
    client: AsyncClient,
    *,
    restaurant_id: str,
    username: str,
    pin: str,
    device_id: str = "test-term-1",
) -> tuple[str, dict[str, Any]]:
    resp = await client.post(
        "/api/v1/auth/pin",
        json={
            "restaurant_id": restaurant_id,
            "username": username,
            "pin": pin,
            "device_id": device_id,
        },
    )
    assert resp.status_code == 200, resp.text
    data = resp.json()
    return data["access_token"], data
