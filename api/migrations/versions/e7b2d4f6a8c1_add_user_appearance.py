"""Add user_appearance, so the theme mode and accent follow the account.

Revision ID: e7b2d4f6a8c1
Revises: d2a4c6e8f0b1
Create Date: 2026-12-11
"""

from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "e7b2d4f6a8c1"
down_revision: Union[str, None] = "d2a4c6e8f0b1"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        "user_appearance",
        sa.Column(
            "user_id",
            sa.Integer(),
            sa.ForeignKey("User.id", ondelete="CASCADE"),
            primary_key=True,
        ),
        sa.Column("theme_mode", sa.String(length=16), nullable=False),
        sa.Column("accent", sa.String(length=32), nullable=False),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            server_default=sa.func.now(),
            nullable=False,
        ),
    )


def downgrade() -> None:
    op.drop_table("user_appearance")
