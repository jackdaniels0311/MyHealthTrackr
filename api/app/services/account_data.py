"""Everything the API stores about one user: exporting it and deleting it.

Which tables hold a user's data is worked out from the foreign keys rather
than listed by hand, so a table added later is exported and deleted without
anyone having to remember to add it here. A table belongs to the user when it
has a foreign key to ``User.id``, or to a table that already belongs to them
(for example ``meal_items`` -> ``meal_logs`` -> ``food_logs`` -> ``User``).
"""

from __future__ import annotations

import base64
from dataclasses import dataclass
from datetime import date, datetime, time, timezone
from decimal import Decimal
from typing import Any

from sqlalchemy import Column, Select, Table, delete, select
from sqlalchemy.orm import Session

from ..database.session import Base
from ..models import User

EXPORT_FORMAT = "myhealthtrackr-export"
EXPORT_VERSION = 1


@dataclass(frozen=True)
class _Ownership:
    """How to find a user's rows in ``table``: ``column`` matches either the
    user's id (``parent`` is None) or a key of the user's rows in ``parent``."""

    table: Table
    column: Column
    parent: "_Ownership | None"
    parent_column: Column | None


def _owned_tables() -> list[_Ownership]:
    user_table: Table = User.__table__  # type: ignore[assignment]
    tables = [table for table in Base.metadata.sorted_tables if table is not user_table]

    owned: dict[str, _Ownership] = {}
    for table in tables:
        for fk in table.foreign_keys:
            if fk.column.table is user_table and fk.column.name == "id":
                owned[table.name] = _Ownership(table, fk.parent, None, None)
                break

    # Children of owned tables, then their children, until nothing new turns up.
    changed = True
    while changed:
        changed = False
        for table in tables:
            if table.name in owned:
                continue
            for fk in table.foreign_keys:
                parent = owned.get(fk.column.table.name)
                if parent is not None:
                    owned[table.name] = _Ownership(table, fk.parent, parent, fk.column)
                    changed = True
                    break

    # Keep the metadata's order: parents before children.
    return [owned[table.name] for table in tables if table.name in owned]


def _keys_for(ownership: _Ownership, user_id: int, column: Column) -> Select:
    """A SELECT of ``column`` over the user's rows in ``ownership.table``."""
    statement = select(column)
    return statement.where(_belongs_to(ownership, user_id))


def _belongs_to(ownership: _Ownership, user_id: int):
    if ownership.parent is None:
        return ownership.column == user_id
    assert ownership.parent_column is not None
    return ownership.column.in_(_keys_for(ownership.parent, user_id, ownership.parent_column))


def _json_value(value: Any) -> Any:
    if isinstance(value, datetime):
        if value.tzinfo is None:
            value = value.replace(tzinfo=timezone.utc)
        return value.isoformat()
    if isinstance(value, (date, time)):
        return value.isoformat()
    if isinstance(value, Decimal):
        return float(value)
    if isinstance(value, (bytes, bytearray, memoryview)):
        return base64.b64encode(bytes(value)).decode("ascii")
    return value


def _rows(db: Session, statement: Select) -> list[dict[str, Any]]:
    return [
        {key: _json_value(value) for key, value in row.items()}
        for row in db.execute(statement).mappings()
    ]


def export_user_data(db: Session, user: User) -> dict[str, Any]:
    """A JSON-ready copy of everything stored for ``user``."""
    user_table: Table = User.__table__  # type: ignore[assignment]
    account = _rows(db, select(user_table).where(user_table.c.id == user.id))

    data: dict[str, list[dict[str, Any]]] = {}
    for ownership in _owned_tables():
        table = ownership.table
        order = list(table.primary_key.columns)
        statement = select(table).where(_belongs_to(ownership, user.id)).order_by(*order)
        data[table.name] = _rows(db, statement)

    return {
        "format": EXPORT_FORMAT,
        "version": EXPORT_VERSION,
        "exported_at": datetime.now(timezone.utc).isoformat(),
        "account": account[0] if account else None,
        "data": data,
    }


def delete_user_and_data(db: Session, user: User) -> None:
    """Delete ``user`` and every row that belongs to them, then commit.

    Rows are deleted children first, so this doesn't rely on the database's
    ON DELETE CASCADE rules (SQLite, for one, ignores them unless told not to).
    """
    user_id = user.id
    for ownership in reversed(_owned_tables()):
        db.execute(delete(ownership.table).where(_belongs_to(ownership, user_id)))
    db.expunge(user)
    user_table: Table = User.__table__  # type: ignore[assignment]
    db.execute(delete(user_table).where(user_table.c.id == user_id))
    db.commit()
