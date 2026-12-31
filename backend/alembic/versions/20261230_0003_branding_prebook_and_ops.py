"""Persist restaurant branding, table pre-booking fields, and operational updates.

Revision ID: 20261230_0003
Revises: 20261229_0002
Create Date: 2026-12-30 19:15:00
"""
from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "20261230_0003"
down_revision: str | Sequence[str] | None = "20261229_0002"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column(
        "restaurants",
        sa.Column("tagline", sa.Text(), nullable=False, server_default=""),
    )
    op.add_column(
        "restaurants",
        sa.Column("owner_name", sa.Text(), nullable=False, server_default=""),
    )
    op.add_column(
        "restaurants",
        sa.Column("email", sa.Text(), nullable=False, server_default=""),
    )
    op.add_column(
        "restaurants",
        sa.Column("website", sa.Text(), nullable=False, server_default=""),
    )
    op.add_column(
        "restaurants",
        sa.Column("logo_base64", sa.Text(), nullable=True),
    )
    op.create_check_constraint(
        "ck_restaurants_logo_base64_len",
        "restaurants",
        "logo_base64 IS NULL OR length(logo_base64) <= 450000",
    )

    op.drop_constraint("ck_tables_status", "tables", type_="check")
    op.create_check_constraint(
        "ck_tables_status",
        "tables",
        "status IN ('free', 'preBooked', 'draftCart', 'activeSession', 'billPrinted')",
    )
    op.add_column(
        "tables",
        sa.Column("pre_booked_guest_name", sa.Text(), nullable=False, server_default=""),
    )
    op.add_column(
        "tables",
        sa.Column("pre_booked_time", sa.Text(), nullable=False, server_default=""),
    )
    op.add_column(
        "tables",
        sa.Column("pre_booked_note", sa.Text(), nullable=False, server_default=""),
    )
    op.add_column(
        "tables",
        sa.Column("pre_booked_by", sa.Text(), nullable=False, server_default=""),
    )
    op.add_column(
        "tables",
        sa.Column("pre_booked_at", sa.DateTime(timezone=True), nullable=True),
    )


def downgrade() -> None:
    op.drop_column("tables", "pre_booked_at")
    op.drop_column("tables", "pre_booked_by")
    op.drop_column("tables", "pre_booked_note")
    op.drop_column("tables", "pre_booked_time")
    op.drop_column("tables", "pre_booked_guest_name")
    op.execute("UPDATE tables SET status = 'free' WHERE status = 'preBooked';")
    op.drop_constraint("ck_tables_status", "tables", type_="check")
    op.create_check_constraint(
        "ck_tables_status",
        "tables",
        "status IN ('free', 'draftCart', 'activeSession', 'billPrinted')",
    )

    op.drop_constraint("ck_restaurants_logo_base64_len", "restaurants", type_="check")
    op.drop_column("restaurants", "logo_base64")
    op.drop_column("restaurants", "website")
    op.drop_column("restaurants", "email")
    op.drop_column("restaurants", "owner_name")
    op.drop_column("restaurants", "tagline")
