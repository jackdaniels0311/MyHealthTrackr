from __future__ import annotations

from datetime import datetime, time, timedelta
from decimal import Decimal
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from ..core.api_docs import AUTHENTICATED_RESPONSES
from ..core.auth import get_current_user
from ..database.session import get_db
from ..dependencies import enforce_user_scope
from ..models import MealItem, User, UserFoodItem
from ..schemas import (
    DiaryCopyRequest,
    DiaryCopyResult,
    FavouriteFoodCreate,
    FavouriteFoodUpdate,
    FoodSearchResult,
    MealItemOut,
    QuickAddRequest,
    RecentFoodLogRequest,
)
from ..services.food_allergies import add_allergy_checks
from ..services.food_logs import (
    find_food_log_for_day,
    find_or_create_food_log_for_datetime,
    find_or_create_meal_log,
    normalize_calorie_meal_type,
)
from ..services.user_food_history import UserFoodHistoryService

router = APIRouter(tags=["Quick Logging"], responses=AUTHENTICATED_RESPONSES)
_food_history_service = UserFoodHistoryService()

QUICK_ADD_NAME = "Quick add"
WATER_MEAL_TYPE = "water"
NUTRIENT_FIELDS = ("calories", "protein", "carbs", "fat", "fibre", "sugar")


@router.post(
    "/users/{user_id}/recent-foods/{user_food_item_id}/log",
    response_model=MealItemOut,
    status_code=status.HTTP_201_CREATED,
)
def log_recent_food(
    user_id: int,
    user_food_item_id: int,
    payload: RecentFoodLogRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Log a food from the recent foods list again with its last portion."""
    enforce_user_scope(user_id, current_user)
    history_item = db.execute(
        select(UserFoodItem).where(
            UserFoodItem.user_id == user_id,
            UserFoodItem.user_food_item_id == user_food_item_id,
        )
    ).scalar_one_or_none()
    if history_item is None:
        raise HTTPException(status_code=404, detail="Recent food not found")

    meal_type = (
        _require_calorie_meal_type(payload.meal_type)
        if payload.meal_type is not None
        else history_item.meal_type
    )
    servings = payload.servings

    food_log, _ = find_or_create_food_log_for_datetime(
        db,
        user_id=user_id,
        log_date=payload.log_date,
    )
    meal_log = find_or_create_meal_log(
        db,
        food_log_id=food_log.food_log_id,
        meal_type=meal_type,
        meal_logged_at=payload.log_date,
    )

    meal_item = MealItem(
        meal_log_id=meal_log.meal_log_id,
        meal_name=history_item.meal_name,
        serving_size=history_item.serving_size,
        serving_unit=history_item.serving_unit,
        quantity=_scale(history_item.quantity if history_item.quantity is not None else 1, servings),
        meal_logged_at=payload.log_date,
        **{
            field: _scale(getattr(history_item, field), servings)
            for field in NUTRIENT_FIELDS
        },
    )
    db.add(meal_item)
    db.flush()
    _food_history_service.sync_history_entry(
        db,
        user_id=user_id,
        normalized_name=meal_item.meal_name,
        meal_type=meal_log.meal_type,
    )
    db.commit()
    db.refresh(meal_item)
    return meal_item


@router.get(
    "/users/{user_id}/favourite-foods",
    response_model=list[FoodSearchResult],
)
def list_favourite_foods(
    user_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Every food the user has starred, by name."""
    enforce_user_scope(user_id, current_user)
    favourites = _food_history_service.favourites_for_user(db, user_id=user_id)
    return add_allergy_checks(db, user_id, favourites)


@router.post(
    "/users/{user_id}/favourite-foods",
    response_model=FoodSearchResult,
    status_code=status.HTTP_201_CREATED,
)
def add_favourite_food(
    user_id: int,
    payload: FavouriteFoodCreate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Star a food from search, even one that hasn't been logged yet."""
    enforce_user_scope(user_id, current_user)
    meal_type = _require_calorie_meal_type(payload.meal_type)
    history_item = _food_history_service.add_favourite(
        db,
        user_id=user_id,
        meal_name=payload.meal_name,
        meal_type=meal_type,
        serving_size=payload.serving_size,
        serving_unit=payload.serving_unit,
        quantity=payload.quantity,
        nutrients={field: getattr(payload, field) for field in NUTRIENT_FIELDS},
    )
    if history_item is None:
        raise HTTPException(status_code=400, detail="That food can't be a favourite")
    result = _food_history_service.to_search_result(history_item)
    add_allergy_checks(db, user_id, [result])
    db.commit()
    return result


@router.put(
    "/users/{user_id}/recent-foods/{user_food_item_id}/favourite",
    response_model=FoodSearchResult,
)
def set_favourite_food(
    user_id: int,
    user_food_item_id: int,
    payload: FavouriteFoodUpdate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Star or unstar a food from the recent foods list."""
    enforce_user_scope(user_id, current_user)
    history_item = _food_history_service.set_favourite(
        db,
        user_id=user_id,
        user_food_item_id=user_food_item_id,
        is_favourite=payload.is_favourite,
    )
    if history_item is None:
        raise HTTPException(status_code=404, detail="Recent food not found")
    result = _food_history_service.to_search_result(history_item)
    add_allergy_checks(db, user_id, [result])
    db.commit()
    return result


@router.post(
    "/users/{user_id}/diary/copy",
    response_model=DiaryCopyResult,
    status_code=status.HTTP_201_CREATED,
)
def copy_diary_entries(
    user_id: int,
    payload: DiaryCopyRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Copy one meal, or a whole day's meals, from one diary day to another."""
    enforce_user_scope(user_id, current_user)

    if payload.target_meal_type is not None and payload.meal_type is None:
        raise HTTPException(
            status_code=400,
            detail="target_meal_type can only be used when copying a single meal",
        )

    source_meal_type = (
        payload.meal_type.strip().lower() if payload.meal_type is not None else None
    )
    target_meal_type = (
        _require_calorie_meal_type(payload.target_meal_type)
        if payload.target_meal_type is not None
        else None
    )
    if (
        payload.source_day == payload.target_day
        and (target_meal_type is None or target_meal_type.lower() == source_meal_type)
    ):
        raise HTTPException(
            status_code=400,
            detail="Choose a different day or meal to copy into",
        )

    source_log = find_food_log_for_day(db, user_id=user_id, log_day=payload.source_day)
    source_meals = []
    if source_log is not None:
        for meal_log in sorted(source_log.meal_logs, key=lambda log: log.meal_log_id):
            meal_type_key = meal_log.meal_type.strip().lower()
            if meal_type_key == WATER_MEAL_TYPE:
                continue
            if source_meal_type is not None and meal_type_key != source_meal_type:
                continue
            items = [
                item
                for item in sorted(meal_log.meal_items, key=lambda item: item.meal_item_id)
                if item.meal_name.strip().lower() != WATER_MEAL_TYPE
            ]
            if items:
                source_meals.append((meal_log, items))

    if not source_meals:
        raise HTTPException(status_code=404, detail="Nothing logged to copy")

    day_shift = payload.target_day - payload.source_day
    target_log_date = datetime.combine(payload.target_day, time(12, 0))
    food_log, _ = find_or_create_food_log_for_datetime(
        db,
        user_id=user_id,
        log_date=target_log_date,
    )

    copied = 0
    copied_meal_types: list[str] = []
    for source_meal, items in source_meals:
        meal_type = target_meal_type or source_meal.meal_type
        meal_log = find_or_create_meal_log(
            db,
            food_log_id=food_log.food_log_id,
            meal_type=meal_type,
            meal_logged_at=_shift(source_meal.meal_logged_at, day_shift) or target_log_date,
        )
        # Saved-meal groups stay grouped in the copy, under a fresh group id.
        new_group_ids: dict[str, str] = {}
        names: set[str] = set()
        for item in items:
            group_id = None
            if item.meal_group_id:
                group_id = new_group_ids.setdefault(item.meal_group_id, str(uuid4()))
            db.add(
                MealItem(
                    meal_log_id=meal_log.meal_log_id,
                    meal_name=item.meal_name,
                    meal_group_id=group_id,
                    meal_group_name=item.meal_group_name if group_id else None,
                    serving_size=item.serving_size,
                    serving_unit=item.serving_unit,
                    quantity=item.quantity,
                    meal_logged_at=_shift(item.meal_logged_at, day_shift) or target_log_date,
                    **{field: getattr(item, field) for field in NUTRIENT_FIELDS},
                )
            )
            names.add(item.meal_name)
            copied += 1
        db.flush()
        _food_history_service.sync_history_entries(
            db,
            user_id=user_id,
            names=names,
            meal_type=meal_log.meal_type,
        )
        if meal_log.meal_type not in copied_meal_types:
            copied_meal_types.append(meal_log.meal_type)

    db.commit()
    return DiaryCopyResult(
        food_log_id=food_log.food_log_id,
        items_copied=copied,
        meal_types=copied_meal_types,
    )


@router.post(
    "/users/{user_id}/quick-add",
    response_model=MealItemOut,
    status_code=status.HTTP_201_CREATED,
)
def quick_add_calories(
    user_id: int,
    payload: QuickAddRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Log calories (and optional macros) without picking a food."""
    enforce_user_scope(user_id, current_user)
    meal_type = _require_calorie_meal_type(payload.meal_type)
    name = " ".join((payload.name or "").split()) or QUICK_ADD_NAME

    food_log, _ = find_or_create_food_log_for_datetime(
        db,
        user_id=user_id,
        log_date=payload.log_date,
    )
    meal_log = find_or_create_meal_log(
        db,
        food_log_id=food_log.food_log_id,
        meal_type=meal_type,
        meal_logged_at=payload.log_date,
    )
    meal_item = MealItem(
        meal_log_id=meal_log.meal_log_id,
        meal_name=name,
        quantity=1,
        calories=payload.calories,
        protein=payload.protein,
        carbs=payload.carbs,
        fat=payload.fat,
        meal_logged_at=payload.log_date,
    )
    db.add(meal_item)
    db.flush()
    # A labelled quick add joins the recent foods list so it can be re-logged
    # in one tap; a plain "Quick add" is excluded by the history service.
    _food_history_service.sync_history_entry(
        db,
        user_id=user_id,
        normalized_name=name,
        meal_type=meal_log.meal_type,
    )
    db.commit()
    db.refresh(meal_item)
    return meal_item


def _require_calorie_meal_type(value: str) -> str:
    meal_type = normalize_calorie_meal_type(value)
    if meal_type is None:
        raise HTTPException(
            status_code=400,
            detail="Meal type must be Breakfast, Lunch, Dinner or Snacks",
        )
    return meal_type


def _scale(value: Decimal | float | int | None, factor: float) -> float | None:
    if value is None:
        return None
    return round(float(value) * factor, 2)


def _shift(value: datetime | None, delta: timedelta) -> datetime | None:
    if value is None:
        return None
    return value + delta
