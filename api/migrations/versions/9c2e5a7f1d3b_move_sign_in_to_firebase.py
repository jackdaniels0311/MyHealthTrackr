"""Move sign-in to Firebase: add firebase_uid and drop stored password hashes.

Existing users keep their data. They are linked to a Firebase account the first
time they sign in with Firebase using the same, verified, email address.

Revision ID: 9c2e5a7f1d3b
Revises: 8b1e4c7d2a9f
Create Date: 2026-12-10
"""

from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "9c2e5a7f1d3b"
down_revision: Union[str, None] = "8b1e4c7d2a9f"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column("User", sa.Column("firebase_uid", sa.String(length=128), nullable=True))
    op.create_index("ix_User_firebase_uid", "User", ["firebase_uid"], unique=True)
    op.drop_column("User", "password_hashed")


def downgrade() -> None:
    # The password hashes can't be restored, so the column comes back empty
    # and nullable. Accounts created through Firebase never had one.
    op.add_column("User", sa.Column("password_hashed", sa.String(length=255), nullable=True))
    op.drop_index("ix_User_firebase_uid", table_name="User")
    op.drop_column("User", "firebase_uid")
