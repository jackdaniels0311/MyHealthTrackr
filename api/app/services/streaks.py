"""Daily logging streak: how many days in a row a user has logged something.

A day counts when the user logged at least one food item or drink against
that diary day, or entered a weigh-in that day. Weigh-ins count by the day
they were added to the app (in the user's own time zone), so readings
imported from a health app only fill the day the app was opened, never the
past days the scale recorded them.

The streak is still alive when today has nothing yet but yesterday does: it
only breaks once a whole day passes with nothing logged.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import date, datetime, timedelta, timezone

from sqlalchemy import select
from sqlalchemy.orm import Session

from ..models import FoodLog, MealItem, MealLog, WaterEntry, WeightEntry

# Offsets real time zones use, from UTC-12 to UTC+14.
MIN_UTC_OFFSET_MINUTES = -12 * 60
MAX_UTC_OFFSET_MINUTES = 14 * 60


@dataclass(frozen=True)
class Streak:
    current_days: int
    longest_days: int
    logged_today: bool
    last_logged_day: date | None


def logged_days(db: Session, *, user_id: int, utc_offset_minutes: int) -> set[date]:
    """Every day the user logged anything, as days in their time zone."""
    food_days = db.execute(
        select(FoodLog.log_day)
        .join(MealLog, MealLog.food_log_id == FoodLog.food_log_id)
        .join(MealItem, MealItem.meal_log_id == MealLog.meal_log_id)
        .where(FoodLog.user_id == user_id)
        .distinct()
    ).scalars()
    water_days = db.execute(
        select(WaterEntry.log_day).where(WaterEntry.user_id == user_id).distinct()
    ).scalars()
    weigh_in_times = db.execute(
        select(WeightEntry.created_at).where(WeightEntry.user_id == user_id)
    ).scalars()

    offset = timedelta(minutes=utc_offset_minutes)
    days = set(food_days) | set(water_days)
    for created_at in weigh_in_times:
        if created_at.tzinfo is None:
            created_at = created_at.replace(tzinfo=timezone.utc)
        days.add((created_at.astimezone(timezone.utc) + offset).date())
    return days


def compute_streak(days: set[date], *, today: date) -> Streak:
    """Current and longest runs of consecutive days in ``days``.

    Days after ``today`` (a diary entry made for tomorrow) are ignored.
    """
    days = {day for day in days if day <= today}
    logged_today = today in days

    current = 0
    cursor = today if logged_today else today - timedelta(days=1)
    while cursor in days:
        current += 1
        cursor -= timedelta(days=1)

    longest = 0
    for day in days:
        if day - timedelta(days=1) in days:
            continue  # not the start of a run
        length = 1
        while day + timedelta(days=length) in days:
            length += 1
        longest = max(longest, length)

    return Streak(
        current_days=current,
        longest_days=longest,
        logged_today=logged_today,
        last_logged_day=max(days) if days else None,
    )


def build_streak(
    db: Session,
    *,
    user_id: int,
    today: date | None = None,
    utc_offset_minutes: int = 0,
) -> Streak:
    if not MIN_UTC_OFFSET_MINUTES <= utc_offset_minutes <= MAX_UTC_OFFSET_MINUTES:
        raise ValueError("utc_offset_minutes must be between -720 and 840.")
    if today is None:
        today = (datetime.now(timezone.utc) + timedelta(minutes=utc_offset_minutes)).date()
    days = logged_days(db, user_id=user_id, utc_offset_minutes=utc_offset_minutes)
    return compute_streak(days, today=today)
