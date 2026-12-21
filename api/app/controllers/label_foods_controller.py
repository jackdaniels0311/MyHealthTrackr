import logging

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from ..core.api_docs import AUTHENTICATED_RESPONSES, RATE_LIMITED_RESPONSES
from ..core.auth import get_current_user
from ..core.rate_limit import limit_label_scan
from ..database.session import get_db
from ..models import User
from ..schemas import FoodLookupResult, LabelFoodIn, LabelScanRequest, LabelScanResult
from ..services.food_allergies import add_allergy_checks
from ..services.gemini_client import (
    GeminiConfigError,
    GeminiError,
    InvalidPhotoError,
    PhotoTooLargeError,
    decode_photo,
)
from ..services.nutrition_labels import (
    NutritionLabelReader,
    UnreadableLabelError,
    label_food_out,
    save_label_food,
)
from .foods_controller import normalize_barcode

router = APIRouter(tags=["Foods"], responses=AUTHENTICATED_RESPONSES)
_logger = logging.getLogger(__name__)
_label_reader = NutritionLabelReader()


@router.put("/users/me/foods/barcode/{barcode}", response_model=FoodLookupResult)
def save_my_food_for_barcode(
    barcode: str,
    payload: LabelFoodIn,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Save a food from its label, so scanning this barcode finds it next time."""
    saved = save_label_food(
        db, user_id=current_user.id, barcode=normalize_barcode(barcode), food=payload
    )
    food = label_food_out(saved)
    add_allergy_checks(db, current_user.id, [food], looked_up=True)
    return food


@router.post(
    "/users/me/foods/label-scan",
    response_model=LabelScanResult,
    responses=RATE_LIMITED_RESPONSES,
)
def scan_nutrition_label(
    payload: LabelScanRequest,
    current_user: User = Depends(get_current_user),
):
    """Read the nutrition table in a photo. Nothing is saved, photo included."""
    try:
        photo = decode_photo(payload.image_base64)
    except PhotoTooLargeError as exc:
        raise HTTPException(status.HTTP_413_REQUEST_ENTITY_TOO_LARGE, str(exc)) from exc
    except InvalidPhotoError as exc:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, str(exc)) from exc

    # After the checks above, so a photo that is never sent doesn't count.
    limit_label_scan(current_user)

    try:
        return _label_reader.read(photo)
    except UnreadableLabelError as exc:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "We couldn't read a nutrition table in that photo. Try again in good "
            "light, with the whole table in the picture.",
        ) from exc
    except (GeminiConfigError, GeminiError) as exc:
        _logger.warning("Label scan failed: %s", exc)
        raise HTTPException(
            status.HTTP_503_SERVICE_UNAVAILABLE,
            "Label reading is busy right now. Try again later, or type the numbers in."
            if isinstance(exc, GeminiError) and exc.is_quota_exceeded
            else "Label reading isn't available right now. Try again in a minute, "
            "or type the numbers in.",
        ) from exc
