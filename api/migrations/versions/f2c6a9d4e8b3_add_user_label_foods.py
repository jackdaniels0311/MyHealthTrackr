"""Add user_label_foods, for foods users add from a nutrition label.

Revision ID: f2c6a9d4e8b3
Revises: c3e5a7b9d1f2
Create Date: 2026-12-21
"""

from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "f2c6a9d4e8b3"
down_revision: Union[str, None] = "c3e5a7b9d1f2"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        "user_label_foods",
        sa.Column("user_label_food_id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column(
            "user_id",
            sa.Integer(),
            sa.ForeignKey("User.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("barcode", sa.String(length=32), nullable=False),
        sa.Column("name", sa.String(length=255), nullable=False),
        sa.Column("brand", sa.String(length=255), nullable=True),
        sa.Column("unit", sa.String(length=8), nullable=False),
        sa.Column("serving_size", sa.Numeric(8, 2), nullable=True),
        sa.Column("calories_per_100g", sa.Numeric(6, 2), nullable=False),
        sa.Column("protein_per_100g", sa.Numeric(6, 2), nullable=True),
        sa.Column("carbs_per_100g", sa.Numeric(6, 2), nullable=True),
        sa.Column("fat_per_100g", sa.Numeric(6, 2), nullable=True),
        sa.Column("fibre_per_100g", sa.Numeric(6, 2), nullable=True),
        sa.Column("sugar_per_100g", sa.Numeric(6, 2), nullable=True),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False
        ),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False
        ),
        sa.UniqueConstraint("user_id", "barcode", name="uq_user_label_foods_user_id_barcode"),
    )
    op.create_index("ix_user_label_foods_user_id", "user_label_foods", ["user_id"])


def downgrade() -> None:
    op.drop_index("ix_user_label_foods_user_id", table_name="user_label_foods")
    op.drop_table("user_label_foods")
