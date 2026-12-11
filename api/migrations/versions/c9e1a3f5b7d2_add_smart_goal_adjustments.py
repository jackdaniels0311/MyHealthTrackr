"""Add smart goals: weekly calorie target adjustments from the weight trend.

Revision ID: c9e1a3f5b7d2
Revises: b8d4f2a6c1e3
Create Date: 2026-12-11
"""

from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "c9e1a3f5b7d2"
down_revision: Union[str, None] = "b8d4f2a6c1e3"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column(
        "health_profiles",
        sa.Column(
            "adaptive_goals_enabled",
            sa.Boolean(),
            nullable=False,
            server_default=sa.true(),
        ),
    )
    op.add_column(
        "health_profiles",
        sa.Column("adaptive_goals_checked_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.add_column(
        "user_nutrition_targets",
        sa.Column(
            "tdee_correction_kcal",
            sa.Numeric(10, 2),
            nullable=False,
            server_default="0",
        ),
    )
    op.create_table(
        "goal_adjustments",
        sa.Column("goal_adjustment_id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column(
            "user_id",
            sa.Integer(),
            sa.ForeignKey("User.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("window_start", sa.Date(), nullable=False),
        sa.Column("window_end", sa.Date(), nullable=False),
        sa.Column("logged_days", sa.Integer(), nullable=False),
        sa.Column("weigh_in_days", sa.Integer(), nullable=False),
        sa.Column("average_intake_kcal", sa.Numeric(10, 2), nullable=False),
        sa.Column("weekly_weight_change_kg", sa.Numeric(6, 3), nullable=False),
        sa.Column("planned_weekly_change_kg", sa.Numeric(4, 2), nullable=False),
        sa.Column("measured_tdee_kcal", sa.Numeric(10, 2), nullable=False),
        sa.Column("formula_tdee_kcal", sa.Numeric(10, 2), nullable=False),
        sa.Column("previous_correction_kcal", sa.Numeric(10, 2), nullable=False),
        sa.Column("correction_kcal", sa.Numeric(10, 2), nullable=False),
        sa.Column("previous_calories_kcal", sa.Numeric(10, 2), nullable=False),
        sa.Column("new_calories_kcal", sa.Numeric(10, 2), nullable=False),
        sa.Column("outcome", sa.String(20), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.func.now(),
            nullable=False,
        ),
    )
    op.create_index("ix_goal_adjustments_user_id", "goal_adjustments", ["user_id"])
    op.create_index("ix_goal_adjustments_created_at", "goal_adjustments", ["created_at"])


def downgrade() -> None:
    op.drop_index("ix_goal_adjustments_created_at", table_name="goal_adjustments")
    op.drop_index("ix_goal_adjustments_user_id", table_name="goal_adjustments")
    op.drop_table("goal_adjustments")
    op.drop_column("user_nutrition_targets", "tdee_correction_kcal")
    op.drop_column("health_profiles", "adaptive_goals_checked_at")
    op.drop_column("health_profiles", "adaptive_goals_enabled")
