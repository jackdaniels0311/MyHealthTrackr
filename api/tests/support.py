"""Shared setup for the API tests.

Import this module before anything from ``app``. It sets the environment the
app needs at import time and fails loudly, rather than skipping, when the
Python version or a dependency is wrong, so a broken test environment can't
pass for a green run. Install ``requirements-dev.txt`` on Python 3.11.
"""

import os
import sys
import unittest

if sys.version_info < (3, 10):
    raise RuntimeError(
        "The API tests need Python 3.10 or newer (the API targets 3.11). "
        f"This is Python {sys.version.split()[0]}."
    )

os.environ.setdefault("DATABASE_URL", "sqlite:///:memory:")
os.environ.setdefault("JWT_SECRET", "x" * 32)
# Keep real Gemini credentials out of the tests even if the shell has them.
os.environ.pop("GEMINI_API_KEY", None)

try:
    from fastapi.testclient import TestClient
    from sqlalchemy import create_engine
    from sqlalchemy.orm import sessionmaker
    from sqlalchemy.pool import StaticPool

    from app.core.auth import create_access_token
    from app.core.firebase import FirebaseIdentity, FirebaseTokenError, get_firebase_verifier
    from app.core.rate_limit import limiter
    from app.database.session import Base, get_db
    from app.main import app
    from app.models import User
except ModuleNotFoundError as exc:
    raise ModuleNotFoundError(
        f"API test dependency is missing: {exc.name}. "
        "Run `pip install -r requirements-dev.txt` on Python 3.11."
    ) from exc


class FakeFirebaseVerifier:
    """Stands in for Google's token check: tokens are keys into ``identities``."""

    def __init__(self):
        self.identities: dict[str, FirebaseIdentity] = {}

    def add(
        self,
        token: str,
        uid: str,
        email: str | None,
        *,
        email_verified: bool = True,
        name: str | None = None,
        provider: str = "password",
    ) -> str:
        self.identities[token] = FirebaseIdentity(
            uid=uid,
            email=email,
            email_verified=email_verified,
            name=name,
            sign_in_provider=provider,
        )
        return token

    def verify(self, id_token: str) -> FirebaseIdentity:
        try:
            return self.identities[id_token]
        except KeyError:
            raise FirebaseTokenError("unknown test token") from None


class ApiTestCase(unittest.TestCase):
    """Runs each test against a fresh in-memory database with two users.

    Requests go through the real JWT authentication: ``self.client`` sends an
    access token for user 1 unless a test switches with ``login_as``.
    """

    def setUp(self):
        self.engine = create_engine(
            "sqlite://",
            connect_args={"check_same_thread": False},
            poolclass=StaticPool,
        )
        Base.metadata.create_all(self.engine)
        self.SessionLocal = sessionmaker(bind=self.engine, autoflush=False)

        with self.SessionLocal() as db:
            db.add_all(
                [
                    User(id=1, name="One", email="one@example.com", firebase_uid="uid-one"),
                    User(id=2, name="Two", email="two@example.com", firebase_uid="uid-two"),
                ]
            )
            db.commit()

        def override_get_db():
            db = self.SessionLocal()
            try:
                yield db
            finally:
                db.close()

        app.dependency_overrides[get_db] = override_get_db
        self.firebase = FakeFirebaseVerifier()
        app.dependency_overrides[get_firebase_verifier] = lambda: self.firebase
        limiter.reset()
        self.client = TestClient(app)
        self.login_as(1)

    def tearDown(self):
        app.dependency_overrides.clear()
        limiter.reset()
        self.engine.dispose()

    def login_as(self, user_id: int) -> None:
        token = create_access_token(subject=str(user_id))
        self.client.headers["Authorization"] = f"Bearer {token}"

    def logout(self) -> None:
        self.client.headers.pop("Authorization", None)

    def db(self):
        return self.SessionLocal()

    def assertStatus(self, response, expected: int) -> None:
        self.assertEqual(response.status_code, expected, response.text)

    # Shortcuts for setting up data through the API ---------------------

    def create_profile(self, user_id: int = 1, **overrides) -> dict:
        body = {
            "date_of_birth": "1995-06-15",
            "gender": "male",
            "height_cm": 180,
            "weight_kg": 80,
            "activity_level": "Active",
            **overrides,
        }
        response = self.client.post(f"/users/{user_id}/health-profiles", json=body)
        self.assertStatus(response, 201)
        return response.json()

    def create_food_log(self, log_date: str = "2026-12-09T08:00:00", user_id: int = 1) -> dict:
        response = self.client.post(f"/users/{user_id}/food-logs", json={"log_date": log_date})
        self.assertStatus(response, 201)
        return response.json()

    def create_meal_log(self, food_log_id: int, meal_type: str = "Breakfast", user_id: int = 1) -> dict:
        response = self.client.post(
            f"/users/{user_id}/meal-logs",
            json={"food_log_id": food_log_id, "meal_type": meal_type},
        )
        self.assertStatus(response, 201)
        return response.json()

    def create_meal_item(self, meal_log_id: int, user_id: int = 1, **values) -> dict:
        body = {"meal_log_id": meal_log_id, "meal_name": "Porridge", "calories": 300, **values}
        response = self.client.post(f"/users/{user_id}/meal-items", json=body)
        self.assertStatus(response, 201)
        return response.json()


__all__ = ["ApiTestCase", "FakeFirebaseVerifier", "TestClient", "app", "limiter"]
