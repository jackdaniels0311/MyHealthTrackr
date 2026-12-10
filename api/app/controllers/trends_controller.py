from datetime import date

from fastapi import APIRouter, Depends, HTTPException, Query
from sqlalchemy.orm import Session

from ..core.api_docs import AUTHENTICATED_RESPONSES
from ..core.auth import get_current_user
from ..database.session import get_db
from ..dependencies import enforce_user_scope
from ..models import User
from ..schemas import TrendsOut
from ..services.trends import MAX_RANGE_DAYS, build_trends

router = APIRouter(tags=["Trends"], responses=AUTHENTICATED_RESPONSES)


@router.get("/users/{user_id}/trends", response_model=TrendsOut)
def get_trends(
    user_id: int,
    start_day: date = Query(description="First diary day of the range."),
    end_day: date = Query(description=f"Last diary day of the range (at most {MAX_RANGE_DAYS} days in all)."),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Daily calorie, macro and water totals for every day in a range, with the
    user's targets, averages per logged day, and how many days hit each goal."""
    enforce_user_scope(user_id, current_user)
    try:
        return build_trends(db, user_id=user_id, start_day=start_day, end_day=end_day)
    except ValueError as error:
        raise HTTPException(status_code=400, detail=str(error)) from error
