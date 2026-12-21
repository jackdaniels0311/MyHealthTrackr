import logging

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from ..core.api_docs import MEAL_ESTIMATE_RESPONSES, RATE_LIMITED_RESPONSES
from ..core.auth import get_current_user
from ..core.rate_limit import limit_meal_estimate
from ..database.session import get_db
from ..dependencies import enforce_user_scope
from ..models import MealItem, User
from ..schemas import (
    LogEstimatedMealRequest,
    LogEstimatedMealResult,
    MealEstimateOut,
    MealEstimateRequest,
)
from ..services.food_logs import (
    find_or_create_food_log_for_datetime,
    find_or_create_meal_log,
    normalize_calorie_meal_type,
)
from ..services.gemini_client import (
    GeminiConfigError,
    GeminiError,
    InvalidPhotoError,
    PhotoTooLargeError,
    decode_photo,
)
from ..services.meal_estimates import MealEstimateService, NoFoodFoundError
from ..services.user_food_history import UserFoodHistoryService

logger = logging.getLogger(__name__)

router = APIRouter(tags=["Meal Estimates"], responses=MEAL_ESTIMATE_RESPONSES)

_meal_estimate_service = MealEstimateService()
_food_history_service = UserFoodHistoryService()


@router.post(
    "/users/{user_id}/meal-estimates",
    response_model=MealEstimateOut,
    dependencies=[Depends(limit_meal_estimate)],
    responses=RATE_LIMITED_RESPONSES,
)
def estimate_meal(
    user_id: int,
    payload: MealEstimateRequest,
    current_user: User = Depends(get_current_user),
):
    """Estimate the foods in a meal from words, a photo or both. Nothing is
    logged or stored."""
    enforce_user_scope(user_id, current_user)
    try:
        photo = decode_photo(payload.image_base64) if payload.image_base64 else None
    except InvalidPhotoError as error:
        raise HTTPException(
            status_code=413 if isinstance(error, PhotoTooLargeError) else 422,
            detail=str(error),
        ) from error

    try:
        return _meal_estimate_service.estimate(text=payload.text, photo=photo)
    except NoFoodFoundError as error:
        raise HTTPException(
            status_code=422,
            detail=(
                "No food was found in that photo. Try another photo, or describe the meal."
                if photo is not None
                else "No food was found in that. Try naming what you ate, such as "
                "\"two eggs on toast and a latte\"."
            ),
        ) from error
    except GeminiConfigError as error:
        raise HTTPException(
            status_code=503, detail="Meal estimates aren't set up on the server yet."
        ) from error
    except GeminiError as error:
        logger.warning("Meal estimate failed: %s", error)
        if error.is_quota_exceeded:
            raise HTTPException(
                status_code=503,
                detail="Meal estimates have reached their limit for now. Please try again later.",
            ) from error
        raise HTTPException(
            status_code=502,
            detail="That meal couldn't be estimated. Please try again.",
        ) from error


@router.post(
    "/users/{user_id}/meal-estimates/log",
    response_model=LogEstimatedMealResult,
    status_code=status.HTTP_201_CREATED,
)
def log_estimated_meal(
    user_id: int,
    payload: LogEstimatedMealRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Log the foods the user checked, all together or not at all."""
    enforce_user_scope(user_id, current_user)
    meal_type = normalize_calorie_meal_type(payload.meal_type)
    if meal_type is None:
        raise HTTPException(status_code=400, detail="Invalid meal type")

    food_log, _ = find_or_create_food_log_for_datetime(
        db, user_id=user_id, log_date=payload.log_date
    )
    meal_log = find_or_create_meal_log(
        db,
        food_log_id=food_log.food_log_id,
        meal_type=meal_type,
        meal_logged_at=payload.log_date,
    )
    for item in payload.items:
        db.add(
            MealItem(
                meal_log_id=meal_log.meal_log_id,
                meal_name=item.name.strip(),
                serving_size=item.amount,
                # Null means grams, as for every other logged food.
                serving_unit="ml" if item.unit == "ml" else None,
                quantity=1,
                calories=item.calories,
                protein=item.protein,
                carbs=item.carbs,
                fat=item.fat,
                fibre=item.fibre,
                sugar=item.sugar,
                meal_logged_at=payload.log_date,
            )
        )
    db.flush()
    _food_history_service.sync_history_entries(
        db,
        user_id=user_id,
        names={item.name for item in payload.items},
        meal_type=meal_type,
    )
    db.commit()
    return LogEstimatedMealResult(
        food_log_id=food_log.food_log_id,
        meal_log_id=meal_log.meal_log_id,
        items_created=len(payload.items),
    )
