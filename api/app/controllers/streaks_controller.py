from datetime import date

from fastapi import APIRouter, Depends, HTTPException, Query
from sqlalchemy.orm import Session

from ..core.api_docs import AUTHENTICATED_RESPONSES
from ..core.auth import get_current_user
from ..database.session import get_db
from ..dependencies import enforce_user_scope
from ..models import User
from ..schemas import StreakOut
from ..services.streaks import build_streak

router = APIRouter(tags=["Streaks"], responses=AUTHENTICATED_RESPONSES)


@router.get("/users/{user_id}/streak", response_model=StreakOut)
def get_streak(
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
    """How many days in a row the user has logged food, water or a weigh-in.

    The streak stays alive through today until the day ends with nothing logged."""
    enforce_user_scope(user_id, current_user)
    try:
        streak = build_streak(
            db,
            user_id=user_id,
            today=today,
            utc_offset_minutes=utc_offset_minutes,
        )
    except ValueError as error:
        raise HTTPException(status_code=400, detail=str(error)) from error
    return StreakOut(
        current_days=streak.current_days,
        longest_days=streak.longest_days,
        logged_today=streak.logged_today,
        last_logged_day=streak.last_logged_day,
    )
