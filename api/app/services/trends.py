"""Daily nutrition and water totals over a date range, for the Trends screen."""

from __future__ import annotations

from datetime import date, timedelta

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from ..models import FoodLog, MealItem, MealLog, UserNutritionTarget, WaterEntry
from ..schemas import TrendDay, TrendsOut, TrendSummary, TrendTargets

# A year plus a leap day: the longest range the app asks for.
MAX_RANGE_DAYS = 366
# A logged day's calories are on target within 10% either side of the target.
CALORIE_TOLERANCE = 0.10


def build_trends(db: Session, *, user_id: int, start_day: date, end_day: date) -> TrendsOut:
    if start_day > end_day:
        raise ValueError("start_day must not be after end_day")
    total_days = (end_day - start_day).days + 1
    if total_days > MAX_RANGE_DAYS:
        raise ValueError(f"The range can be at most {MAX_RANGE_DAYS} days")

    food_by_day = _food_totals(db, user_id, start_day, end_day)
    water_by_day = _water_totals(db, user_id, start_day, end_day)
    targets = _targets(db, user_id)

    days: list[TrendDay] = []
    for offset in range(total_days):
        day = start_day + timedelta(days=offset)
        food = food_by_day.get(day)
        water_ml = water_by_day.get(day, 0)
        calories = food["calories"] if food else 0.0
        protein = food["protein"] if food else 0.0
        days.append(
            TrendDay(
                log_day=day,
                food_logged=food is not None,
                calories_kcal=calories,
                protein_g=protein,
                carbs_g=food["carbs"] if food else 0.0,
                fat_g=food["fat"] if food else 0.0,
                water_ml=water_ml,
                calorie_goal_hit=food is not None
                and _within(calories, targets.calories_kcal, CALORIE_TOLERANCE),
                protein_goal_hit=food is not None
                and _at_least(protein, targets.protein_g),
                water_goal_hit=_at_least(water_ml, targets.water_ml),
            )
        )

    food_days = [day for day in days if day.food_logged]
    water_days = [day for day in days if day.water_ml > 0]
    summary = TrendSummary(
        total_days=total_days,
        days_food_logged=len(food_days),
        days_water_logged=len(water_days),
        average_calories_kcal=_average(day.calories_kcal for day in food_days),
        average_protein_g=_average(day.protein_g for day in food_days),
        average_carbs_g=_average(day.carbs_g for day in food_days),
        average_fat_g=_average(day.fat_g for day in food_days),
        average_water_ml=_average(day.water_ml for day in water_days),
        days_calorie_goal_hit=sum(day.calorie_goal_hit for day in days),
        days_protein_goal_hit=sum(day.protein_goal_hit for day in days),
        days_water_goal_hit=sum(day.water_goal_hit for day in days),
    )
    return TrendsOut(
        start_day=start_day,
        end_day=end_day,
        calorie_tolerance=CALORIE_TOLERANCE,
        targets=targets,
        summary=summary,
        days=days,
    )


def _food_totals(db: Session, user_id: int, start_day: date, end_day: date) -> dict[date, dict]:
    rows = db.execute(
        select(
            FoodLog.log_day,
            func.count(MealItem.meal_item_id),
            func.coalesce(func.sum(MealItem.calories), 0),
            func.coalesce(func.sum(MealItem.protein), 0),
            func.coalesce(func.sum(MealItem.carbs), 0),
            func.coalesce(func.sum(MealItem.fat), 0),
        )
        .join(MealLog, MealLog.food_log_id == FoodLog.food_log_id)
        .join(MealItem, MealItem.meal_log_id == MealLog.meal_log_id)
        .where(
            FoodLog.user_id == user_id,
            FoodLog.log_day >= start_day,
            FoodLog.log_day <= end_day,
        )
        .group_by(FoodLog.log_day)
    ).all()
    return {
        log_day: {
            "calories": _round(calories),
            "protein": _round(protein),
            "carbs": _round(carbs),
            "fat": _round(fat),
        }
        for log_day, item_count, calories, protein, carbs, fat in rows
        if item_count > 0
    }


def _water_totals(db: Session, user_id: int, start_day: date, end_day: date) -> dict[date, int]:
    rows = db.execute(
        select(WaterEntry.log_day, func.sum(WaterEntry.amount_ml))
        .where(
            WaterEntry.user_id == user_id,
            WaterEntry.log_day >= start_day,
            WaterEntry.log_day <= end_day,
        )
        .group_by(WaterEntry.log_day)
    ).all()
    return {log_day: int(total or 0) for log_day, total in rows}


def _targets(db: Session, user_id: int) -> TrendTargets:
    target = db.execute(
        select(UserNutritionTarget).where(UserNutritionTarget.user_id == user_id)
    ).scalar_one_or_none()
    if target is None:
        return TrendTargets()
    water = _positive(target.recommended_water_ml)
    return TrendTargets(
        calories_kcal=_positive(target.recommended_calories_kcal),
        protein_g=_positive(target.recommended_protein_g),
        carbs_g=_positive(target.recommended_carbs_g),
        fat_g=_positive(target.recommended_fat_g),
        water_ml=round(water) if water is not None else None,
    )


def _positive(value) -> float | None:
    if value is None:
        return None
    number = float(value)
    return number if number > 0 else None


def _within(value: float, target: float | None, tolerance: float) -> bool:
    if target is None:
        return False
    return abs(value - target) <= target * tolerance


def _at_least(value: float, target: float | None) -> bool:
    return target is not None and value >= target


def _average(values) -> float | None:
    values = list(values)
    if not values:
        return None
    return _round(sum(values) / len(values))


def _round(value) -> float:
    return round(float(value or 0), 1)
