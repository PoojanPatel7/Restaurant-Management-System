from __future__ import annotations

import asyncio
import uuid
from decimal import Decimal
from typing import Any

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.config import Settings, get_settings
from app.core.security import default_permissions_for_role, generate_secret_key, hash_secret
from app.db.models import (
    MenuCategory,
    MenuItem,
    Restaurant,
    RestaurantCounter,
    RestaurantTable,
    User,
)
from app.db.session import create_engine_and_sessionmaker, with_public_lookup, with_tenant


async def seed_demo_restaurant(
    session_maker: async_sessionmaker[AsyncSession],
    *,
    slug: str = "dawat-bistro",
    pairing_code: str = "BISTRO-104",
    name: str = "Dawat OS Bistro & Cafe",
    owner_email: str | None = None,
    settings: Settings | None = None,
) -> dict[str, Any]:
    cfg = settings or get_settings()
    eff_owner_email = (
        owner_email.strip().lower()
        if owner_email and owner_email.strip()
        else ("owner@dawatbistro.in" if slug == "dawat-bistro" else f"owner@{slug}.local")
    )
    async with with_public_lookup(session_maker) as pub_db:
        existing = (
            await pub_db.execute(select(Restaurant).where(Restaurant.slug == slug))
        ).scalar_one_or_none()
        if existing is not None:
            return {"restaurant_id": str(existing.id), "slug": existing.slug, "seeded": False}

        rest_id = uuid.uuid4()
        rest = Restaurant(
            id=rest_id,
            slug=slug,
            pairing_code=pairing_code,
            name=name,
            address="Sindhu Bhavan Road, Bodakdev, Ahmedabad 380054",
            phone="+91 79 4000 1234",
            gstin="24AABCU9603R1ZM",
            owner_email=eff_owner_email,
            owner_phone="+91 79 4000 1234",
            city="Ahmedabad",
            state_code="24",
            plan_tier="trial",
            onboarding_step="live",
            currency_symbol="₹",
            gst_enabled_default=True,
            default_gst_percent=Decimal("5.00"),
            enable_customer_self_order=True,
            require_waiter_qr_approval=False,
            high_ticket_verify_threshold=Decimal("3000.00"),
            qr_signing_secret=generate_secret_key(32),
            qr_key_version=1,
        )
        pub_db.add(rest)
        pub_db.add(RestaurantCounter(restaurant_id=rest_id))

    async with with_tenant(session_maker, rest_id) as db:
        staff_specs = [
            ("admin", "Owner Admin", "admin", "1234", "admin123"),
            ("manager", "Rohan Mehta", "manager", "2222", "manager123"),
            ("waiter", "Priya Nair", "waiter", "3333", "waiter123"),
            ("kitchen", "Chef Arjun", "kitchen", "4444", "kitchen123"),
            ("cashier", "Karan Shah", "cashier", "5555", "cashier123"),
        ]
        for uname, dname, role, pin, pw in staff_specs:
            db.add(
                User(
                    id=uuid.uuid4(),
                    restaurant_id=rest_id,
                    username=uname,
                    display_name=dname,
                    role=role,
                    email=eff_owner_email if uname == "admin" else None,
                    is_owner=(uname == "admin"),
                    pin_hash=hash_secret(pin, cfg),
                    password_hash=hash_secret(pw, cfg),
                    permissions=default_permissions_for_role(role),
                    is_active=True,
                )
            )

        cat_starters = MenuCategory(
            id=uuid.uuid4(), restaurant_id=rest_id, name="Starters", sort_order=1
        )
        cat_mains = MenuCategory(
            id=uuid.uuid4(), restaurant_id=rest_id, name="Mains", sort_order=2
        )
        cat_bevs = MenuCategory(
            id=uuid.uuid4(), restaurant_id=rest_id, name="Beverages", sort_order=3
        )
        db.add_all([cat_starters, cat_mains, cat_bevs])
        await db.flush()

        db.add_all(
            [
                MenuItem(
                    id=uuid.uuid4(),
                    restaurant_id=rest_id,
                    category_id=cat_starters.id,
                    name="Charcoal Paneer Tikka",
                    price=Decimal("280.00"),
                    gst_percent=Decimal("5.00"),
                    dietary_type="veg",
                    variants=[
                        {"name": "Half (4 pcs)", "price": 180.0},
                        {"name": "Full (8 pcs)", "price": 280.0},
                    ],
                    add_ons=[{"name": "Extra Mint Chutney", "price": 25.0}],
                    sort_order=1,
                    is_best_seller=True,
                ),
                MenuItem(
                    id=uuid.uuid4(),
                    restaurant_id=rest_id,
                    category_id=cat_mains.id,
                    name="Old Delhi Butter Chicken",
                    price=Decimal("420.00"),
                    gst_percent=Decimal("5.00"),
                    dietary_type="nonVeg",
                    variants=[
                        {"name": "Regular", "price": 420.0},
                        {"name": "Family Bowl", "price": 690.0},
                    ],
                    add_ons=[{"name": "Butter Naan", "price": 55.0}],
                    sort_order=1,
                    is_best_seller=True,
                ),
                MenuItem(
                    id=uuid.uuid4(),
                    restaurant_id=rest_id,
                    category_id=cat_bevs.id,
                    name="Artisan Espresso Tonic",
                    price=Decimal("220.00"),
                    gst_percent=Decimal("18.00"),
                    dietary_type="veg",
                    sort_order=1,
                ),
            ]
        )

        for idx in range(1, 5):
            code = f"T0{idx}"
            db.add(
                RestaurantTable(
                    id=uuid.uuid4(),
                    restaurant_id=rest_id,
                    code=code,
                    name=f"Table 0{idx}",
                    zone="Main Hall",
                    capacity=4,
                    qr_headline=f"Scan to Order · {code}",
                )
            )

    return {
        "restaurant_id": str(rest_id),
        "slug": slug,
        "pairing_code": pairing_code,
        "seeded": True,
    }


async def _cli() -> None:
    cfg = get_settings()
    engine, maker = create_engine_and_sessionmaker(cfg.database_url)
    try:
        res = await seed_demo_restaurant(maker, settings=cfg)
        print(res)
    finally:
        await engine.dispose()


if __name__ == "__main__":
    asyncio.run(_cli())
