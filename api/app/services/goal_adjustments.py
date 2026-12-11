"""Smart goals: adjust the calorie target from the user's real weight trend.

The formula target (Mifflin-St Jeor times an activity multiplier) is only an
estimate of how much a person burns. Once a week, when there's enough data,
this compares what the user actually ate with how their weight actually moved
over the last four weeks:

    measured TDEE = average intake - (weight change per day x 7700 kcal/kg)

The gap between that and the formula TDEE becomes a correction that is added
to the formula from then on, so weight and goal changes still flow through the
formula as before. To stay safe with noisy or incomplete logging, the
correction moves at most 150 kcal a week, ignores gaps under 50 kcal, and
never exceeds 20% of the formula TDEE. The calorie floor still applies.

Checks run lazily, when the app asks for targets or a weigh-in is saved, so
nothing needs a scheduler.
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from datetime import date, datetime, time, timedelta, timezone

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from ..models import FoodLog, GoalAdjustment, MealItem, MealLog, UserProfile, WeightEntry
from .nutrition_targets import NutritionTargetCalculator

WINDOW_DAYS = 28
CHECK_INTERVAL = timedelta(days=7)
MIN_WEIGH_IN_DAYS = 3
# Days from the first to the last weigh-in, counting both.
MIN_TRACKING_DAYS = 14
MIN_LOGGED_DAYS = 10
# Share of the tracked days that need food logged.
MIN_LOGGED_SHARE = 0.7
# A day only counts as logged when it has at least this many calories, or half
# the current target if that's more: a day with just breakfast would make it
# look as if the user burns far less than they do.
MIN_LOGGED_DAY_KCAL = 800.0
MAX_STEP_KCAL = 150.0
DEADBAND_KCAL = 50.0
MAX_CORRECTION_SHARE = 0.20
KCAL_PER_KG = 7700.0
HISTORY_LIMIT = 12

OUTCOME_ADJUSTED = "adjusted"
OUTCOME_ON_TRACK = "on_track"
OUTCOME_RESET = "reset"


@dataclass(frozen=True)
class WindowData:
    window_start: date
    window_end: date
    weigh_in_days: int
    tracking_days: int
    logged_days: int
    average_intake_kcal: float | None
    weight_change_kg_per_day: float | None

    @property
    def weigh_in_days_needed(self) -> int:
        return max(0, MIN_WEIGH_IN_DAYS - self.weigh_in_days)

    @property
    def tracking_days_needed(self) -> int:
        return max(0, MIN_TRACKING_DAYS - self.tracking_days)

    @property
    def logged_days_needed(self) -> int:
        # The share is of the tracked days, or of the minimum if fewer so far.
        share_needed = math.ceil(MIN_LOGGED_SHARE * max(self.tracking_days, MIN_TRACKING_DAYS))
        return max(0, MIN_LOGGED_DAYS - self.logged_days, share_needed - self.logged_days)

    @property
    def ready(self) -> bool:
        return (
            self.weigh_in_days_needed == 0
            and self.tracking_days_needed == 0
            and self.logged_days_needed == 0
            and self.average_intake_kcal is not None
            and self.weight_change_kg_per_day is not None
        )


@dataclass(frozen=True)
class SmartGoalsStatus:
    enabled: bool
    state: str  # "off", "needs_profile", "collecting" or "active"
    correction_kcal: float
    last_checked_at: datetime | None
    next_check_at: datetime | None
    data: WindowData | None
    history: list[GoalAdjustment]


class GoalAdjustmentService:
    def __init__(self) -> None:
        self._calculator = NutritionTargetCalculator()

    # Reading data -----------------------------------------------------------

    def collect_window(
        self,
        db: Session,
        *,
        user_id: int,
        today: date,
        calorie_target_kcal: float,
    ) -> WindowData:
        window_end = today - timedelta(days=1)  # today isn't finished yet
        window_start = window_end - timedelta(days=WINDOW_DAYS - 1)

        daily_weights = _daily_weights(db, user_id, window_start, window_end)
        weigh_in_days = len(daily_weights)
        if weigh_in_days == 0:
            return WindowData(window_start, window_end, 0, 0, 0, None, None)

        first_day = min(daily_weights)
        last_day = max(daily_weights)
        tracking_days = (last_day - first_day).days + 1

        threshold = max(MIN_LOGGED_DAY_KCAL, calorie_target_kcal * 0.5)
        intake = [
            calories
            for day, calories in _daily_calories(db, user_id, first_day, last_day).items()
            if calories >= threshold
        ]
        average_intake = sum(intake) / len(intake) if intake else None

        slope = _slope_per_day(daily_weights) if weigh_in_days >= 2 else None
        return WindowData(
            window_start=window_start,
            window_end=window_end,
            weigh_in_days=weigh_in_days,
            tracking_days=tracking_days,
            logged_days=len(intake),
            average_intake_kcal=average_intake,
            weight_change_kg_per_day=slope,
        )

    def history(self, db: Session, *, user_id: int, limit: int = HISTORY_LIMIT) -> list[GoalAdjustment]:
        return list(
            db.execute(
                select(GoalAdjustment)
                .where(GoalAdjustment.user_id == user_id)
                .order_by(
                    GoalAdjustment.created_at.desc(),
                    GoalAdjustment.goal_adjustment_id.desc(),
                )
                .limit(limit)
            ).scalars()
        )

    def status(self, db: Session, *, user_id: int, now: datetime | None = None) -> SmartGoalsStatus:
        now = _utc(now)
        profile = _profile(db, user_id)
        enabled = profile is None or profile.adaptive_goals_enabled is not False
        checked_at = _utc_or_none(profile.adaptive_goals_checked_at) if profile else None
        history = self.history(db, user_id=user_id)

        try:
            current = self._calculator.calculate_for_user(db, user_id)
        except ValueError:
            return SmartGoalsStatus(enabled, "needs_profile", 0.0, checked_at, None, None, history)

        if not enabled:
            return SmartGoalsStatus(False, "off", 0.0, checked_at, None, None, history)

        data = self.collect_window(
            db,
            user_id=user_id,
            today=now.date(),
            calorie_target_kcal=current.recommended_calories_kcal,
        )
        next_check = checked_at + CHECK_INTERVAL if checked_at else None
        if not data.ready:
            state = "collecting"
            next_check = None
        else:
            state = "active"
            if next_check is None or next_check < now:
                next_check = now
        return SmartGoalsStatus(
            True,
            state,
            current.tdee_correction_kcal,
            checked_at,
            next_check,
            data,
            history,
        )

    # Changing things ---------------------------------------------------------

    def evaluate_if_due(
        self,
        db: Session,
        *,
        user_id: int,
        now: datetime | None = None,
        force: bool = False,
    ) -> GoalAdjustment | None:
        """Runs the weekly check when it's due and there's enough data.

        Returns the new history row, or None when nothing was checked.
        """
        now = _utc(now)
        profile = _profile(db, user_id)
        if profile is None or profile.adaptive_goals_enabled is False:
            return None
        checked_at = _utc_or_none(profile.adaptive_goals_checked_at)
        if not force and checked_at is not None and now - checked_at < CHECK_INTERVAL:
            return None

        try:
            formula = self._calculator.calculate_for_user(db, user_id, tdee_correction_kcal=0)
            current = self._calculator.calculate_for_user(db, user_id)
        except ValueError:
            return None

        data = self.collect_window(
            db,
            user_id=user_id,
            today=now.date(),
            calorie_target_kcal=current.recommended_calories_kcal,
        )
        if not data.ready:
            # Not enough yet: look again next time rather than waiting a week.
            return None

        measured_tdee = data.average_intake_kcal - data.weight_change_kg_per_day * KCAL_PER_KG
        previous_correction = current.tdee_correction_kcal
        new_correction = next_correction(
            previous_correction=previous_correction,
            measured_tdee_kcal=measured_tdee,
            formula_tdee_kcal=formula.tdee_kcal,
        )
        updated = self._calculator.calculate_for_user(
            db, user_id, tdee_correction_kcal=new_correction
        )
        calories_changed = abs(updated.recommended_calories_kcal - current.recommended_calories_kcal) >= 1

        adjustment = GoalAdjustment(
            user_id=user_id,
            window_start=data.window_start,
            window_end=data.window_end,
            logged_days=data.logged_days,
            weigh_in_days=data.weigh_in_days,
            average_intake_kcal=round(data.average_intake_kcal, 1),
            weekly_weight_change_kg=round(data.weight_change_kg_per_day * 7, 3),
            planned_weekly_change_kg=formula.weekly_goal_kg,
            measured_tdee_kcal=round(measured_tdee, 1),
            formula_tdee_kcal=formula.tdee_kcal,
            previous_correction_kcal=round(previous_correction, 1),
            correction_kcal=round(new_correction, 1),
            previous_calories_kcal=current.recommended_calories_kcal,
            new_calories_kcal=updated.recommended_calories_kcal,
            outcome=OUTCOME_ADJUSTED if calories_changed else OUTCOME_ON_TRACK,
            created_at=now,
        )
        db.add(adjustment)
        profile.adaptive_goals_checked_at = now
        db.flush()
        self._calculator.sync_for_user(db, user_id)
        return adjustment

    def set_enabled(self, db: Session, *, user_id: int, enabled: bool) -> None:
        profile = _profile(db, user_id)
        if profile is None:
            raise ValueError("A health profile is required before smart goals can be changed.")
        profile.adaptive_goals_enabled = enabled
        db.flush()
        self._calculator.sync_or_clear_for_user(db, user_id)
        if enabled:
            self.evaluate_if_due(db, user_id=user_id)

    def reset(self, db: Session, *, user_id: int, now: datetime | None = None) -> GoalAdjustment:
        """Drops the correction so the target goes back to the plain formula.

        The weekly checks carry on from here unless smart goals are off.
        """
        now = _utc(now)
        current = self._calculator.calculate_for_user(db, user_id)
        formula = self._calculator.calculate_for_user(db, user_id, tdee_correction_kcal=0)
        today = now.date()
        adjustment = GoalAdjustment(
            user_id=user_id,
            window_start=today,
            window_end=today,
            logged_days=0,
            weigh_in_days=0,
            average_intake_kcal=0,
            weekly_weight_change_kg=0,
            planned_weekly_change_kg=formula.weekly_goal_kg,
            measured_tdee_kcal=formula.tdee_kcal,
            formula_tdee_kcal=formula.tdee_kcal,
            previous_correction_kcal=current.tdee_correction_kcal,
            correction_kcal=0,
            previous_calories_kcal=current.recommended_calories_kcal,
            new_calories_kcal=formula.recommended_calories_kcal,
            outcome=OUTCOME_RESET,
            created_at=now,
        )
        db.add(adjustment)
        profile = _profile(db, user_id)
        if profile is not None:
            # Give the fresh start a full week before the next check.
            profile.adaptive_goals_checked_at = now
        db.flush()
        self._calculator.sync_for_user(db, user_id)
        return adjustment


def next_correction(
    *,
    previous_correction: float,
    measured_tdee_kcal: float,
    formula_tdee_kcal: float,
) -> float:
    """Moves the correction towards what the data shows, a limited step at a time."""
    limit = MAX_CORRECTION_SHARE * formula_tdee_kcal
    wanted = max(-limit, min(limit, measured_tdee_kcal - formula_tdee_kcal))
    gap = wanted - previous_correction
    if abs(gap) < DEADBAND_KCAL:
        return previous_correction
    step = max(-MAX_STEP_KCAL, min(MAX_STEP_KCAL, gap))
    return max(-limit, min(limit, previous_correction + step))


def _profile(db: Session, user_id: int) -> UserProfile | None:
    return db.execute(
        select(UserProfile).where(UserProfile.user_id == user_id)
    ).scalar_one_or_none()


def _daily_weights(db: Session, user_id: int, start: date, end: date) -> dict[date, float]:
    rows = db.execute(
        select(WeightEntry.recorded_at, WeightEntry.weight_kg).where(
            WeightEntry.user_id == user_id,
            WeightEntry.recorded_at >= datetime.combine(start, time.min, tzinfo=timezone.utc),
            WeightEntry.recorded_at < datetime.combine(end + timedelta(days=1), time.min, tzinfo=timezone.utc),
        )
    ).all()
    by_day: dict[date, list[float]] = {}
    for recorded_at, weight in rows:
        day = _utc(recorded_at).date()
        if start <= day <= end:
            by_day.setdefault(day, []).append(float(weight))
    return {day: sum(values) / len(values) for day, values in by_day.items()}


def _daily_calories(db: Session, user_id: int, start: date, end: date) -> dict[date, float]:
    rows = db.execute(
        select(FoodLog.log_day, func.coalesce(func.sum(MealItem.calories), 0))
        .join(MealLog, MealLog.food_log_id == FoodLog.food_log_id)
        .join(MealItem, MealItem.meal_log_id == MealLog.meal_log_id)
        .where(
            FoodLog.user_id == user_id,
            FoodLog.log_day >= start,
            FoodLog.log_day <= end,
        )
        .group_by(FoodLog.log_day)
    ).all()
    return {log_day: float(total or 0) for log_day, total in rows}


def _slope_per_day(daily_weights: dict[date, float]) -> float:
    """Least-squares trend in kg per day, which shrugs off single noisy weigh-ins."""
    origin = min(daily_weights)
    points = [((day - origin).days, weight) for day, weight in daily_weights.items()]
    n = len(points)
    mean_x = sum(x for x, _ in points) / n
    mean_y = sum(y for _, y in points) / n
    spread = sum((x - mean_x) ** 2 for x, _ in points)
    if spread == 0:
        return 0.0
    return sum((x - mean_x) * (y - mean_y) for x, y in points) / spread


def _utc(value: datetime | None) -> datetime:
    if value is None:
        return datetime.now(timezone.utc)
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc)


def _utc_or_none(value: datetime | None) -> datetime | None:
    return None if value is None else _utc(value)
