from __future__ import annotations

import uuid
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from sqlalchemy import text
from sqlalchemy.ext.asyncio import (
    AsyncEngine,
    AsyncSession,
    async_sessionmaker,
    create_async_engine,
)


def create_engine_and_sessionmaker(
    database_url: str,
    *,
    pooler_mode: str = "direct",
    pool_size: int = 10,
    max_overflow: int = 10,
) -> tuple[AsyncEngine, async_sessionmaker[AsyncSession]]:
    is_tx_pooler = pooler_mode.strip().lower() == "transaction"
    effective_pool_size = min(max(1, pool_size), 10) if is_tx_pooler else max(1, pool_size)
    effective_max_overflow = (
        min(max(0, max_overflow), 10) if is_tx_pooler else max(0, max_overflow)
    )
    connect_args: dict[str, int] = (
        {"statement_cache_size": 0, "prepared_statement_cache_size": 0}
        if is_tx_pooler
        else {}
    )
    engine = create_async_engine(
        database_url,
        pool_pre_ping=True,
        pool_recycle=300,
        pool_size=effective_pool_size,
        max_overflow=effective_max_overflow,
        connect_args=connect_args,
    )
    maker = async_sessionmaker(engine, expire_on_commit=False, class_=AsyncSession)
    return engine, maker


@asynccontextmanager
async def with_tenant(
    session_maker: async_sessionmaker[AsyncSession],
    restaurant_id: uuid.UUID | str,
) -> AsyncIterator[AsyncSession]:
    """Open an ACID transaction pinned to `app.restaurant_id` for PostgreSQL FORCE RLS."""
    rid_str = str(uuid.UUID(str(restaurant_id)))
    async with session_maker() as session:
        async with session.begin():
            await session.execute(
                text("SELECT set_config('app.restaurant_id', :rid, true)"),
                {"rid": rid_str},
            )
            yield session


@asynccontextmanager
async def with_public_lookup(
    session_maker: async_sessionmaker[AsyncSession],
) -> AsyncIterator[AsyncSession]:
    """Open a read/lookup transaction without tenant GUC (can only read non-RLS tables)."""
    async with session_maker() as session:
        async with session.begin():
            await session.execute(text("SELECT set_config('app.restaurant_id', '', true)"))
            yield session
