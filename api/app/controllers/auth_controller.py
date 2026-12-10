from jose import JWTError
from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy import select
from sqlalchemy.orm import Session

from ..core.api_docs import AUTH_RESPONSES, FIREBASE_SIGN_IN_RESPONSES, RATE_LIMITED_RESPONSES
from ..core.auth import (
    REFRESH_TOKEN_TYPE,
    create_access_token,
    create_refresh_token,
    decode_token_payload,
)
from ..core.firebase import FirebaseTokenError, FirebaseVerifier, get_firebase_verifier
from ..core.rate_limit import limit_firebase_sign_in, limit_token_refresh
from ..database.session import get_db
from ..models import User
from ..schemas import AuthToken, FirebaseSignInRequest, RefreshTokenRequest
from ..services.accounts import find_or_create_user

router = APIRouter(tags=["Auth"], responses=AUTH_RESPONSES)


def _issue_tokens(user: User) -> dict[str, str]:
    return {
        "access_token": create_access_token(subject=str(user.id)),
        "refresh_token": create_refresh_token(subject=str(user.id)),
        "token_type": "bearer",
    }


@router.post(
    "/auth/firebase",
    response_model=AuthToken,
    dependencies=[Depends(limit_firebase_sign_in)],
    responses={**RATE_LIMITED_RESPONSES, **FIREBASE_SIGN_IN_RESPONSES},
)
def firebase_sign_in(
    payload: FirebaseSignInRequest,
    db: Session = Depends(get_db),
    verifier: FirebaseVerifier = Depends(get_firebase_verifier),
):
    """Exchange a Firebase ID token for MyHealthTrackr access and refresh tokens.

    The first sign-in creates the user, or links an existing account with the
    same verified email. ``name`` is only used when the user is created.
    """
    try:
        identity = verifier.verify(payload.id_token)
    except FirebaseTokenError:
        raise HTTPException(status_code=401, detail="Invalid sign-in token")

    user, created = find_or_create_user(db, identity, payload.name)
    if not user.is_active:
        raise HTTPException(status_code=403, detail="Inactive user")
    return {**_issue_tokens(user), "is_new_user": created}


@router.post(
    "/auth/refresh",
    response_model=AuthToken,
    dependencies=[Depends(limit_token_refresh)],
    responses=RATE_LIMITED_RESPONSES,
)
def refresh_token(payload: RefreshTokenRequest, db: Session = Depends(get_db)):
    credentials_exception = HTTPException(
        status_code=401,
        detail="Invalid refresh token",
    )

    try:
        token_payload = decode_token_payload(payload.refresh_token)
        subject = token_payload.get("sub")
        token_type = token_payload.get("token_type")
        if subject is None or token_type != REFRESH_TOKEN_TYPE:
            raise credentials_exception
        user_id = int(subject)
    except (JWTError, ValueError, TypeError):
        raise credentials_exception

    user = db.execute(select(User).where(User.id == user_id)).scalar_one_or_none()
    if not user:
        raise credentials_exception
    if not user.is_active:
        raise HTTPException(status_code=403, detail="Inactive user")

    return _issue_tokens(user)
