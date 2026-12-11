"""Record when the calorie minimum is applied, and the weekly change to expect.

expected_weekly_change_kg stays NULL on existing rows, which makes the API
recalculate them with the current formula the next time they're read.

Revision ID: d1f3a5c7e9b2
Revises: e7b2d4f6a8c1
Create Date: 2026-12-11
"""

from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "d1f3a5c7e9b2"
down_revision: Union[str, None] = "e7b2d4f6a8c1"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column(
        "user_nutrition_targets",
        sa.Column("calorie_floor_kcal", sa.Numeric(10, 2), nullable=True),
    )
    op.add_column(
        "user_nutrition_targets",
        sa.Column("expected_weekly_change_kg", sa.Numeric(4, 2), nullable=True),
    )


def downgrade() -> None:
    op.drop_column("user_nutrition_targets", "expected_weekly_change_kg")
    op.drop_column("user_nutrition_targets", "calorie_floor_kcal")
