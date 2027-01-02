"""Add tenant-isolated stock_items and stock_movements tables.

Revision ID: 20270102_0004
Revises: 20261230_0003
Create Date: 2027-01-02 16:30:00
"""
from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

from alembic import op

revision: str = "20270102_0004"
down_revision: str | Sequence[str] | None = "20261230_0003"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

STOCK_TABLES = ("stock_items", "stock_movements")


def upgrade() -> None:
    op.create_table(
        "stock_items",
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
        sa.Column("sku", sa.Text(), nullable=False, server_default=""),
        sa.Column("category", sa.Text(), nullable=False, server_default="General"),
        sa.Column("unit", sa.Text(), nullable=False, server_default="kg"),
        sa.Column("current_qty", sa.Numeric(12, 3), nullable=False, server_default="0"),
        sa.Column("min_threshold", sa.Numeric(12, 3), nullable=False, server_default="5"),
        sa.Column("par_level", sa.Numeric(12, 3), nullable=False, server_default="20"),
        sa.Column("unit_cost", sa.Numeric(12, 2), nullable=False, server_default="0"),
        sa.Column("supplier_name", sa.Text(), nullable=False, server_default=""),
        sa.Column("supplier_phone", sa.Text(), nullable=False, server_default=""),
        sa.Column("storage_location", sa.Text(), nullable=False, server_default="Dry Store Rack"),
        sa.Column(
            "linked_menu_item_ids",
            postgresql.JSONB(),
            nullable=False,
            server_default=sa.text("'[]'::jsonb"),
        ),
        sa.Column("notes", sa.Text(), nullable=False, server_default=""),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default=sa.text("true")),
        sa.Column("last_restocked_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.CheckConstraint("current_qty >= 0", name="ck_stock_items_qty_non_neg"),
        sa.CheckConstraint("min_threshold >= 0", name="ck_stock_items_min_non_neg"),
        sa.CheckConstraint("par_level >= 0", name="ck_stock_items_par_non_neg"),
        sa.CheckConstraint("unit_cost >= 0", name="ck_stock_items_cost_non_neg"),
    )
    op.create_index("idx_stock_items_tenant_cat", "stock_items", ["restaurant_id", "category", "name"])

    op.create_table(
        "stock_movements",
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
            "stock_item_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("stock_items.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("stock_item_name", sa.Text(), nullable=False),
        sa.Column("unit", sa.Text(), nullable=False, server_default="kg"),
        sa.Column("movement_type", sa.Text(), nullable=False),
        sa.Column("quantity_delta", sa.Numeric(12, 3), nullable=False),
        sa.Column("quantity_before", sa.Numeric(12, 3), nullable=False),
        sa.Column("quantity_after", sa.Numeric(12, 3), nullable=False),
        sa.Column("unit_cost", sa.Numeric(12, 2), nullable=False, server_default="0"),
        sa.Column("total_cost", sa.Numeric(12, 2), nullable=False, server_default="0"),
        sa.Column("reason", sa.Text(), nullable=False, server_default=""),
        sa.Column("reference_note", sa.Text(), nullable=False, server_default=""),
        sa.Column("supplier_name", sa.Text(), nullable=False, server_default=""),
        sa.Column("performed_by_user_id", sa.Text(), nullable=False, server_default="system"),
        sa.Column("performed_by_name", sa.Text(), nullable=False, server_default="System"),
        sa.Column("idempotency_key", postgresql.UUID(as_uuid=True), nullable=True),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
        ),
        sa.CheckConstraint("quantity_after >= 0", name="ck_stock_movements_after_non_neg"),
    )
    op.create_index(
        "idx_stock_movements_tenant_created",
        "stock_movements",
        ["restaurant_id", "created_at"],
    )
    op.create_index(
        "idx_stock_movements_item",
        "stock_movements",
        ["restaurant_id", "stock_item_id", "created_at"],
    )

    op.execute(
        """
        CREATE TRIGGER trg_stock_items_updated_at
            BEFORE UPDATE ON stock_items
            FOR EACH ROW EXECUTE FUNCTION set_updated_at();
        """
    )

    for tbl in STOCK_TABLES:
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

    op.execute(
        "GRANT SELECT, INSERT, UPDATE, DELETE ON stock_items, stock_movements TO plategrid_app;"
    )


def downgrade() -> None:
    for tbl in reversed(STOCK_TABLES):
        op.execute(f"DROP POLICY IF EXISTS tenant_iso_{tbl} ON {tbl};")
        op.execute(f"ALTER TABLE {tbl} NO FORCE ROW LEVEL SECURITY;")
        op.execute(f"ALTER TABLE {tbl} DISABLE ROW LEVEL SECURITY;")
    op.execute("DROP TRIGGER IF EXISTS trg_stock_items_updated_at ON stock_items;")
    op.drop_table("stock_movements")
    op.drop_table("stock_items")
