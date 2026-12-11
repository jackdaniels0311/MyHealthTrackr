"""Achievements: badges for logging streaks, logging habits, daily targets
and weight goals.

Badges are worked out from what the user has logged, then stored the first
time they are earned, so a badge is never taken away when a target or a
weight goal changes later. The day a badge is earned is the day the user
first met it, so badges for past history carry their real dates.

Daily targets use the same rules as Trends: calories count within 10% either
side of the target, and only once the day is over (a day can still go over);
protein and water count once the target is reached, today included.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import date, datetime, timedelta, timezone
from typing import Callable

from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from ..models import UserAchievement, UserGoal, WeightEntry
from ..schemas import AchievementOut, AchievementsOut
from .streaks import MAX_UTC_OFFSET_MINUTES, MIN_UTC_OFFSET_MINUTES, logged_days
from .trends import CALORIE_TOLERANCE, _at_least, _food_totals, _targets, _water_totals, _within

EARLIEST_DAY = date(2000, 1, 1)
# How many badges the profile shows.
MAX_FEATURED = 3


@dataclass(frozen=True)
class Progress:
    value: float
    # The day the badge was first met, or None while it hasn't been.
    met_on: date | None
    available: bool = True


@dataclass
class History:
    """Everything the badges are worked out from."""

    today: date
    logged_days: list[date]
    calorie_days: list[date]
    protein_days: list[date]
    water_days: list[date]
    weigh_in_days: list[date]
    # (day, percent of the way from the starting weight to the goal weight),
    # oldest first, or None without a weight goal to work towards.
    weight_progress: list[tuple[date, float]] | None


@dataclass(frozen=True)
class Achievement:
    key: str
    category: str
    title: str
    description: str
    target: float
    unit: str
    measure: Callable[[History, float], Progress]


def _nth_day(days: list[date], target: float) -> Progress:
    """Counts days; met on the day the count reached ``target``."""
    n = int(target)
    return Progress(value=len(days), met_on=days[n - 1] if len(days) >= n else None)


def _days(attribute: str) -> Callable[[History, float], Progress]:
    return lambda history, target: _nth_day(getattr(history, attribute), target)


def _run(history: History, target: float) -> Progress:
    """The longest run of days in a row; met on the day a run first reached
    ``target``."""
    n = int(target)
    longest = 0
    length = 0
    previous: date | None = None
    met_on: date | None = None
    for day in history.logged_days:
        length = length + 1 if previous is not None and day - previous == timedelta(days=1) else 1
        previous = day
        longest = max(longest, length)
        if met_on is None and length >= n:
            met_on = day
    return Progress(value=longest, met_on=met_on)


def _weight(history: History, target: float) -> Progress:
    if history.weight_progress is None:
        return Progress(value=0, met_on=None, available=False)
    met_on = next((day for day, percent in history.weight_progress if percent >= target), None)
    latest = history.weight_progress[-1][1] if history.weight_progress else 0.0
    return Progress(value=max(latest, 0.0), met_on=met_on)


ACHIEVEMENTS: tuple[Achievement, ...] = (
    # Streaks
    Achievement("streak_3", "streaks", "Warming up", "Log something 3 days in a row.", 3, "days", _run),
    Achievement("streak_7", "streaks", "On a roll", "Log something 7 days in a row.", 7, "days", _run),
    Achievement("streak_14", "streaks", "Two weeks strong", "Log something 14 days in a row.", 14, "days", _run),
    Achievement("streak_30", "streaks", "Habit formed", "Log something 30 days in a row.", 30, "days", _run),
    Achievement("streak_100", "streaks", "Unstoppable", "Log something 100 days in a row.", 100, "days", _run),
    Achievement("streak_365", "streaks", "Year-rounder", "Log something every day for a year.", 365, "days", _run),
    # Logging
    Achievement("first_log", "logging", "First step", "Log your first meal, drink or weigh-in.", 1, "days", _days("logged_days")),
    Achievement("days_logged_30", "logging", "Regular", "Log on 30 different days.", 30, "days", _days("logged_days")),
    Achievement("days_logged_100", "logging", "Dedicated", "Log on 100 different days.", 100, "days", _days("logged_days")),
    # Daily targets
    Achievement("calorie_goal_1", "goals", "Bang on", "Finish a day within 10% of your calorie target.", 1, "days", _days("calorie_days")),
    Achievement("calorie_goal_7", "goals", "Dialled in", "Finish 7 days within 10% of your calorie target.", 7, "days", _days("calorie_days")),
    Achievement("calorie_goal_30", "goals", "Calorie pro", "Finish 30 days within 10% of your calorie target.", 30, "days", _days("calorie_days")),
    Achievement("protein_goal_1", "goals", "Protein hit", "Reach your protein target for a day.", 1, "days", _days("protein_days")),
    Achievement("protein_goal_7", "goals", "Protein pro", "Reach your protein target on 7 days.", 7, "days", _days("protein_days")),
    Achievement("water_goal_1", "goals", "Hydrated", "Drink your daily water target.", 1, "days", _days("water_days")),
    Achievement("water_goal_7", "goals", "Hydration habit", "Drink your water target on 7 days.", 7, "days", _days("water_days")),
    Achievement("water_goal_30", "goals", "Water champion", "Drink your water target on 30 days.", 30, "days", _days("water_days")),
    # Weight
    Achievement("first_weigh_in", "weight", "On the scale", "Log your first weigh-in.", 1, "weigh-ins", _days("weigh_in_days")),
    Achievement("weight_halfway", "weight", "Halfway there", "Get halfway from your starting weight to your goal weight.", 50, "%", _weight),
    Achievement("weight_goal", "weight", "Goal reached", "Reach your goal weight.", 100, "%", _weight),
)

ACHIEVEMENT_KEYS = frozenset(achievement.key for achievement in ACHIEVEMENTS)


def _today(today: date | None, utc_offset_minutes: int) -> date:
    if today is not None:
        return today
    return (datetime.now(timezone.utc) + timedelta(minutes=utc_offset_minutes)).date()


def _local_day(moment: datetime, utc_offset_minutes: int) -> date:
    if moment.tzinfo is None:
        moment = moment.replace(tzinfo=timezone.utc)
    return (moment.astimezone(timezone.utc) + timedelta(minutes=utc_offset_minutes)).date()


def _weight_progress(
    db: Session, *, user_id: int, utc_offset_minutes: int, today: date
) -> list[tuple[date, float]] | None:
    goal = db.execute(
        select(UserGoal)
        .where(UserGoal.user_id == user_id)
        .order_by(UserGoal.goal_start_date.desc(), UserGoal.goal_id.desc())
        .limit(1)
    ).scalar_one_or_none()
    if goal is None or goal.goal_weight is None or goal.goal_type == "Maintain Weight":
        return None

    entries = db.execute(
        select(WeightEntry)
        .where(WeightEntry.user_id == user_id)
        .order_by(WeightEntry.recorded_at.asc(), WeightEntry.weight_entry_id.asc())
    ).scalars().all()

    goal_start_day = _local_day(goal.goal_start_date, utc_offset_minutes)
    since_start = [
        entry
        for entry in entries
        if goal_start_day <= _local_day(entry.recorded_at, utc_offset_minutes) <= today
    ]

    if goal.goal_start_weight is not None:
        start = float(goal.goal_start_weight)
    elif since_start:
        start = float(since_start[0].weight_kg)
    else:
        return []
    goal_weight = float(goal.goal_weight)
    distance = start - goal_weight
    # A goal on the wrong side of the starting weight (losing to a heavier
    # weight) or no distance at all has nothing to work towards.
    if distance == 0 or (goal.goal_type == "Lose Weight") != (distance > 0):
        return None

    return [
        (
            _local_day(entry.recorded_at, utc_offset_minutes),
            round((start - float(entry.weight_kg)) / distance * 100, 1),
        )
        for entry in since_start
    ]


def build_history(
    db: Session, *, user_id: int, today: date, utc_offset_minutes: int
) -> History:
    days = sorted(
        day
        for day in logged_days(db, user_id=user_id, utc_offset_minutes=utc_offset_minutes)
        if day <= today
    )
    food = _food_totals(db, user_id, EARLIEST_DAY, today)
    water = _water_totals(db, user_id, EARLIEST_DAY, today)
    targets = _targets(db, user_id)

    weigh_in_times = db.execute(
        select(WeightEntry.created_at).where(WeightEntry.user_id == user_id)
    ).scalars()
    weigh_in_days = sorted(
        day
        for day in (_local_day(moment, utc_offset_minutes) for moment in weigh_in_times)
        if day <= today
    )

    return History(
        today=today,
        logged_days=days,
        calorie_days=sorted(
            day
            for day, totals in food.items()
            if day < today and _within(totals["calories"], targets.calories_kcal, CALORIE_TOLERANCE)
        ),
        protein_days=sorted(
            day for day, totals in food.items() if _at_least(totals["protein"], targets.protein_g)
        ),
        water_days=sorted(
            day for day, total in water.items() if _at_least(total, targets.water_ml)
        ),
        weigh_in_days=weigh_in_days,
        weight_progress=_weight_progress(
            db, user_id=user_id, utc_offset_minutes=utc_offset_minutes, today=today
        ),
    )


def build_achievements(
    db: Session,
    *,
    user_id: int,
    today: date | None = None,
    utc_offset_minutes: int = 0,
) -> AchievementsOut:
    """Every badge with the user's progress, storing any newly earned ones."""
    try:
        return _build_achievements(db, user_id=user_id, today=today, utc_offset_minutes=utc_offset_minutes)
    except IntegrityError:
        # Home and Profile can load at once and both store the same new
        # badge; the second just reads what the first stored.
        db.rollback()
        return _build_achievements(db, user_id=user_id, today=today, utc_offset_minutes=utc_offset_minutes)


def _build_achievements(
    db: Session,
    *,
    user_id: int,
    today: date | None,
    utc_offset_minutes: int,
) -> AchievementsOut:
    if not MIN_UTC_OFFSET_MINUTES <= utc_offset_minutes <= MAX_UTC_OFFSET_MINUTES:
        raise ValueError("utc_offset_minutes must be between -720 and 840.")
    today = _today(today, utc_offset_minutes)
    history = build_history(db, user_id=user_id, today=today, utc_offset_minutes=utc_offset_minutes)

    stored = {
        row.achievement_key: row
        for row in db.execute(
            select(UserAchievement).where(UserAchievement.user_id == user_id)
        ).scalars()
    }

    results: list[AchievementOut] = []
    for achievement in ACHIEVEMENTS:
        progress = achievement.measure(history, achievement.target)
        row = stored.get(achievement.key)
        if row is None and progress.met_on is not None:
            row = UserAchievement(
                user_id=user_id,
                achievement_key=achievement.key,
                earned_on=progress.met_on,
            )
            db.add(row)
            stored[achievement.key] = row
        earned = row is not None
        value = achievement.target if earned else min(progress.value, achievement.target)
        results.append(
            AchievementOut(
                key=achievement.key,
                category=achievement.category,
                title=achievement.title,
                description=achievement.description,
                progress=round(max(value, 0.0), 1),
                target=achievement.target,
                unit=achievement.unit,
                earned=earned,
                earned_on=row.earned_on if row is not None else None,
                is_new=earned and row.seen_at is None,
                available=earned or progress.available,
            )
        )
    db.commit()

    chosen = sorted(
        (row for row in stored.values() if row.featured_position is not None),
        key=lambda row: row.featured_position,
    )
    if chosen:
        featured = [row.achievement_key for row in chosen if row.achievement_key in ACHIEVEMENT_KEYS]
    else:
        order = {achievement.key: index for index, achievement in enumerate(ACHIEVEMENTS)}
        # Most recent first; on the same day, the harder badge (later in the list).
        recent = sorted(
            (row for row in stored.values() if row.achievement_key in ACHIEVEMENT_KEYS),
            key=lambda row: (row.earned_on, order[row.achievement_key]),
            reverse=True,
        )
        featured = [row.achievement_key for row in recent[:MAX_FEATURED]]

    return AchievementsOut(
        earned_count=sum(result.earned for result in results),
        total_count=len(results),
        featured_keys=featured,
        featured_chosen=bool(chosen),
        achievements=results,
    )


def set_featured(db: Session, *, user_id: int, keys: list[str]) -> None:
    """Shows these earned badges on the profile, in this order. An empty
    list goes back to showing the most recent."""
    if len(keys) > MAX_FEATURED:
        raise ValueError(f"Pick at most {MAX_FEATURED} badges.")
    if len(set(keys)) != len(keys):
        raise ValueError("Each badge can only be picked once.")
    rows = {
        row.achievement_key: row
        for row in db.execute(
            select(UserAchievement).where(UserAchievement.user_id == user_id)
        ).scalars()
    }
    missing = [key for key in keys if key not in rows]
    if missing:
        raise ValueError(f"Only earned badges can be shown: {', '.join(missing)}.")
    for row in rows.values():
        row.featured_position = None
    db.flush()
    for position, key in enumerate(keys, start=1):
        rows[key].featured_position = position
    db.commit()


def mark_achievements_seen(db: Session, *, user_id: int) -> int:
    """Marks every earned badge as celebrated. Returns how many changed."""
    rows = db.execute(
        select(UserAchievement).where(
            UserAchievement.user_id == user_id,
            UserAchievement.seen_at.is_(None),
        )
    ).scalars().all()
    now = datetime.now(timezone.utc)
    for row in rows:
        row.seen_at = now
    db.commit()
    return len(rows)
