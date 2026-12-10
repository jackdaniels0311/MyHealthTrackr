"""Add user_avatars for profile pictures (a preset icon or an uploaded photo).

Revision ID: a7c3e9f1b5d2
Revises: 9c2e5a7f1d3b
Create Date: 2026-12-10
"""

from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "a7c3e9f1b5d2"
down_revision: Union[str, None] = "9c2e5a7f1d3b"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        "user_avatars",
        sa.Column(
            "user_id",
            sa.Integer(),
            sa.ForeignKey("User.id", ondelete="CASCADE"),
            primary_key=True,
        ),
        sa.Column("preset", sa.String(length=32), nullable=True),
        sa.Column("image", sa.LargeBinary(), nullable=True),
        sa.Column("image_content_type", sa.String(length=32), nullable=True),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            server_default=sa.func.now(),
            nullable=False,
        ),
    )


def downgrade() -> None:
    op.drop_table("user_avatars")
