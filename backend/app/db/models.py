from __future__ import annotations

import uuid
from datetime import datetime
from decimal import Decimal
from typing import Any

from sqlalchemy import (
    CHAR,
    BigInteger,
    Boolean,
    CheckConstraint,
    DateTime,
    Double,
    ForeignKey,
    Index,
    Integer,
    Numeric,
    Text,
    UniqueConstraint,
    func,
    text,
)
from sqlalchemy.dialects.postgresql import ARRAY, JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column

from .base import Base


class Restaurant(Base):
    __tablename__ = "restaurants"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=text("gen_random_uuid()")
    )
    slug: Mapped[str] = mapped_column(Text, nullable=False, unique=True)
    pairing_code: Mapped[str] = mapped_column(Text, nullable=False, unique=True)
    name: Mapped[str] = mapped_column(Text, nullable=False)
    tagline: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    owner_name: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    email: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    website: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    logo_base64: Mapped[str | None] = mapped_column(Text, nullable=True)
    address: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    phone: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    gstin: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    currency_symbol: Mapped[str] = mapped_column(Text, nullable=False, server_default="₹")
    gst_enabled_default: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default=text("true")
    )
    default_gst_percent: Mapped[Decimal] = mapped_column(
        Numeric(5, 2), nullable=False, server_default=text("5.00")
    )
    printer_paper_size: Mapped[str] = mapped_column(
        Text, nullable=False, server_default="mm80"
    )
    wifi_ssid: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    bill_footer_note: Mapped[str] = mapped_column(
        Text, nullable=False, server_default="Thank you for dining with us!"
    )
    enable_customer_self_order: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default=text("true")
    )
    require_waiter_qr_approval: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default=text("false")
    )
    high_ticket_verify_threshold: Mapped[Decimal] = mapped_column(
        Numeric(12, 2), nullable=False, server_default=text("3000.00")
    )
    hide_menu_when_closed: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default=text("false")
    )
    qr_signing_secret: Mapped[str] = mapped_column(Text, nullable=False)
    qr_key_version: Mapped[int] = mapped_column(Integer, nullable=False, server_default="1")
    qr_card_theme: Mapped[str | None] = mapped_column(Text, nullable=True)
    qr_accent_preset: Mapped[str | None] = mapped_column(Text, nullable=True)
    qr_show_table_badge: Mapped[bool | None] = mapped_column(Boolean, nullable=True)
    subscription_status: Mapped[str] = mapped_column(
        Text, nullable=False, server_default="active"
    )
    subscription_expires_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    owner_email: Mapped[str | None] = mapped_column(Text, nullable=True)
    owner_phone: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    city: Mapped[str] = mapped_column(Text, nullable=False, server_default="Ahmedabad")
    state_code: Mapped[str] = mapped_column(CHAR(2), nullable=False, server_default="24")
    custom_menu_url: Mapped[str | None] = mapped_column(Text, nullable=True)
    menu_url_mode: Mapped[str] = mapped_column(
        Text, nullable=False, server_default="platform_default"
    )
    allowed_menu_origins: Mapped[list[str]] = mapped_column(
        ARRAY(Text), nullable=False, server_default=text("'{}'::text[]")
    )
    onboarding_step: Mapped[str] = mapped_column(
        Text, nullable=False, server_default="registered"
    )
    plan_tier: Mapped[str] = mapped_column(Text, nullable=False, server_default="trial")
    grace_until: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )

    __table_args__ = (
        CheckConstraint(
            "printer_paper_size IN ('mm58', 'mm80', 'a4')",
            name="ck_restaurants_printer_paper_size",
        ),
        CheckConstraint(
            "subscription_status IN ('trial', 'active', 'grace', 'suspended')",
            name="ck_restaurants_subscription_status",
        ),
        CheckConstraint(
            "menu_url_mode IN ('platform_default', 'custom_cloudflare')",
            name="ck_restaurants_menu_url_mode",
        ),
        CheckConstraint(
            "onboarding_step IN ('registered', 'device_paired', 'menu_linked', 'live')",
            name="ck_restaurants_onboarding_step",
        ),
        CheckConstraint(
            "plan_tier IN ('trial', 'starter', 'pro', 'enterprise')",
            name="ck_restaurants_plan_tier",
        ),
        CheckConstraint(
            "logo_base64 IS NULL OR length(logo_base64) <= 450000",
            name="ck_restaurants_logo_base64_len",
        ),
        Index(
            "uq_restaurants_owner_email_lower",
            text("lower(owner_email)"),
            unique=True,
            postgresql_where=text("owner_email IS NOT NULL"),
        ),
    )


class RestaurantCounter(Base):
    __tablename__ = "restaurant_counters"

    restaurant_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("restaurants.id", ondelete="CASCADE"),
        primary_key=True,
    )
    next_kot_seq: Mapped[int] = mapped_column(BigInteger, nullable=False, server_default="1")
    next_bill_seq: Mapped[int] = mapped_column(BigInteger, nullable=False, server_default="1")
    next_audit_seq: Mapped[int] = mapped_column(BigInteger, nullable=False, server_default="1")
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )


class User(Base):
    __tablename__ = "users"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=text("gen_random_uuid()")
    )
    restaurant_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("restaurants.id", ondelete="CASCADE"), nullable=False
    )
    username: Mapped[str] = mapped_column(Text, nullable=False)
    display_name: Mapped[str] = mapped_column(Text, nullable=False)
    role: Mapped[str] = mapped_column(Text, nullable=False)
    pin_hash: Mapped[str] = mapped_column(Text, nullable=False)
    password_hash: Mapped[str] = mapped_column(Text, nullable=False)
    permissions: Mapped[dict[str, Any]] = mapped_column(
        JSONB, nullable=False, server_default=text("'{}'::jsonb")
    )
    is_active: Mapped[bool] = mapped_column(Boolean, nullable=False, server_default=text("true"))
    email: Mapped[str | None] = mapped_column(Text, nullable=True)
    is_owner: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default=text("false")
    )
    token_revoked_after: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )

    __table_args__ = (
        CheckConstraint(
            "role IN ('admin', 'manager', 'waiter', 'cashier', 'kitchen')",
            name="ck_users_role",
        ),
        UniqueConstraint("restaurant_id", "username", name="uq_users_tenant_username"),
        Index(
            "uq_users_owner_email_lower",
            text("lower(email)"),
            unique=True,
            postgresql_where=text("email IS NOT NULL AND is_owner = true"),
        ),
    )


class PairedDevice(Base):
    __tablename__ = "paired_devices"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=text("gen_random_uuid()")
    )
    restaurant_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("restaurants.id", ondelete="CASCADE"), nullable=False
    )
    device_id: Mapped[str] = mapped_column(Text, nullable=False)
    name: Mapped[str] = mapped_column(Text, nullable=False)
    platform: Mapped[str] = mapped_column(Text, nullable=False, server_default="unknown")
    is_print_host: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default=text("false")
    )
    auto_print_bills: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default=text("false")
    )
    auto_print_kots: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default=text("false")
    )
    last_seen_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )
    revoked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )

    __table_args__ = (
        UniqueConstraint("restaurant_id", "device_id", name="uq_paired_devices_tenant_device"),
    )


class RefreshToken(Base):
    __tablename__ = "refresh_tokens"

    jti: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True)
    family_id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), nullable=False)
    restaurant_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("restaurants.id", ondelete="CASCADE"), nullable=False
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    device_id: Mapped[str] = mapped_column(Text, nullable=False)
    token_hash: Mapped[str] = mapped_column(Text, nullable=False)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    used_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    revoked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )

    __table_args__ = (
        Index("idx_refresh_tokens_family", "family_id"),
        Index("idx_refresh_tokens_user", "restaurant_id", "user_id"),
    )


class MenuCategory(Base):
    __tablename__ = "menu_categories"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=text("gen_random_uuid()")
    )
    restaurant_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("restaurants.id", ondelete="CASCADE"), nullable=False
    )
    name: Mapped[str] = mapped_column(Text, nullable=False)
    sort_order: Mapped[int] = mapped_column(Integer, nullable=False, server_default="0")
    is_active: Mapped[bool] = mapped_column(Boolean, nullable=False, server_default=text("true"))
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )


class MenuItem(Base):
    __tablename__ = "menu_items"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=text("gen_random_uuid()")
    )
    restaurant_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("restaurants.id", ondelete="CASCADE"), nullable=False
    )
    category_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("menu_categories.id", ondelete="RESTRICT"),
        nullable=False,
    )
    name: Mapped[str] = mapped_column(Text, nullable=False)
    description: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    price: Mapped[Decimal] = mapped_column(Numeric(12, 2), nullable=False)
    gst_percent: Mapped[Decimal] = mapped_column(
        Numeric(5, 2), nullable=False, server_default=text("5.00")
    )
    dietary_type: Mapped[str] = mapped_column(Text, nullable=False, server_default="veg")
    variants: Mapped[list[dict[str, Any]]] = mapped_column(
        JSONB, nullable=False, server_default=text("'[]'::jsonb")
    )
    add_ons: Mapped[list[dict[str, Any]]] = mapped_column(
        JSONB, nullable=False, server_default=text("'[]'::jsonb")
    )
    is_available: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default=text("true")
    )
    sku: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    prep_time_minutes: Mapped[int] = mapped_column(Integer, nullable=False, server_default="12")
    sort_order: Mapped[int] = mapped_column(Integer, nullable=False, server_default="0")
    is_best_seller: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default=text("false")
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )

    __table_args__ = (
        CheckConstraint("price >= 0", name="ck_menu_items_price_non_neg"),
        CheckConstraint(
            "gst_percent >= 0 AND gst_percent <= 100", name="ck_menu_items_gst_range"
        ),
        CheckConstraint(
            "dietary_type IN ('veg', 'nonVeg', 'egg')", name="ck_menu_items_dietary"
        ),
        Index("idx_menu_items_tenant_cat", "restaurant_id", "category_id", "sort_order"),
    )


class RestaurantTable(Base):
    __tablename__ = "tables"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=text("gen_random_uuid()")
    )
    restaurant_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("restaurants.id", ondelete="CASCADE"), nullable=False
    )
    code: Mapped[str] = mapped_column(Text, nullable=False)
    name: Mapped[str] = mapped_column(Text, nullable=False)
    zone: Mapped[str] = mapped_column(Text, nullable=False, server_default="Main Hall")
    capacity: Mapped[int] = mapped_column(Integer, nullable=False, server_default="4")
    status: Mapped[str] = mapped_column(Text, nullable=False, server_default="free")
    current_session_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), nullable=True
    )
    pre_booked_guest_name: Mapped[str] = mapped_column(
        Text, nullable=False, server_default=""
    )
    pre_booked_time: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    pre_booked_note: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    pre_booked_by: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    pre_booked_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    last_pin_hmac: Mapped[str | None] = mapped_column(Text, nullable=True)
    shape: Mapped[str | None] = mapped_column(Text, nullable=True)
    layout_x: Mapped[float | None] = mapped_column(Double, nullable=True)
    layout_y: Mapped[float | None] = mapped_column(Double, nullable=True)
    layout_rotation_deg: Mapped[float] = mapped_column(
        Double, nullable=False, server_default="0"
    )
    qr_headline: Mapped[str] = mapped_column(
        Text, nullable=False, server_default="Scan to Order"
    )
    qr_accent_color_hex: Mapped[str] = mapped_column(
        Text, nullable=False, server_default="#0071E3"
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )

    __table_args__ = (
        CheckConstraint("capacity > 0", name="ck_tables_capacity_pos"),
        CheckConstraint(
            "status IN ('free', 'preBooked', 'draftCart', 'activeSession', 'billPrinted')",
            name="ck_tables_status",
        ),
        UniqueConstraint("restaurant_id", "code", name="uq_tables_tenant_code"),
    )


class TableSession(Base):
    __tablename__ = "table_sessions"

    session_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=text("gen_random_uuid()")
    )
    restaurant_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("restaurants.id", ondelete="CASCADE"), nullable=False
    )
    table_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("tables.id", ondelete="RESTRICT"), nullable=False
    )
    table_code: Mapped[str] = mapped_column(Text, nullable=False)
    status: Mapped[str] = mapped_column(Text, nullable=False, server_default="open")
    guest_count: Mapped[int] = mapped_column(Integer, nullable=False, server_default="2")
    customer_note: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    table_pin_hmac: Mapped[str | None] = mapped_column(Text, nullable=True)
    table_pin_cipher: Mapped[str | None] = mapped_column(Text, nullable=True)
    last_pin_hmac: Mapped[str | None] = mapped_column(Text, nullable=True)
    pin_version: Mapped[int] = mapped_column(Integer, nullable=False, server_default="1")
    pin_failed_attempts: Mapped[int] = mapped_column(
        Integer, nullable=False, server_default="0"
    )
    pin_rotated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )
    token_version: Mapped[int] = mapped_column(Integer, nullable=False, server_default="1")
    kot_ids: Mapped[list[str]] = mapped_column(
        JSONB, nullable=False, server_default=text("'[]'::jsonb")
    )
    opened_by_user_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id"), nullable=True
    )
    opened_by_name: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )
    closed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)

    __table_args__ = (
        CheckConstraint(
            "status IN ('open', 'billing', 'closed')", name="ck_table_sessions_status"
        ),
        CheckConstraint("guest_count > 0", name="ck_table_sessions_guest_count"),
        Index(
            "uq_one_open_session_per_table",
            "restaurant_id",
            "table_id",
            unique=True,
            postgresql_where=text("status <> 'closed'"),
        ),
        Index("idx_sessions_tenant_open", "restaurant_id", "status", "created_at"),
    )


class PendingQrOrder(Base):
    __tablename__ = "pending_qr_orders"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=text("gen_random_uuid()")
    )
    restaurant_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("restaurants.id", ondelete="CASCADE"), nullable=False
    )
    idempotency_key: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), nullable=False)
    session_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("table_sessions.session_id", ondelete="CASCADE"),
        nullable=False,
    )
    table_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("tables.id"), nullable=False
    )
    table_code: Mapped[str] = mapped_column(Text, nullable=False)
    items: Mapped[list[dict[str, Any]]] = mapped_column(JSONB, nullable=False)
    estimated_total: Mapped[Decimal] = mapped_column(
        Numeric(12, 2), nullable=False, server_default="0"
    )
    customer_note: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    status: Mapped[str] = mapped_column(Text, nullable=False, server_default="pending")
    kot_id: Mapped[uuid.UUID | None] = mapped_column(UUID(as_uuid=True), nullable=True)
    reviewed_by_user_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), nullable=True
    )
    reviewed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )

    __table_args__ = (
        CheckConstraint(
            "status IN ('pending', 'approved', 'rejected', 'expired')",
            name="ck_pending_qr_orders_status",
        ),
        UniqueConstraint(
            "restaurant_id", "idempotency_key", name="uq_pending_qr_tenant_idem"
        ),
    )


class KotOrder(Base):
    __tablename__ = "kots"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=text("gen_random_uuid()")
    )
    restaurant_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("restaurants.id", ondelete="CASCADE"), nullable=False
    )
    idempotency_key: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), nullable=False)
    kot_number: Mapped[str] = mapped_column(Text, nullable=False)
    session_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("table_sessions.session_id"), nullable=True
    )
    table_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("tables.id"), nullable=True
    )
    table_code: Mapped[str | None] = mapped_column(Text, nullable=True)
    source: Mapped[str] = mapped_column(Text, nullable=False)
    status: Mapped[str] = mapped_column(Text, nullable=False)
    items: Mapped[list[dict[str, Any]]] = mapped_column(JSONB, nullable=False)
    notes: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    created_by_user_id: Mapped[str] = mapped_column(Text, nullable=False)
    created_by_name: Mapped[str] = mapped_column(Text, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )
    prepared_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    ready_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    served_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)

    __table_args__ = (
        CheckConstraint(
            "source IN ('table', 'customerSelfOrder', 'takeawayDirectBill')",
            name="ck_kots_source",
        ),
        CheckConstraint(
            "status IN ('newOrder', 'preparing', 'ready', 'served', 'voided')",
            name="ck_kots_status",
        ),
        UniqueConstraint("restaurant_id", "idempotency_key", name="uq_kots_tenant_idem"),
        Index("idx_kots_tenant_status", "restaurant_id", "status", "created_at"),
        Index(
            "idx_kots_session",
            "restaurant_id",
            "session_id",
            postgresql_where=text("session_id IS NOT NULL"),
        ),
    )


class Bill(Base):
    __tablename__ = "bills"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=text("gen_random_uuid()")
    )
    restaurant_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("restaurants.id", ondelete="CASCADE"), nullable=False
    )
    idempotency_key: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), nullable=False)
    bill_number: Mapped[str] = mapped_column(Text, nullable=False)
    origin_mode: Mapped[str] = mapped_column(Text, nullable=False, server_default="cloud")
    order_type: Mapped[str] = mapped_column(Text, nullable=False)
    session_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("table_sessions.session_id"), nullable=True
    )
    table_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("tables.id"), nullable=True
    )
    table_code: Mapped[str | None] = mapped_column(Text, nullable=True)
    items: Mapped[list[dict[str, Any]]] = mapped_column(JSONB, nullable=False)
    subtotal: Mapped[Decimal] = mapped_column(Numeric(12, 2), nullable=False)
    gst_enabled: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default=text("true")
    )
    cgst_amount: Mapped[Decimal] = mapped_column(
        Numeric(12, 2), nullable=False, server_default="0"
    )
    sgst_amount: Mapped[Decimal] = mapped_column(
        Numeric(12, 2), nullable=False, server_default="0"
    )
    total_tax: Mapped[Decimal] = mapped_column(
        Numeric(12, 2), nullable=False, server_default="0"
    )
    tax_breakdown: Mapped[dict[str, Any]] = mapped_column(
        JSONB, nullable=False, server_default=text("'{}'::jsonb")
    )
    discount_type: Mapped[str] = mapped_column(Text, nullable=False, server_default="none")
    discount_value: Mapped[Decimal] = mapped_column(
        Numeric(12, 2), nullable=False, server_default="0"
    )
    discount_amount: Mapped[Decimal] = mapped_column(
        Numeric(12, 2), nullable=False, server_default="0"
    )
    grand_total: Mapped[Decimal] = mapped_column(Numeric(12, 2), nullable=False)
    payment_mode: Mapped[str] = mapped_column(Text, nullable=False)
    payment_breakdown: Mapped[dict[str, Any]] = mapped_column(
        JSONB, nullable=False, server_default=text("'{}'::jsonb")
    )
    cash_received: Mapped[Decimal] = mapped_column(
        Numeric(12, 2), nullable=False, server_default="0"
    )
    change_due: Mapped[Decimal] = mapped_column(
        Numeric(12, 2), nullable=False, server_default="0"
    )
    created_by_user_id: Mapped[str] = mapped_column(Text, nullable=False)
    created_by_name: Mapped[str] = mapped_column(Text, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )
    is_voided: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default=text("false")
    )
    void_reason: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    voided_by_user_id: Mapped[str | None] = mapped_column(Text, nullable=True)
    voided_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    customer_name: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    customer_phone: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    notes: Mapped[str] = mapped_column(Text, nullable=False, server_default="")

    __table_args__ = (
        CheckConstraint(
            "origin_mode IN ('cloud', 'offline_outbox')", name="ck_bills_origin_mode"
        ),
        CheckConstraint(
            "order_type IN ('table', 'directCounter', 'takeaway')", name="ck_bills_order_type"
        ),
        CheckConstraint("subtotal >= 0", name="ck_bills_subtotal"),
        CheckConstraint(
            "discount_type IN ('none', 'flatInr', 'percent')", name="ck_bills_discount_type"
        ),
        CheckConstraint("grand_total >= 0", name="ck_bills_grand_total"),
        CheckConstraint(
            "payment_mode IN ('cash', 'upi', 'card', 'split')", name="ck_bills_payment_mode"
        ),
        UniqueConstraint("restaurant_id", "idempotency_key", name="uq_bills_tenant_idem"),
        UniqueConstraint("restaurant_id", "bill_number", name="uq_bills_tenant_number"),
        Index(
            "uq_active_session_bill",
            "restaurant_id",
            "session_id",
            unique=True,
            postgresql_where=text("session_id IS NOT NULL AND is_voided = false"),
        ),
        Index("idx_bills_tenant_created", "restaurant_id", "created_at"),
    )


class Expense(Base):
    __tablename__ = "expenses"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=text("gen_random_uuid()")
    )
    restaurant_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("restaurants.id", ondelete="CASCADE"), nullable=False
    )
    idempotency_key: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), nullable=False)
    title: Mapped[str] = mapped_column(Text, nullable=False)
    category: Mapped[str] = mapped_column(Text, nullable=False)
    amount: Mapped[Decimal] = mapped_column(Numeric(12, 2), nullable=False)
    payment_mode: Mapped[str] = mapped_column(Text, nullable=False, server_default="cash")
    notes: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    expense_date: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    created_by_user_id: Mapped[str] = mapped_column(Text, nullable=False)
    created_by_name: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )

    __table_args__ = (
        CheckConstraint("amount >= 0", name="ck_expenses_amount"),
        UniqueConstraint("restaurant_id", "idempotency_key", name="uq_expenses_tenant_idem"),
        Index("idx_expenses_tenant_date", "restaurant_id", "expense_date"),
    )


class AuditLog(Base):
    __tablename__ = "audit_logs"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=text("gen_random_uuid()")
    )
    restaurant_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("restaurants.id", ondelete="CASCADE"), nullable=False
    )
    audit_seq: Mapped[int] = mapped_column(BigInteger, nullable=False)
    timestamp: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )
    category: Mapped[str] = mapped_column(Text, nullable=False)
    severity: Mapped[str] = mapped_column(Text, nullable=False, server_default="info")
    action: Mapped[str] = mapped_column(Text, nullable=False)
    message: Mapped[str] = mapped_column(Text, nullable=False)
    user_id: Mapped[str] = mapped_column(Text, nullable=False, server_default="system")
    user_name: Mapped[str] = mapped_column(Text, nullable=False, server_default="System")
    user_role: Mapped[str] = mapped_column(Text, nullable=False, server_default="system")
    device_id: Mapped[str] = mapped_column(Text, nullable=False, server_default="cloud")
    metadata_json: Mapped[dict[str, Any]] = mapped_column(
        "metadata", JSONB, nullable=False, server_default=text("'{}'::jsonb")
    )
    prev_hash: Mapped[str] = mapped_column(Text, nullable=False)
    entry_hash: Mapped[str] = mapped_column(Text, nullable=False)

    __table_args__ = (
        UniqueConstraint("restaurant_id", "audit_seq", name="uq_audit_tenant_seq"),
        Index("idx_audit_tenant_ts", "restaurant_id", "timestamp"),
    )


class SyncEvent(Base):
    __tablename__ = "sync_events"

    event_seq: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    restaurant_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("restaurants.id", ondelete="CASCADE"), nullable=False
    )
    event_type: Mapped[str] = mapped_column(Text, nullable=False)
    audience: Mapped[str] = mapped_column(Text, nullable=False)
    payload: Mapped[dict[str, Any]] = mapped_column(JSONB, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )

    __table_args__ = (
        CheckConstraint(
            "audience IN ('staff', 'kitchen', 'billing', 'all_tenant')",
            name="ck_sync_events_audience",
        ),
        Index("idx_sync_events_tenant_seq", "restaurant_id", "event_seq"),
    )


class SignupVerification(Base):
    __tablename__ = "signup_verifications"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=text("gen_random_uuid()")
    )
    email: Mapped[str] = mapped_column(Text, nullable=False)
    phone: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    otp_hash: Mapped[str] = mapped_column(Text, nullable=False)
    purpose: Mapped[str] = mapped_column(Text, nullable=False, server_default="register")
    attempts: Mapped[int] = mapped_column(Integer, nullable=False, server_default="0")
    ip_address: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    verified_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )

    __table_args__ = (
        CheckConstraint(
            "purpose IN ('register', 'reset_password')",
            name="ck_signup_verifications_purpose",
        ),
        CheckConstraint("attempts >= 0", name="ck_signup_verifications_attempts"),
        Index("idx_signup_verifications_email_created", text("lower(email)"), "created_at"),
    )


class TenantSubscription(Base):
    __tablename__ = "tenant_subscriptions"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=text("gen_random_uuid()")
    )
    restaurant_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("restaurants.id", ondelete="CASCADE"), nullable=False
    )
    plan_code: Mapped[str] = mapped_column(Text, nullable=False)
    status: Mapped[str] = mapped_column(Text, nullable=False, server_default="active")
    payment_provider: Mapped[str] = mapped_column(
        Text, nullable=False, server_default="trial"
    )
    provider_ref: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    amount_inr: Mapped[Decimal] = mapped_column(
        Numeric(12, 2), nullable=False, server_default=text("0.00")
    )
    starts_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )
    ends_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    notes: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )

    __table_args__ = (
        CheckConstraint(
            "status IN ('active', 'past_due', 'cancelled', 'expired')",
            name="ck_tenant_subscriptions_status",
        ),
        CheckConstraint("amount_inr >= 0", name="ck_tenant_subscriptions_amount_non_neg"),
        Index("idx_tenant_subscriptions_tenant_created", "restaurant_id", "created_at"),
    )


class StockItem(Base):
    __tablename__ = "stock_items"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=text("gen_random_uuid()")
    )
    restaurant_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("restaurants.id", ondelete="CASCADE"), nullable=False
    )
    name: Mapped[str] = mapped_column(Text, nullable=False)
    sku: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    category: Mapped[str] = mapped_column(Text, nullable=False, server_default="General")
    unit: Mapped[str] = mapped_column(Text, nullable=False, server_default="kg")
    current_qty: Mapped[Decimal] = mapped_column(
        Numeric(12, 3), nullable=False, server_default="0"
    )
    min_threshold: Mapped[Decimal] = mapped_column(
        Numeric(12, 3), nullable=False, server_default="5"
    )
    par_level: Mapped[Decimal] = mapped_column(
        Numeric(12, 3), nullable=False, server_default="20"
    )
    unit_cost: Mapped[Decimal] = mapped_column(
        Numeric(12, 2), nullable=False, server_default="0"
    )
    supplier_name: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    supplier_phone: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    storage_location: Mapped[str] = mapped_column(
        Text, nullable=False, server_default="Dry Store Rack"
    )
    linked_menu_item_ids: Mapped[list[str]] = mapped_column(
        JSONB, nullable=False, server_default=text("'[]'::jsonb")
    )
    notes: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    is_active: Mapped[bool] = mapped_column(Boolean, nullable=False, server_default=text("true"))
    last_restocked_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )

    __table_args__ = (
        CheckConstraint("current_qty >= 0", name="ck_stock_items_qty_non_neg"),
        CheckConstraint("min_threshold >= 0", name="ck_stock_items_min_non_neg"),
        CheckConstraint("par_level >= 0", name="ck_stock_items_par_non_neg"),
        CheckConstraint("unit_cost >= 0", name="ck_stock_items_cost_non_neg"),
        Index("idx_stock_items_tenant_cat", "restaurant_id", "category", "name"),
    )


class StockMovement(Base):
    __tablename__ = "stock_movements"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=text("gen_random_uuid()")
    )
    restaurant_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("restaurants.id", ondelete="CASCADE"), nullable=False
    )
    stock_item_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("stock_items.id", ondelete="CASCADE"), nullable=False
    )
    stock_item_name: Mapped[str] = mapped_column(Text, nullable=False)
    unit: Mapped[str] = mapped_column(Text, nullable=False, server_default="kg")
    movement_type: Mapped[str] = mapped_column(Text, nullable=False)
    quantity_delta: Mapped[Decimal] = mapped_column(Numeric(12, 3), nullable=False)
    quantity_before: Mapped[Decimal] = mapped_column(Numeric(12, 3), nullable=False)
    quantity_after: Mapped[Decimal] = mapped_column(Numeric(12, 3), nullable=False)
    unit_cost: Mapped[Decimal] = mapped_column(
        Numeric(12, 2), nullable=False, server_default="0"
    )
    total_cost: Mapped[Decimal] = mapped_column(
        Numeric(12, 2), nullable=False, server_default="0"
    )
    reason: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    reference_note: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    supplier_name: Mapped[str] = mapped_column(Text, nullable=False, server_default="")
    performed_by_user_id: Mapped[str] = mapped_column(
        Text, nullable=False, server_default="system"
    )
    performed_by_name: Mapped[str] = mapped_column(
        Text, nullable=False, server_default="System"
    )
    idempotency_key: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )

    __table_args__ = (
        CheckConstraint("quantity_after >= 0", name="ck_stock_movements_after_non_neg"),
        Index("idx_stock_movements_tenant_created", "restaurant_id", "created_at"),
        Index("idx_stock_movements_item", "restaurant_id", "stock_item_id", "created_at"),
    )
