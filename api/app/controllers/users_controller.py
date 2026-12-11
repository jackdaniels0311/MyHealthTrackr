import base64
import binascii
from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, Response, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from ..core.api_docs import CONFLICT_RESPONSES
from ..core.auth import get_current_user
from ..database.session import get_db
from ..dependencies import enforce_user_scope, require_user
from ..models import User, UserAppearance, UserAvatar
from ..services.account_data import delete_user_and_data, export_user_data
from ..schemas import (
    AVATAR_MAX_IMAGE_BYTES,
    AppearanceIn,
    AppearanceOut,
    AvatarIn,
    AvatarOut,
    UserOut,
    UserUpdate,
)

router = APIRouter(tags=["Users"], responses=CONFLICT_RESPONSES)


@router.get("/users/me", response_model=UserOut, include_in_schema=False)
def read_me(current_user: User = Depends(get_current_user)):
    return current_user


@router.put("/users/me", response_model=UserOut, include_in_schema=False)
def update_me(
    payload: UserUpdate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    return update_user(
        user_id=current_user.id,
        payload=payload,
        db=db,
        current_user=current_user,
    )


@router.get("/users/me/export")
def export_my_data(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """A copy of everything stored for the signed-in user, as one JSON document.

    ``data`` holds a list of rows for each kind of record (food logs, meal
    items, weight and water entries, goals, saved meals and so on). Profile
    photos are base64 encoded.
    """
    return export_user_data(db, current_user)


@router.delete("/users/me", status_code=status.HTTP_204_NO_CONTENT)
def delete_me(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Permanently delete the signed-in user's account and all of their data.

    The app deletes the Firebase sign-in itself, after this succeeds.
    """
    delete_user_and_data(db, current_user)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


def _avatar_out(avatar: UserAvatar | None) -> AvatarOut:
    if avatar is None:
        return AvatarOut()
    return AvatarOut(
        preset=avatar.preset,
        image_base64=base64.b64encode(avatar.image).decode("ascii") if avatar.image else None,
        updated_at=avatar.updated_at,
    )


def _image_content_type(data: bytes) -> str | None:
    if data.startswith(b"\xff\xd8\xff"):
        return "image/jpeg"
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    return None


@router.get("/users/me/avatar", response_model=AvatarOut)
def read_my_avatar(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """The signed-in user's profile picture. All fields are null when none is set."""
    return _avatar_out(db.get(UserAvatar, current_user.id))


@router.put("/users/me/avatar", response_model=AvatarOut)
def update_my_avatar(
    payload: AvatarIn,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Set the profile picture to a preset icon or an uploaded JPEG or PNG."""
    image: bytes | None = None
    content_type: str | None = None
    if payload.image_base64 is not None:
        try:
            image = base64.b64decode(payload.image_base64, validate=False)
        except (binascii.Error, ValueError):
            raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "The image is not valid base64.")
        if len(image) > AVATAR_MAX_IMAGE_BYTES:
            raise HTTPException(
                status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
                "The image is too large. Pick a smaller photo.",
            )
        content_type = _image_content_type(image)
        if content_type is None:
            raise HTTPException(
                status.HTTP_422_UNPROCESSABLE_ENTITY,
                "The image must be a JPEG or PNG.",
            )

    avatar = db.get(UserAvatar, current_user.id)
    if avatar is None:
        avatar = UserAvatar(user_id=current_user.id)
        db.add(avatar)
    avatar.preset = payload.preset
    avatar.image = image
    avatar.image_content_type = content_type
    # Set explicitly so the app can tell a new picture from the old one even
    # when the database's onupdate doesn't fire (e.g. the same preset again).
    avatar.updated_at = datetime.now(timezone.utc)
    db.commit()
    db.refresh(avatar)
    return _avatar_out(avatar)


@router.get("/users/me/appearance", response_model=AppearanceOut)
def read_my_appearance(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """The look saved to the account: theme mode and accent colour. Both are
    null until the user has picked one, and the app then keeps its own."""
    appearance = db.get(UserAppearance, current_user.id)
    if appearance is None:
        return AppearanceOut()
    return AppearanceOut(
        theme_mode=appearance.theme_mode,
        accent=appearance.accent,
        updated_at=appearance.updated_at,
    )


@router.put("/users/me/appearance", response_model=AppearanceOut)
def update_my_appearance(
    payload: AppearanceIn,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Save the look to the account, so the user's other devices use it too."""
    appearance = db.get(UserAppearance, current_user.id)
    if appearance is None:
        appearance = UserAppearance(user_id=current_user.id)
        db.add(appearance)
    appearance.theme_mode = payload.theme_mode
    appearance.accent = payload.accent
    appearance.updated_at = datetime.now(timezone.utc)
    db.commit()
    db.refresh(appearance)
    return AppearanceOut(
        theme_mode=appearance.theme_mode,
        accent=appearance.accent,
        updated_at=appearance.updated_at,
    )


@router.delete("/users/me/avatar", status_code=status.HTTP_204_NO_CONTENT)
def delete_my_avatar(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Remove the profile picture; the app falls back to the user's initials."""
    avatar = db.get(UserAvatar, current_user.id)
    if avatar is not None:
        db.delete(avatar)
        db.commit()
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.get("/users/{user_id}", response_model=UserOut)
def get_user(
    user_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    enforce_user_scope(user_id, current_user)
    return require_user(db, user_id)


@router.put("/users/{user_id}", response_model=UserOut)
def update_user(
    user_id: int,
    payload: UserUpdate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    enforce_user_scope(user_id, current_user)
    user = require_user(db, user_id)
    user.name = payload.name.strip() if payload.name else None
    db.commit()
    db.refresh(user)
    return user


@router.delete("/users/{user_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_user(
    user_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    enforce_user_scope(user_id, current_user)
    delete_user_and_data(db, require_user(db, user_id))
    return Response(status_code=status.HTTP_204_NO_CONTENT)
