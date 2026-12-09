from __future__ import annotations

from datetime import date, datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, Query, Response, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from ..core.api_docs import AUTHENTICATED_RESPONSES
from ..core.auth import get_current_user
from ..database.session import get_db
from ..dependencies import enforce_user_scope, require_water_entry
from ..models import User, UserNutritionTarget, WaterEntry
from ..schemas import (
    WaterDaySummary,
    WaterEntryCreate,
    WaterEntryOut,
    WaterEntryUpdate,
)

router = APIRouter(tags=["Water Entries"], responses=AUTHENTICATED_RESPONSES)


@router.get("/users/{user_id}/water-entries", response_model=list[WaterEntryOut])
def list_water_entries(
    user_id: int,
    log_day: date | None = Query(default=None, description="Only entries for this day."),
    start_day: date | None = Query(default=None, description="First day of a range."),
    end_day: date | None = Query(default=None, description="Last day of a range."),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    enforce_user_scope(user_id, current_user)
    if log_day is not None and (start_day is not None or end_day is not None):
        raise HTTPException(
            status_code=400,
            detail="Use either log_day or start_day/end_day, not both",
        )
    if start_day is not None and end_day is not None and start_day > end_day:
        raise HTTPException(status_code=400, detail="start_day must not be after end_day")

    statement = select(WaterEntry).where(WaterEntry.user_id == user_id)
    if log_day is not None:
        statement = statement.where(WaterEntry.log_day == log_day)
    if start_day is not None:
        statement = statement.where(WaterEntry.log_day >= start_day)
    if end_day is not None:
        statement = statement.where(WaterEntry.log_day <= end_day)
    return _ordered(db, statement)


@router.get("/users/{user_id}/water-summary", response_model=WaterDaySummary)
def get_water_summary(
    user_id: int,
    log_day: date = Query(description="The diary day to summarise."),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """A day's water entries, total, and progress against the hydration target."""
    enforce_user_scope(user_id, current_user)
    entries = _ordered(
        db,
        select(WaterEntry).where(
            WaterEntry.user_id == user_id,
            WaterEntry.log_day == log_day,
        ),
    )
    total_ml = sum(entry.amount_ml for entry in entries)

    target = db.execute(
        select(UserNutritionTarget.recommended_water_ml).where(
            UserNutritionTarget.user_id == user_id
        )
    ).scalar_one_or_none()
    target_ml = round(float(target)) if target is not None and float(target) > 0 else None

    return WaterDaySummary(
        log_day=log_day,
        total_ml=total_ml,
        target_ml=target_ml,
        remaining_ml=max(target_ml - total_ml, 0) if target_ml is not None else None,
        entries=entries,
    )


@router.post(
    "/users/{user_id}/water-entries",
    response_model=WaterEntryOut,
    status_code=status.HTTP_201_CREATED,
)
def create_water_entry(
    user_id: int,
    payload: WaterEntryCreate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    enforce_user_scope(user_id, current_user)
    water_entry = WaterEntry(
        user_id=user_id,
        amount_ml=payload.amount_ml,
        log_day=payload.log_day,
        logged_at=payload.logged_at or datetime.now(timezone.utc),
    )
    db.add(water_entry)
    db.commit()
    db.refresh(water_entry)
    return water_entry


@router.put(
    "/users/{user_id}/water-entries/{water_entry_id}",
    response_model=WaterEntryOut,
)
def update_water_entry(
    user_id: int,
    water_entry_id: int,
    payload: WaterEntryUpdate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    enforce_user_scope(user_id, current_user)
    water_entry = require_water_entry(db, user_id, water_entry_id)
    for field_name, value in payload.model_dump(exclude_unset=True).items():
        if value is None:
            raise HTTPException(status_code=422, detail=f"{field_name} cannot be null")
        setattr(water_entry, field_name, value)
    db.commit()
    db.refresh(water_entry)
    return water_entry


@router.delete(
    "/users/{user_id}/water-entries/{water_entry_id}",
    status_code=status.HTTP_204_NO_CONTENT,
)
def delete_water_entry(
    user_id: int,
    water_entry_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    enforce_user_scope(user_id, current_user)
    water_entry = require_water_entry(db, user_id, water_entry_id)
    db.delete(water_entry)
    db.commit()
    return Response(status_code=status.HTTP_204_NO_CONTENT)


def _ordered(db: Session, statement) -> list[WaterEntry]:
    statement = statement.order_by(
        WaterEntry.log_day.asc(),
        WaterEntry.logged_at.asc(),
        WaterEntry.water_entry_id.asc(),
    )
    return list(db.execute(statement).scalars().all())
