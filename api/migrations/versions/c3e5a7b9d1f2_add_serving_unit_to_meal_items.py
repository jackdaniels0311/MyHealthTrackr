"""Add serving_unit to meal_items and user_food_items, so drinks keep ml.

Revision ID: c3e5a7b9d1f2
Revises: d1f3a5c7e9b2
Create Date: 2026-12-13
"""

from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "c3e5a7b9d1f2"
down_revision: Union[str, None] = "d1f3a5c7e9b2"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column(
        "meal_items",
        sa.Column("serving_unit", sa.String(length=8), nullable=True),
    )
    op.add_column(
        "user_food_items",
        sa.Column("serving_unit", sa.String(length=8), nullable=True),
    )


def downgrade() -> None:
    op.drop_column("user_food_items", "serving_unit")
    op.drop_column("meal_items", "serving_unit")
