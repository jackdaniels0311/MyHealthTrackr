from datetime import date

from fastapi import APIRouter, Depends, HTTPException, Query, Response
from sqlalchemy.orm import Session

from ..core.api_docs import AUTHENTICATED_RESPONSES
from ..core.auth import get_current_user
from ..database.session import get_db
from ..dependencies import enforce_user_scope
from ..models import User
from ..schemas import AchievementsOut, FeaturedAchievementsIn
from ..services.achievements import build_achievements, mark_achievements_seen, set_featured

router = APIRouter(tags=["Achievements"], responses=AUTHENTICATED_RESPONSES)


@router.get("/users/{user_id}/achievements", response_model=AchievementsOut)
def list_achievements(
    user_id: int,
    today: date | None = Query(
        default=None,
        description="Today's date on the user's device. Defaults to today in UTC plus the offset.",
    ),
    utc_offset_minutes: int = Query(
        default=0,
        description="The device's offset from UTC in minutes, used to place weigh-ins on the right day.",
    ),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Every badge with the user's progress towards it.

    Badges met for the first time are stored as earned, and stay earned even
    if a target changes later. Earned badges the app hasn't celebrated yet
    come back with ``is_new``."""
    enforce_user_scope(user_id, current_user)
    try:
        return build_achievements(
            db,
            user_id=user_id,
            today=today,
            utc_offset_minutes=utc_offset_minutes,
        )
    except ValueError as error:
        raise HTTPException(status_code=400, detail=str(error)) from error


@router.post("/users/{user_id}/achievements/seen", status_code=204)
def mark_seen(
    user_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Marks every earned badge as celebrated, so ``is_new`` turns false."""
    enforce_user_scope(user_id, current_user)
    mark_achievements_seen(db, user_id=user_id)
    return Response(status_code=204)


@router.put("/users/{user_id}/achievements/featured", response_model=AchievementsOut)
def update_featured(
    user_id: int,
    payload: FeaturedAchievementsIn,
    today: date | None = Query(default=None),
    utc_offset_minutes: int = Query(default=0),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Picks up to three earned badges to show on the profile, in order.
    An empty list goes back to the three most recent."""
    enforce_user_scope(user_id, current_user)
    try:
        set_featured(db, user_id=user_id, keys=payload.keys)
        return build_achievements(
            db,
            user_id=user_id,
            today=today,
            utc_offset_minutes=utc_offset_minutes,
        )
    except ValueError as error:
        raise HTTPException(status_code=400, detail=str(error)) from error
