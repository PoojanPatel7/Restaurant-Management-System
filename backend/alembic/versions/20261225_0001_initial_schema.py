"""Initial multi-tenant PlateGrid Cloud schema with FORCE RLS, atomic counters,
void immutability triggers, and hash-chained audit logs.

Revision ID: 20261225_0001
Revises: None
Create Date: 2026-12-25 15:50:00
"""
from __future__ import annotations

import os
from collections.abc import Sequence

import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

from alembic import op

revision: str = "20261225_0001"
down_revision: str | Sequence[str] | None = None
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

TENANT_TABLES: tuple[str, ...] = (
    "users",
    "paired_devices",
    "refresh_tokens",
    "menu_categories",
    "menu_items",
    "tables",
    "table_sessions",
    "pending_qr_orders",
    "kots",
    "bills",
    "expenses",
    "audit_logs",
    "sync_events",
)


def upgrade() -> None:
    op.execute("CREATE EXTENSION IF NOT EXISTS pgcrypto;")

    app_pw = os.environ.get("APP_DB_PASSWORD", "plategrid_app_dev_secret")
    op.execute(
        sa.text("SELECT set_config('app.migrate_app_pw', :pw, true)").bindparams(pw=app_pw)
    )
    op.execute(
        """
        DO $$
        BEGIN
            IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'plategrid_app') THEN
                EXECUTE format(
                    'CREATE ROLE plategrid_app LOGIN NOSUPERUSER '
                    'NOCREATEDB NOCREATEROLE NOBYPASSRLS PASSWORD %L',
                    current_setting('app.migrate_app_pw', true)
                );
            END IF;
        END $$;
        """
    )

    op.execute(
        """
        CREATE OR REPLACE FUNCTION set_updated_at()
        RETURNS TRIGGER AS $$
        BEGIN
            NEW.updated_at = now();
            RETURN NEW;
        END;
        $$ LANGUAGE plpgsql;
        """
    )

    op.create_table(
        "restaurants",
        sa.Column(
            "id",
            postgresql.UUID(as_uuid=True),
            primary_key=True,
            server_default=sa.text("gen_random_uuid()"),
        ),
        sa.Column("slug", sa.Text(), nullable=False, unique=True),
        sa.Column("pairing_code", sa.Text(), nullable=False, unique=True),
        sa.Column("name", sa.Text(), nullable=False),
        sa.Column("address", sa.Text(), nullable=False, server_default=""),
        sa.Column("phone", sa.Text(), nullable=False, server_default=""),
        sa.Column("gstin", sa.Text(), nullable=False, server_default=""),
        sa.Column("currency_symbol", sa.Text(), nullable=False, server_default="₹"),
        sa.Column(
            "gst_enabled_default", sa.Boolean(), nullable=False, server_default=sa.text("true")
        ),
        sa.Column(
            "default_gst_percent", sa.Numeric(5, 2), nullable=False, server_default=sa.text("5.00")
        ),
        sa.Column("printer_paper_size", sa.Text(), nullable=False, server_default="mm80"),
        sa.Column("wifi_ssid", sa.Text(), nullable=False, server_default=""),
        sa.Column(
            "bill_footer_note",
            sa.Text(),
            nullable=False,
            server_default="Thank you for dining with us!",
        ),
        sa.Column(
            "enable_customer_self_order",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("true"),
        ),
        sa.Column(
            "require_waiter_qr_approval",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("false"),
        ),
        sa.Column(
            "high_ticket_verify_threshold",
            sa.Numeric(12, 2),
            nullable=False,
            server_default=sa.text("3000.00"),
        ),
        sa.Column(
            "hide_menu_when_closed",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("false"),
        ),
        sa.Column("qr_signing_secret", sa.Text(), nullable=False),
        sa.Column("qr_key_version", sa.Integer(), nullable=False, server_default="1"),
        sa.Column("qr_card_theme", sa.Text(), nullable=True),
        sa.Column("qr_accent_preset", sa.Text(), nullable=True),
        sa.Column("qr_show_table_badge", sa.Boolean(), nullable=True),
        sa.Column("subscription_status", sa.Text(), nullable=False, server_default="active"),
        sa.Column("subscription_expires_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.CheckConstraint(
            "printer_paper_size IN ('mm58', 'mm80', 'a4')",
            name="ck_restaurants_printer_paper_size",
        ),
        sa.CheckConstraint(
            "subscription_status IN ('trial', 'active', 'grace', 'suspended')",
            name="ck_restaurants_subscription_status",
        ),
    )

    op.create_table(
        "restaurant_counters",
        sa.Column(
            "restaurant_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("restaurants.id", ondelete="CASCADE"),
            primary_key=True,
        ),
        sa.Column("next_kot_seq", sa.BigInteger(), nullable=False, server_default="1"),
        sa.Column("next_bill_seq", sa.BigInteger(), nullable=False, server_default="1"),
        sa.Column("next_audit_seq", sa.BigInteger(), nullable=False, server_default="1"),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
    )

    op.create_table(
        "users",
        sa.Column(
            "id",
            postgresql.UUID(as_uuid=True),
            primary_key=True,
            server_default=sa.text("gen_random_uuid()"),
        ),
        sa.Column(
            "restaurant_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("restaurants.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("username", sa.Text(), nullable=False),
        sa.Column("display_name", sa.Text(), nullable=False),
        sa.Column("role", sa.Text(), nullable=False),
        sa.Column("pin_hash", sa.Text(), nullable=False),
        sa.Column("password_hash", sa.Text(), nullable=False),
        sa.Column(
            "permissions",
            postgresql.JSONB(),
            nullable=False,
            server_default=sa.text("'{}'::jsonb"),
        ),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default=sa.text("true")),
        sa.Column("token_revoked_after", sa.DateTime(timezone=True), nullable=True),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.CheckConstraint(
            "role IN ('admin', 'manager', 'waiter', 'cashier', 'kitchen')", name="ck_users_role"
        ),
        sa.UniqueConstraint("restaurant_id", "username", name="uq_users_tenant_username"),
    )

    op.create_table(
        "paired_devices",
        sa.Column(
            "id",
            postgresql.UUID(as_uuid=True),
            primary_key=True,
            server_default=sa.text("gen_random_uuid()"),
        ),
        sa.Column(
            "restaurant_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("restaurants.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("device_id", sa.Text(), nullable=False),
        sa.Column("name", sa.Text(), nullable=False),
        sa.Column("platform", sa.Text(), nullable=False, server_default="unknown"),
        sa.Column("is_print_host", sa.Boolean(), nullable=False, server_default=sa.text("false")),
        sa.Column(
            "auto_print_bills", sa.Boolean(), nullable=False, server_default=sa.text("false")
        ),
        sa.Column("auto_print_kots", sa.Boolean(), nullable=False, server_default=sa.text("false")),
        sa.Column(
            "last_seen_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.Column("revoked_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.UniqueConstraint("restaurant_id", "device_id", name="uq_paired_devices_tenant_device"),
    )

    op.create_table(
        "refresh_tokens",
        sa.Column("jti", postgresql.UUID(as_uuid=True), primary_key=True),
        sa.Column("family_id", postgresql.UUID(as_uuid=True), nullable=False),
        sa.Column(
            "restaurant_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("restaurants.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "user_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("users.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("device_id", sa.Text(), nullable=False),
        sa.Column("token_hash", sa.Text(), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("used_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("revoked_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
    )
    op.create_index("idx_refresh_tokens_family", "refresh_tokens", ["family_id"])
    op.create_index("idx_refresh_tokens_user", "refresh_tokens", ["restaurant_id", "user_id"])

    op.create_table(
        "menu_categories",
        sa.Column(
            "id",
            postgresql.UUID(as_uuid=True),
            primary_key=True,
            server_default=sa.text("gen_random_uuid()"),
        ),
        sa.Column(
            "restaurant_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("restaurants.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("name", sa.Text(), nullable=False),
        sa.Column("sort_order", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default=sa.text("true")),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
    )

    op.create_table(
        "menu_items",
        sa.Column(
            "id",
            postgresql.UUID(as_uuid=True),
            primary_key=True,
            server_default=sa.text("gen_random_uuid()"),
        ),
        sa.Column(
            "restaurant_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("restaurants.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "category_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("menu_categories.id", ondelete="RESTRICT"),
            nullable=False,
        ),
        sa.Column("name", sa.Text(), nullable=False),
        sa.Column("description", sa.Text(), nullable=False, server_default=""),
        sa.Column("price", sa.Numeric(12, 2), nullable=False),
        sa.Column("gst_percent", sa.Numeric(5, 2), nullable=False, server_default=sa.text("5.00")),
        sa.Column("dietary_type", sa.Text(), nullable=False, server_default="veg"),
        sa.Column(
            "variants", postgresql.JSONB(), nullable=False, server_default=sa.text("'[]'::jsonb")
        ),
        sa.Column(
            "add_ons", postgresql.JSONB(), nullable=False, server_default=sa.text("'[]'::jsonb")
        ),
        sa.Column("is_available", sa.Boolean(), nullable=False, server_default=sa.text("true")),
        sa.Column("sku", sa.Text(), nullable=False, server_default=""),
        sa.Column("prep_time_minutes", sa.Integer(), nullable=False, server_default="12"),
        sa.Column("sort_order", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("is_best_seller", sa.Boolean(), nullable=False, server_default=sa.text("false")),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.CheckConstraint("price >= 0", name="ck_menu_items_price_non_neg"),
        sa.CheckConstraint(
            "gst_percent >= 0 AND gst_percent <= 100", name="ck_menu_items_gst_range"
        ),
        sa.CheckConstraint(
            "dietary_type IN ('veg', 'nonVeg', 'egg')", name="ck_menu_items_dietary"
        ),
    )
    op.create_index(
        "idx_menu_items_tenant_cat", "menu_items", ["restaurant_id", "category_id", "sort_order"]
    )

    op.create_table(
        "tables",
        sa.Column(
            "id",
            postgresql.UUID(as_uuid=True),
            primary_key=True,
            server_default=sa.text("gen_random_uuid()"),
        ),
        sa.Column(
            "restaurant_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("restaurants.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("code", sa.Text(), nullable=False),
        sa.Column("name", sa.Text(), nullable=False),
        sa.Column("zone", sa.Text(), nullable=False, server_default="Main Hall"),
        sa.Column("capacity", sa.Integer(), nullable=False, server_default="4"),
        sa.Column("status", sa.Text(), nullable=False, server_default="free"),
        sa.Column("current_session_id", postgresql.UUID(as_uuid=True), nullable=True),
        sa.Column("last_pin_hmac", sa.Text(), nullable=True),
        sa.Column("shape", sa.Text(), nullable=True),
        sa.Column("layout_x", sa.Double(), nullable=True),
        sa.Column("layout_y", sa.Double(), nullable=True),
        sa.Column("layout_rotation_deg", sa.Double(), nullable=False, server_default="0"),
        sa.Column("qr_headline", sa.Text(), nullable=False, server_default="Scan to Order"),
        sa.Column("qr_accent_color_hex", sa.Text(), nullable=False, server_default="#0071E3"),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.CheckConstraint("capacity > 0", name="ck_tables_capacity_pos"),
        sa.CheckConstraint(
            "status IN ('free', 'draftCart', 'activeSession', 'billPrinted')",
            name="ck_tables_status",
        ),
        sa.UniqueConstraint("restaurant_id", "code", name="uq_tables_tenant_code"),
    )

    op.create_table(
        "table_sessions",
        sa.Column(
            "session_id",
            postgresql.UUID(as_uuid=True),
            primary_key=True,
            server_default=sa.text("gen_random_uuid()"),
        ),
        sa.Column(
            "restaurant_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("restaurants.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "table_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("tables.id", ondelete="RESTRICT"),
            nullable=False,
        ),
        sa.Column("table_code", sa.Text(), nullable=False),
        sa.Column("status", sa.Text(), nullable=False, server_default="open"),
        sa.Column("guest_count", sa.Integer(), nullable=False, server_default="2"),
        sa.Column("customer_note", sa.Text(), nullable=False, server_default=""),
        sa.Column("table_pin_hmac", sa.Text(), nullable=True),
        sa.Column("table_pin_cipher", sa.Text(), nullable=True),
        sa.Column("last_pin_hmac", sa.Text(), nullable=True),
        sa.Column("pin_version", sa.Integer(), nullable=False, server_default="1"),
        sa.Column("pin_failed_attempts", sa.Integer(), nullable=False, server_default="0"),
        sa.Column(
            "pin_rotated_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.func.now(),
        ),
        sa.Column("token_version", sa.Integer(), nullable=False, server_default="1"),
        sa.Column(
            "kot_ids", postgresql.JSONB(), nullable=False, server_default=sa.text("'[]'::jsonb")
        ),
        sa.Column(
            "opened_by_user_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("users.id"),
            nullable=True,
        ),
        sa.Column("opened_by_name", sa.Text(), nullable=False, server_default=""),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.Column("closed_at", sa.DateTime(timezone=True), nullable=True),
        sa.CheckConstraint(
            "status IN ('open', 'billing', 'closed')", name="ck_table_sessions_status"
        ),
        sa.CheckConstraint("guest_count > 0", name="ck_table_sessions_guest_count"),
    )
    op.create_index(
        "uq_one_open_session_per_table",
        "table_sessions",
        ["restaurant_id", "table_id"],
        unique=True,
        postgresql_where=sa.text("status <> 'closed'"),
    )
    op.create_index(
        "idx_sessions_tenant_open", "table_sessions", ["restaurant_id", "status", "created_at"]
    )

    op.create_table(
        "pending_qr_orders",
        sa.Column(
            "id",
            postgresql.UUID(as_uuid=True),
            primary_key=True,
            server_default=sa.text("gen_random_uuid()"),
        ),
        sa.Column(
            "restaurant_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("restaurants.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("idempotency_key", postgresql.UUID(as_uuid=True), nullable=False),
        sa.Column(
            "session_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("table_sessions.session_id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "table_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("tables.id"),
            nullable=False,
        ),
        sa.Column("table_code", sa.Text(), nullable=False),
        sa.Column("items", postgresql.JSONB(), nullable=False),
        sa.Column("estimated_total", sa.Numeric(12, 2), nullable=False, server_default="0"),
        sa.Column("customer_note", sa.Text(), nullable=False, server_default=""),
        sa.Column("status", sa.Text(), nullable=False, server_default="pending"),
        sa.Column("kot_id", postgresql.UUID(as_uuid=True), nullable=True),
        sa.Column("reviewed_by_user_id", postgresql.UUID(as_uuid=True), nullable=True),
        sa.Column("reviewed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.CheckConstraint(
            "status IN ('pending', 'approved', 'rejected', 'expired')",
            name="ck_pending_qr_orders_status",
        ),
        sa.UniqueConstraint("restaurant_id", "idempotency_key", name="uq_pending_qr_tenant_idem"),
    )

    op.create_table(
        "kots",
        sa.Column(
            "id",
            postgresql.UUID(as_uuid=True),
            primary_key=True,
            server_default=sa.text("gen_random_uuid()"),
        ),
        sa.Column(
            "restaurant_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("restaurants.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("idempotency_key", postgresql.UUID(as_uuid=True), nullable=False),
        sa.Column("kot_number", sa.Text(), nullable=False),
        sa.Column(
            "session_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("table_sessions.session_id"),
            nullable=True,
        ),
        sa.Column(
            "table_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("tables.id"),
            nullable=True,
        ),
        sa.Column("table_code", sa.Text(), nullable=True),
        sa.Column("source", sa.Text(), nullable=False),
        sa.Column("status", sa.Text(), nullable=False),
        sa.Column("items", postgresql.JSONB(), nullable=False),
        sa.Column("notes", sa.Text(), nullable=False, server_default=""),
        sa.Column("created_by_user_id", sa.Text(), nullable=False),
        sa.Column("created_by_name", sa.Text(), nullable=False),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.Column("prepared_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("ready_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("served_at", sa.DateTime(timezone=True), nullable=True),
        sa.CheckConstraint(
            "source IN ('table', 'customerSelfOrder', 'takeawayDirectBill')",
            name="ck_kots_source",
        ),
        sa.CheckConstraint(
            "status IN ('newOrder', 'preparing', 'ready', 'served', 'voided')",
            name="ck_kots_status",
        ),
        sa.UniqueConstraint("restaurant_id", "idempotency_key", name="uq_kots_tenant_idem"),
    )
    op.create_index("idx_kots_tenant_status", "kots", ["restaurant_id", "status", "created_at"])
    op.create_index(
        "idx_kots_session",
        "kots",
        ["restaurant_id", "session_id"],
        postgresql_where=sa.text("session_id IS NOT NULL"),
    )

    op.create_table(
        "bills",
        sa.Column(
            "id",
            postgresql.UUID(as_uuid=True),
            primary_key=True,
            server_default=sa.text("gen_random_uuid()"),
        ),
        sa.Column(
            "restaurant_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("restaurants.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("idempotency_key", postgresql.UUID(as_uuid=True), nullable=False),
        sa.Column("bill_number", sa.Text(), nullable=False),
        sa.Column("origin_mode", sa.Text(), nullable=False, server_default="cloud"),
        sa.Column("order_type", sa.Text(), nullable=False),
        sa.Column(
            "session_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("table_sessions.session_id"),
            nullable=True,
        ),
        sa.Column(
            "table_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("tables.id"),
            nullable=True,
        ),
        sa.Column("table_code", sa.Text(), nullable=True),
        sa.Column("items", postgresql.JSONB(), nullable=False),
        sa.Column("subtotal", sa.Numeric(12, 2), nullable=False),
        sa.Column("gst_enabled", sa.Boolean(), nullable=False, server_default=sa.text("true")),
        sa.Column("cgst_amount", sa.Numeric(12, 2), nullable=False, server_default="0"),
        sa.Column("sgst_amount", sa.Numeric(12, 2), nullable=False, server_default="0"),
        sa.Column("total_tax", sa.Numeric(12, 2), nullable=False, server_default="0"),
        sa.Column(
            "tax_breakdown",
            postgresql.JSONB(),
            nullable=False,
            server_default=sa.text("'{}'::jsonb"),
        ),
        sa.Column("discount_type", sa.Text(), nullable=False, server_default="none"),
        sa.Column("discount_value", sa.Numeric(12, 2), nullable=False, server_default="0"),
        sa.Column("discount_amount", sa.Numeric(12, 2), nullable=False, server_default="0"),
        sa.Column("grand_total", sa.Numeric(12, 2), nullable=False),
        sa.Column("payment_mode", sa.Text(), nullable=False),
        sa.Column(
            "payment_breakdown",
            postgresql.JSONB(),
            nullable=False,
            server_default=sa.text("'{}'::jsonb"),
        ),
        sa.Column("cash_received", sa.Numeric(12, 2), nullable=False, server_default="0"),
        sa.Column("change_due", sa.Numeric(12, 2), nullable=False, server_default="0"),
        sa.Column("created_by_user_id", sa.Text(), nullable=False),
        sa.Column("created_by_name", sa.Text(), nullable=False),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.Column("is_voided", sa.Boolean(), nullable=False, server_default=sa.text("false")),
        sa.Column("void_reason", sa.Text(), nullable=False, server_default=""),
        sa.Column("voided_by_user_id", sa.Text(), nullable=True),
        sa.Column("voided_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("customer_name", sa.Text(), nullable=False, server_default=""),
        sa.Column("customer_phone", sa.Text(), nullable=False, server_default=""),
        sa.Column("notes", sa.Text(), nullable=False, server_default=""),
        sa.CheckConstraint(
            "origin_mode IN ('cloud', 'offline_outbox')", name="ck_bills_origin_mode"
        ),
        sa.CheckConstraint(
            "order_type IN ('table', 'directCounter', 'takeaway')", name="ck_bills_order_type"
        ),
        sa.CheckConstraint("subtotal >= 0", name="ck_bills_subtotal"),
        sa.CheckConstraint(
            "discount_type IN ('none', 'flatInr', 'percent')", name="ck_bills_discount_type"
        ),
        sa.CheckConstraint("grand_total >= 0", name="ck_bills_grand_total"),
        sa.CheckConstraint(
            "payment_mode IN ('cash', 'upi', 'card', 'split')", name="ck_bills_payment_mode"
        ),
        sa.UniqueConstraint("restaurant_id", "idempotency_key", name="uq_bills_tenant_idem"),
        sa.UniqueConstraint("restaurant_id", "bill_number", name="uq_bills_tenant_number"),
    )
    op.create_index(
        "uq_active_session_bill",
        "bills",
        ["restaurant_id", "session_id"],
        unique=True,
        postgresql_where=sa.text("session_id IS NOT NULL AND is_voided = false"),
    )
    op.create_index("idx_bills_tenant_created", "bills", ["restaurant_id", "created_at"])

    op.create_table(
        "expenses",
        sa.Column(
            "id",
            postgresql.UUID(as_uuid=True),
            primary_key=True,
            server_default=sa.text("gen_random_uuid()"),
        ),
        sa.Column(
            "restaurant_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("restaurants.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("idempotency_key", postgresql.UUID(as_uuid=True), nullable=False),
        sa.Column("title", sa.Text(), nullable=False),
        sa.Column("category", sa.Text(), nullable=False),
        sa.Column("amount", sa.Numeric(12, 2), nullable=False),
        sa.Column("payment_mode", sa.Text(), nullable=False, server_default="cash"),
        sa.Column("notes", sa.Text(), nullable=False, server_default=""),
        sa.Column("expense_date", sa.DateTime(timezone=True), nullable=False),
        sa.Column("created_by_user_id", sa.Text(), nullable=False),
        sa.Column("created_by_name", sa.Text(), nullable=False, server_default=""),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.CheckConstraint("amount >= 0", name="ck_expenses_amount"),
        sa.UniqueConstraint("restaurant_id", "idempotency_key", name="uq_expenses_tenant_idem"),
    )
    op.create_index("idx_expenses_tenant_date", "expenses", ["restaurant_id", "expense_date"])

    op.create_table(
        "audit_logs",
        sa.Column(
            "id",
            postgresql.UUID(as_uuid=True),
            primary_key=True,
            server_default=sa.text("gen_random_uuid()"),
        ),
        sa.Column(
            "restaurant_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("restaurants.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("audit_seq", sa.BigInteger(), nullable=False),
        sa.Column(
            "timestamp", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.Column("category", sa.Text(), nullable=False),
        sa.Column("severity", sa.Text(), nullable=False, server_default="info"),
        sa.Column("action", sa.Text(), nullable=False),
        sa.Column("message", sa.Text(), nullable=False),
        sa.Column("user_id", sa.Text(), nullable=False, server_default="system"),
        sa.Column("user_name", sa.Text(), nullable=False, server_default="System"),
        sa.Column("user_role", sa.Text(), nullable=False, server_default="system"),
        sa.Column("device_id", sa.Text(), nullable=False, server_default="cloud"),
        sa.Column(
            "metadata",
            postgresql.JSONB(),
            nullable=False,
            server_default=sa.text("'{}'::jsonb"),
        ),
        sa.Column("prev_hash", sa.Text(), nullable=False),
        sa.Column("entry_hash", sa.Text(), nullable=False),
        sa.UniqueConstraint("restaurant_id", "audit_seq", name="uq_audit_tenant_seq"),
    )
    op.create_index("idx_audit_tenant_ts", "audit_logs", ["restaurant_id", "timestamp"])

    op.create_table(
        "sync_events",
        sa.Column("event_seq", sa.BigInteger(), primary_key=True, autoincrement=True),
        sa.Column(
            "restaurant_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("restaurants.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("event_type", sa.Text(), nullable=False),
        sa.Column("audience", sa.Text(), nullable=False),
        sa.Column("payload", postgresql.JSONB(), nullable=False),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.CheckConstraint(
            "audience IN ('staff', 'kitchen', 'billing', 'all_tenant')",
            name="ck_sync_events_audience",
        ),
    )
    op.create_index("idx_sync_events_tenant_seq", "sync_events", ["restaurant_id", "event_seq"])

    for tbl in (
        "restaurants",
        "restaurant_counters",
        "users",
        "menu_categories",
        "menu_items",
        "tables",
        "kots",
    ):
        op.execute(
            f"""
            CREATE TRIGGER trg_{tbl}_updated_at
                BEFORE UPDATE ON {tbl}
                FOR EACH ROW EXECUTE FUNCTION set_updated_at();
            """
        )

    # Voided bill immutability + hard delete prevention (one statement per op.execute for asyncpg)
    op.execute(
        """
        CREATE OR REPLACE FUNCTION guard_voided_bill_immutability()
        RETURNS TRIGGER AS $$
        BEGIN
            IF OLD.is_voided = TRUE THEN
                RAISE EXCEPTION 'Voided bills are immutable and cannot be modified or un-voided.';
            END IF;
            RETURN NEW;
        END;
        $$ LANGUAGE plpgsql;
        """
    )
    op.execute(
        """
        CREATE TRIGGER trg_guard_voided_bill
            BEFORE UPDATE ON bills
            FOR EACH ROW EXECUTE FUNCTION guard_voided_bill_immutability();
        """
    )
    op.execute(
        """
        CREATE OR REPLACE FUNCTION guard_bill_no_hard_delete()
        RETURNS TRIGGER AS $$
        BEGIN
            IF EXISTS (SELECT 1 FROM restaurants WHERE id = OLD.restaurant_id) THEN
                RAISE EXCEPTION 'Hard DELETE on bills is disabled. Void with reason instead.';
            END IF;
            RETURN OLD;
        END;
        $$ LANGUAGE plpgsql;
        """
    )
    op.execute(
        """
        CREATE TRIGGER trg_guard_bill_delete
            BEFORE DELETE ON bills
            FOR EACH ROW EXECUTE FUNCTION guard_bill_no_hard_delete();
        """
    )

    # Append-only audit log immutability
    op.execute(
        """
        CREATE OR REPLACE FUNCTION guard_audit_log_immutability()
        RETURNS TRIGGER AS $$
        BEGIN
            IF TG_OP = 'UPDATE' THEN
                RAISE EXCEPTION 'Audit logs are append-only and immutable.';
            END IF;
            IF TG_OP = 'DELETE' THEN
                IF EXISTS (SELECT 1 FROM restaurants WHERE id = OLD.restaurant_id) THEN
                    RAISE EXCEPTION 'Hard DELETE on audit_logs is disabled.';
                END IF;
                RETURN OLD;
            END IF;
            RETURN NEW;
        END;
        $$ LANGUAGE plpgsql;
        """
    )
    op.execute(
        """
        CREATE TRIGGER trg_guard_audit_log_update
            BEFORE UPDATE OR DELETE ON audit_logs
            FOR EACH ROW EXECUTE FUNCTION guard_audit_log_immutability();
        """
    )

    # Mandatory FORCE ROW LEVEL SECURITY on all tenant tables
    for tbl in TENANT_TABLES:
        op.execute(f"ALTER TABLE {tbl} ENABLE ROW LEVEL SECURITY;")
        op.execute(f"ALTER TABLE {tbl} FORCE ROW LEVEL SECURITY;")
        op.execute(
            f"""
            CREATE POLICY tenant_iso_{tbl} ON {tbl}
                USING (
                    restaurant_id = NULLIF(current_setting('app.restaurant_id', true), '')::uuid
                )
                WITH CHECK (
                    restaurant_id = NULLIF(current_setting('app.restaurant_id', true), '')::uuid
                );
            """
        )

    # Least-privilege runtime role grants
    op.execute("GRANT USAGE ON SCHEMA public TO plategrid_app;")
    op.execute(
        """
        GRANT SELECT, INSERT, UPDATE, DELETE ON
            restaurants, restaurant_counters, users, paired_devices, refresh_tokens,
            menu_categories, menu_items, tables, table_sessions, pending_qr_orders,
            kots, expenses, sync_events
        TO plategrid_app;
        """
    )
    op.execute("GRANT SELECT, INSERT, UPDATE ON bills TO plategrid_app;")
    op.execute("GRANT SELECT, INSERT ON audit_logs TO plategrid_app;")
    op.execute("GRANT USAGE, SELECT ON SEQUENCE sync_events_event_seq_seq TO plategrid_app;")


def downgrade() -> None:
    for tbl in reversed(TENANT_TABLES):
        op.execute(f"DROP POLICY IF EXISTS tenant_iso_{tbl} ON {tbl};")
        op.execute(f"ALTER TABLE {tbl} NO FORCE ROW LEVEL SECURITY;")
        op.execute(f"ALTER TABLE {tbl} DISABLE ROW LEVEL SECURITY;")

    op.execute("DROP TRIGGER IF EXISTS trg_guard_audit_log_update ON audit_logs;")
    op.execute("DROP FUNCTION IF EXISTS guard_audit_log_immutability();")
    op.execute("DROP TRIGGER IF EXISTS trg_guard_bill_delete ON bills;")
    op.execute("DROP FUNCTION IF EXISTS guard_bill_no_hard_delete();")
    op.execute("DROP TRIGGER IF EXISTS trg_guard_voided_bill ON bills;")
    op.execute("DROP FUNCTION IF EXISTS guard_voided_bill_immutability();")

    for tbl in (
        "kots",
        "tables",
        "menu_items",
        "menu_categories",
        "users",
        "restaurant_counters",
        "restaurants",
    ):
        op.execute(f"DROP TRIGGER IF EXISTS trg_{tbl}_updated_at ON {tbl};")

    op.drop_table("sync_events")
    op.drop_table("audit_logs")
    op.drop_table("expenses")
    op.drop_table("bills")
    op.drop_table("kots")
    op.drop_table("pending_qr_orders")
    op.drop_table("table_sessions")
    op.drop_table("tables")
    op.drop_table("menu_items")
    op.drop_table("menu_categories")
    op.drop_table("refresh_tokens")
    op.drop_table("paired_devices")
    op.drop_table("users")
    op.drop_table("restaurant_counters")
    op.drop_table("restaurants")
    op.execute("DROP FUNCTION IF EXISTS set_updated_at();")
