"""Matching Firebase identities to MyHealthTrackr users."""

from __future__ import annotations

from fastapi import HTTPException, status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from ..core.firebase import FirebaseIdentity
from ..models import User

NAME_MAX_LENGTH = 255


def _clean_name(*candidates: str | None) -> str | None:
    for candidate in candidates:
        if candidate and candidate.strip():
            return candidate.strip()[:NAME_MAX_LENGTH]
    return None


def find_or_create_user(
    db: Session,
    identity: FirebaseIdentity,
    requested_name: str | None = None,
) -> tuple[User, bool]:
    """Return the user for a Firebase identity, linking or creating one if needed.

    1. A user already linked to this Firebase account is returned as it is.
    2. Otherwise an unlinked user with the same email (an account from before
       Firebase) is linked, but only once Firebase says the email is verified,
       so nobody can claim an existing account by signing up with its address.
    3. Otherwise a new user is created.

    The flag is True when the user was created by this call.
    """
    user = db.execute(select(User).where(User.firebase_uid == identity.uid)).scalar_one_or_none()
    if user:
        return user, False

    if not identity.email:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Your sign-in account has no email address.",
        )

    existing = db.execute(select(User).where(User.email == identity.email)).scalar_one_or_none()
    if existing:
        if existing.firebase_uid is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="This email is already linked to a different sign-in.",
            )
        if not identity.email_verified:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=(
                    "An account with this email already exists. "
                    "Verify your email address to link it."
                ),
            )
        existing.firebase_uid = identity.uid
        if not existing.name:
            existing.name = _clean_name(requested_name, identity.name)
        user = existing
        created = False
    else:
        user = User(
            email=identity.email,
            firebase_uid=identity.uid,
            name=_clean_name(requested_name, identity.name),
        )
        db.add(user)
        created = True

    try:
        db.commit()
    except IntegrityError:
        # Two first sign-ins raced each other; the other one won.
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="This account was just set up. Please try signing in again.",
        )
    db.refresh(user)
    return user, created
