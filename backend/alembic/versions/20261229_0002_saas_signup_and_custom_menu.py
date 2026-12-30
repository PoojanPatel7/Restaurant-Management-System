"""SaaS self-serve registration, direct owner login, custom Cloudflare menu URLs,
and tenant subscription tracking.

Revision ID: 20261229_0002
Revises: 20261225_0001
Create Date: 2026-12-29 17:30:00
"""
from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

from alembic import op

revision: str = "20261229_0002"
down_revision: str | Sequence[str] | None = "20261225_0001"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column("restaurants", sa.Column("owner_email", sa.Text(), nullable=True))
    op.add_column(
        "restaurants",
        sa.Column("owner_phone", sa.Text(), nullable=False, server_default=""),
    )
    op.add_column(
        "restaurants",
        sa.Column("city", sa.Text(), nullable=False, server_default="Ahmedabad"),
    )
    op.add_column(
        "restaurants",
        sa.Column("state_code", sa.CHAR(2), nullable=False, server_default="24"),
    )
    op.add_column("restaurants", sa.Column("custom_menu_url", sa.Text(), nullable=True))
    op.add_column(
        "restaurants",
        sa.Column(
            "menu_url_mode",
            sa.Text(),
            nullable=False,
            server_default="platform_default",
        ),
    )
    op.add_column(
        "restaurants",
        sa.Column(
            "allowed_menu_origins",
            postgresql.ARRAY(sa.Text()),
            nullable=False,
            server_default=sa.text("'{}'::text[]"),
        ),
    )
    op.add_column(
        "restaurants",
        sa.Column(
            "onboarding_step",
            sa.Text(),
            nullable=False,
            server_default="registered",
        ),
    )
    op.add_column(
        "restaurants",
        sa.Column("plan_tier", sa.Text(), nullable=False, server_default="trial"),
    )
    op.add_column(
        "restaurants",
        sa.Column("grace_until", sa.DateTime(timezone=True), nullable=True),
    )

    op.create_check_constraint(
        "ck_restaurants_menu_url_mode",
        "restaurants",
        "menu_url_mode IN ('platform_default', 'custom_cloudflare')",
    )
    op.create_check_constraint(
        "ck_restaurants_onboarding_step",
        "restaurants",
        "onboarding_step IN ('registered', 'device_paired', 'menu_linked', 'live')",
    )
    op.create_check_constraint(
        "ck_restaurants_plan_tier",
        "restaurants",
        "plan_tier IN ('trial', 'starter', 'pro', 'enterprise')",
    )
    op.execute(
        """
        CREATE UNIQUE INDEX uq_restaurants_owner_email_lower
            ON restaurants (lower(owner_email))
            WHERE owner_email IS NOT NULL;
        """
    )

    op.add_column("users", sa.Column("email", sa.Text(), nullable=True))
    op.add_column(
        "users",
        sa.Column("is_owner", sa.Boolean(), nullable=False, server_default=sa.text("false")),
    )
    op.execute(
        """
        CREATE UNIQUE INDEX uq_users_owner_email_lower
            ON users (lower(email))
            WHERE email IS NOT NULL AND is_owner = TRUE;
        """
    )

    op.create_table(
        "signup_verifications",
        sa.Column(
            "id",
            postgresql.UUID(as_uuid=True),
            primary_key=True,
            server_default=sa.text("gen_random_uuid()"),
        ),
        sa.Column("email", sa.Text(), nullable=False),
        sa.Column("phone", sa.Text(), nullable=False, server_default=""),
        sa.Column("otp_hash", sa.Text(), nullable=False),
        sa.Column("purpose", sa.Text(), nullable=False, server_default="register"),
        sa.Column("attempts", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("ip_address", sa.Text(), nullable=False, server_default=""),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("verified_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.func.now(),
        ),
        sa.CheckConstraint(
            "purpose IN ('register', 'reset_password')",
            name="ck_signup_verifications_purpose",
        ),
        sa.CheckConstraint(
            "attempts >= 0",
            name="ck_signup_verifications_attempts",
        ),
    )
    op.execute(
        """
        CREATE INDEX idx_signup_verifications_email_created
            ON signup_verifications (lower(email), created_at);
        """
    )

    op.create_table(
        "tenant_subscriptions",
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
        sa.Column("plan_code", sa.Text(), nullable=False),
        sa.Column("status", sa.Text(), nullable=False, server_default="active"),
        sa.Column("payment_provider", sa.Text(), nullable=False, server_default="trial"),
        sa.Column("provider_ref", sa.Text(), nullable=False, server_default=""),
        sa.Column(
            "amount_inr",
            sa.Numeric(12, 2),
            nullable=False,
            server_default=sa.text("0.00"),
        ),
        sa.Column(
            "starts_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.func.now(),
        ),
        sa.Column("ends_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("notes", sa.Text(), nullable=False, server_default=""),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.func.now(),
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.func.now(),
        ),
        sa.CheckConstraint(
            "status IN ('active', 'past_due', 'cancelled', 'expired')",
            name="ck_tenant_subscriptions_status",
        ),
        sa.CheckConstraint(
            "amount_inr >= 0",
            name="ck_tenant_subscriptions_amount_non_neg",
        ),
    )
    op.create_index(
        "idx_tenant_subscriptions_tenant_created",
        "tenant_subscriptions",
        ["restaurant_id", "created_at"],
    )
    op.execute(
        """
        CREATE TRIGGER trg_tenant_subscriptions_updated_at
            BEFORE UPDATE ON tenant_subscriptions
            FOR EACH ROW EXECUTE FUNCTION set_updated_at();
        """
    )

    op.execute("ALTER TABLE tenant_subscriptions ENABLE ROW LEVEL SECURITY;")
    op.execute("ALTER TABLE tenant_subscriptions FORCE ROW LEVEL SECURITY;")
    op.execute(
        """
        CREATE POLICY tenant_iso_tenant_subscriptions ON tenant_subscriptions
            USING (
                restaurant_id = NULLIF(current_setting('app.restaurant_id', true), '')::uuid
            )
            WITH CHECK (
                restaurant_id = NULLIF(current_setting('app.restaurant_id', true), '')::uuid
            );
        """
    )

    op.execute(
        """
        GRANT SELECT, INSERT, UPDATE, DELETE ON
            signup_verifications, tenant_subscriptions
        TO plategrid_app;
        """
    )


def downgrade() -> None:
    op.execute(
        "DROP POLICY IF EXISTS tenant_iso_tenant_subscriptions ON tenant_subscriptions;"
    )
    op.execute("ALTER TABLE tenant_subscriptions NO FORCE ROW LEVEL SECURITY;")
    op.execute("ALTER TABLE tenant_subscriptions DISABLE ROW LEVEL SECURITY;")
    op.execute(
        "DROP TRIGGER IF EXISTS trg_tenant_subscriptions_updated_at ON tenant_subscriptions;"
    )
    op.drop_index(
        "idx_tenant_subscriptions_tenant_created", table_name="tenant_subscriptions"
    )
    op.drop_table("tenant_subscriptions")

    op.execute("DROP INDEX IF EXISTS idx_signup_verifications_email_created;")
    op.drop_table("signup_verifications")

    op.execute("DROP INDEX IF EXISTS uq_users_owner_email_lower;")
    op.drop_column("users", "is_owner")
    op.drop_column("users", "email")

    op.execute("DROP INDEX IF EXISTS uq_restaurants_owner_email_lower;")
    op.drop_constraint("ck_restaurants_plan_tier", "restaurants", type_="check")
    op.drop_constraint("ck_restaurants_onboarding_step", "restaurants", type_="check")
    op.drop_constraint("ck_restaurants_menu_url_mode", "restaurants", type_="check")
    op.drop_column("restaurants", "grace_until")
    op.drop_column("restaurants", "plan_tier")
    op.drop_column("restaurants", "onboarding_step")
    op.drop_column("restaurants", "allowed_menu_origins")
    op.drop_column("restaurants", "menu_url_mode")
    op.drop_column("restaurants", "custom_menu_url")
    op.drop_column("restaurants", "state_code")
    op.drop_column("restaurants", "city")
    op.drop_column("restaurants", "owner_phone")
    op.drop_column("restaurants", "owner_email")
