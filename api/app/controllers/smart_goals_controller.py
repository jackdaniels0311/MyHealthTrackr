"""Smart goals: the weekly calorie target check, its on/off switch and history."""

import logging

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session

from ..core.api_docs import AUTHENTICATED_RESPONSES
from ..core.auth import get_current_user
from ..database.session import get_db
from ..dependencies import enforce_user_scope
from ..models import User
from ..schemas import GoalAdjustmentOut, SmartGoalsOut, SmartGoalsUpdate
from ..services.goal_adjustments import GoalAdjustmentService

router = APIRouter(tags=["Smart Goals"], responses=AUTHENTICATED_RESPONSES)
logger = logging.getLogger(__name__)

_service = GoalAdjustmentService()


def run_due_check(db: Session, user_id: int) -> None:
    """Runs the weekly check if it's due. Never fails the request it rides on."""
    try:
        if _service.evaluate_if_due(db, user_id=user_id) is not None:
            db.commit()
    except Exception:  # noqa: BLE001 - a failed check must not break target reads
        logger.exception("Smart goals check failed for user %s", user_id)
        db.rollback()


@router.get("/users/{user_id}/smart-goals", response_model=SmartGoalsOut)
def get_smart_goals(
    user_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    enforce_user_scope(user_id, current_user)
    run_due_check(db, user_id)
    return _status_out(db, user_id)


@router.put("/users/{user_id}/smart-goals", response_model=SmartGoalsOut)
def update_smart_goals(
    user_id: int,
    payload: SmartGoalsUpdate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Turns smart goals on or off. Off puts the target back on the plain formula;
    on again picks up the last correction."""
    enforce_user_scope(user_id, current_user)
    try:
        _service.set_enabled(db, user_id=user_id, enabled=payload.enabled)
    except ValueError as error:
        raise HTTPException(status_code=400, detail=str(error)) from error
    db.commit()
    return _status_out(db, user_id)


@router.post("/users/{user_id}/smart-goals/reset", response_model=SmartGoalsOut)
def reset_smart_goals(
    user_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Clears the correction so the target goes back to the plain formula."""
    enforce_user_scope(user_id, current_user)
    try:
        _service.reset(db, user_id=user_id)
    except ValueError as error:
        raise HTTPException(status_code=400, detail=str(error)) from error
    db.commit()
    return _status_out(db, user_id)


def _status_out(db: Session, user_id: int) -> SmartGoalsOut:
    status = _service.status(db, user_id=user_id)
    data = status.data
    return SmartGoalsOut(
        enabled=status.enabled,
        state=status.state,
        correction_kcal=status.correction_kcal,
        last_checked_at=status.last_checked_at,
        next_check_at=status.next_check_at,
        weigh_in_days=data.weigh_in_days if data else 0,
        weigh_in_days_needed=data.weigh_in_days_needed if data else 0,
        tracking_days=data.tracking_days if data else 0,
        tracking_days_needed=data.tracking_days_needed if data else 0,
        logged_days=data.logged_days if data else 0,
        logged_days_needed=data.logged_days_needed if data else 0,
        history=[GoalAdjustmentOut.model_validate(row) for row in status.history],
    )
