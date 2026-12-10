"""Verification of Firebase Authentication ID tokens.

The app signs people in with Firebase (email/password or Google) and sends the
resulting ID token to ``POST /auth/firebase``. Firebase ID tokens are RS256 JWTs
signed by Google, so checking one needs only the Firebase project ID: the
public signing certificates are fetched from Google, and no service-account key
is involved.

Set FIREBASE_PROJECT_ID to the project's ID. Without it the endpoint answers
503, because no token can be trusted.
"""

from __future__ import annotations

import os
from dataclasses import dataclass
from typing import Any, Protocol

from fastapi import HTTPException, status


class FirebaseTokenError(Exception):
    """The ID token is missing, malformed, expired, or not for this project."""


@dataclass(frozen=True)
class FirebaseIdentity:
    uid: str
    email: str | None
    email_verified: bool
    name: str | None
    sign_in_provider: str | None


class FirebaseVerifier(Protocol):
    def verify(self, id_token: str) -> FirebaseIdentity: ...


def identity_from_claims(claims: dict[str, Any], project_id: str) -> FirebaseIdentity:
    """Check the claims Google's library leaves to the caller and pick out the identity."""
    if claims.get("iss") != f"https://securetoken.google.com/{project_id}":
        raise FirebaseTokenError("Token was not issued for this Firebase project.")
    uid = claims.get("sub")
    if not isinstance(uid, str) or not uid or len(uid) > 128:
        raise FirebaseTokenError("Token has no valid subject.")

    email = claims.get("email")
    name = claims.get("name")
    firebase_claims = claims.get("firebase") or {}
    return FirebaseIdentity(
        uid=uid,
        email=email.strip().lower() if isinstance(email, str) and email.strip() else None,
        email_verified=claims.get("email_verified") is True,
        name=name.strip() if isinstance(name, str) and name.strip() else None,
        sign_in_provider=firebase_claims.get("sign_in_provider"),
    )


class GoogleFirebaseVerifier:
    """Verifies tokens against Google's published Firebase signing certificates."""

    def __init__(self, project_id: str):
        self.project_id = project_id

    def verify(self, id_token: str) -> FirebaseIdentity:
        # Imported here so the rest of the API (and its tests) don't need the
        # network-facing libraries loaded.
        import google.auth.exceptions
        from google.auth.transport import requests as google_requests
        from google.oauth2 import id_token as google_id_token

        try:
            claims = google_id_token.verify_firebase_token(
                id_token,
                google_requests.Request(),
                audience=self.project_id,
                clock_skew_in_seconds=10,
            )
        except (ValueError, google.auth.exceptions.GoogleAuthError) as exc:
            raise FirebaseTokenError(str(exc)) from exc
        if not claims:
            raise FirebaseTokenError("Token could not be verified.")
        return identity_from_claims(claims, self.project_id)


def get_firebase_verifier() -> FirebaseVerifier:
    project_id = os.environ.get("FIREBASE_PROJECT_ID", "").strip()
    if not project_id:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Sign-in is not configured on this server.",
        )
    return GoogleFirebaseVerifier(project_id)
