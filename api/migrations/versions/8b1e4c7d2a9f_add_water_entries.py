"""add water entries

Water used to be stored as a single merged "Water" meal item per day. Each
drink now gets its own row in water_entries, and the old Water meal logs are
moved across.

Revision ID: 8b1e4c7d2a9f
Revises: 7a9d3e2c1b4f
Create Date: 2026-12-09 22:00:00.000000

"""

from __future__ import annotations

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = "8b1e4c7d2a9f"
down_revision: Union[str, None] = "7a9d3e2c1b4f"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        "water_entries",
        sa.Column("water_entry_id", sa.Integer(), primary_key=True, autoincrement=True),
        sa.Column("user_id", sa.Integer(), nullable=False),
        sa.Column("amount_ml", sa.Integer(), nullable=False),
        sa.Column("log_day", sa.Date(), nullable=False),
        sa.Column(
            "logged_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.func.now(),
        ),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.func.now(),
        ),
        sa.ForeignKeyConstraint(["user_id"], ["User.id"], ondelete="CASCADE"),
        sa.CheckConstraint("amount_ml > 0", name="ck_water_entries_amount_positive"),
    )
    op.create_index("ix_water_entries_user_id", "water_entries", ["user_id"], unique=False)
    op.create_index("ix_water_entries_log_day", "water_entries", ["log_day"], unique=False)

    # Move the old merged Water meal items across, one entry per item.
    op.execute(
        """
        INSERT INTO water_entries (user_id, amount_ml, log_day, logged_at, created_at)
        SELECT
            fl.user_id,
            ROUND(mi.serving_size * COALESCE(mi.quantity, 1))::integer,
            fl.log_day,
            COALESCE(mi.meal_logged_at, ml.meal_logged_at, fl.log_date),
            NOW()
        FROM meal_items mi
        JOIN meal_logs ml ON ml.meal_log_id = mi.meal_log_id
        JOIN food_logs fl ON fl.food_log_id = ml.food_log_id
        WHERE LOWER(TRIM(ml.meal_type)) = 'water'
          AND mi.serving_size IS NOT NULL
          AND ROUND(mi.serving_size * COALESCE(mi.quantity, 1)) > 0
        """
    )
    op.execute(
        """
        DELETE FROM meal_items
        WHERE meal_log_id IN (
            SELECT meal_log_id FROM meal_logs WHERE LOWER(TRIM(meal_type)) = 'water'
        )
        """
    )
    op.execute("DELETE FROM meal_logs WHERE LOWER(TRIM(meal_type)) = 'water'")


def downgrade() -> None:
    # Put each day's water back as one merged Water meal item.
    op.execute(
        """
        INSERT INTO food_logs (user_id, log_date, log_day)
        SELECT DISTINCT we.user_id, we.log_day + TIME '12:00', we.log_day
        FROM water_entries we
        WHERE NOT EXISTS (
            SELECT 1 FROM food_logs fl
            WHERE fl.user_id = we.user_id AND fl.log_day = we.log_day
        )
        """
    )
    op.execute(
        """
        INSERT INTO meal_logs (food_log_id, meal_type, meal_logged_at)
        SELECT fl.food_log_id, 'Water', MIN(we.logged_at)
        FROM water_entries we
        JOIN food_logs fl ON fl.user_id = we.user_id AND fl.log_day = we.log_day
        GROUP BY fl.food_log_id
        """
    )
    op.execute(
        """
        INSERT INTO meal_items (
            meal_log_id, meal_name, serving_size, quantity,
            calories, protein, carbs, fat, fibre, sugar, meal_logged_at
        )
        SELECT ml.meal_log_id, 'Water', SUM(we.amount_ml), 1, 0, 0, 0, 0, 0, 0, MIN(we.logged_at)
        FROM water_entries we
        JOIN food_logs fl ON fl.user_id = we.user_id AND fl.log_day = we.log_day
        JOIN meal_logs ml ON ml.food_log_id = fl.food_log_id AND ml.meal_type = 'Water'
        GROUP BY ml.meal_log_id
        """
    )
    op.drop_index("ix_water_entries_log_day", table_name="water_entries")
    op.drop_index("ix_water_entries_user_id", table_name="water_entries")
    op.drop_table("water_entries")
