import support  # noqa: F401  (must come before app imports)

import os
import unittest
from datetime import datetime, timedelta, timezone
from unittest import mock

from fastapi import HTTPException
from jose import jwt
from sqlalchemy import select

from app.core import auth
from app.models import User
from app.core import firebase
from support import ApiTestCase


class SystemEndpointTests(ApiTestCase):
    def test_root_and_health_need_no_token(self):
        self.logout()
        self.assertEqual(self.client.get("/").json(), {"message": "MyHealthTrackr API is running!"})
        self.assertEqual(self.client.get("/health").json(), {"status": "ok"})


class FirebaseSignInTests(ApiTestCase):
    def setUp(self):
        super().setUp()
        self.logout()

    def _sign_in(self, token, **body):
        return self.client.post("/auth/firebase", json={"id_token": token, **body})

    def _user_for(self, response) -> User:
        self.assertStatus(response, 200)
        user_id = int(auth.decode_token_payload(response.json()["access_token"])["sub"])
        with self.db() as db:
            user = db.get(User, user_id)
            db.expunge(user)
        return user

    def test_linked_user_gets_access_and_refresh_tokens(self):
        self.firebase.add("t", "uid-one", "one@example.com")
        response = self._sign_in("t")
        self.assertStatus(response, 200)
        body = response.json()
        self.assertEqual(body["token_type"], "bearer")
        self.assertFalse(body["is_new_user"])

        access = auth.decode_token_payload(body["access_token"])
        refresh = auth.decode_token_payload(body["refresh_token"])
        self.assertEqual(access["sub"], "1")
        self.assertEqual(access["token_type"], "access")
        self.assertEqual(refresh["token_type"], "refresh")

    def test_linked_user_is_found_by_uid_even_if_email_changed(self):
        self.firebase.add("t", "uid-one", "renamed@example.com")
        self.assertEqual(self._user_for(self._sign_in("t")).id, 1)

    def test_first_sign_in_creates_user_with_requested_name(self):
        self.firebase.add("t", "uid-new", "new@example.com", email_verified=False, name="Google Name")
        response = self._sign_in("t", name="  Jack  ")
        self.assertTrue(response.json()["is_new_user"])
        user = self._user_for(response)
        self.assertEqual(user.email, "new@example.com")
        self.assertEqual(user.firebase_uid, "uid-new")
        self.assertEqual(user.name, "Jack")
        self.assertTrue(user.is_active)

        # Signing in again finds the same user.
        again = self._sign_in("t")
        self.assertFalse(again.json()["is_new_user"])
        self.assertEqual(self._user_for(again).id, user.id)

    def test_new_user_falls_back_to_provider_name_or_none(self):
        self.firebase.add("g", "uid-g", "g@example.com", name="Google Name", provider="google.com")
        self.assertEqual(self._user_for(self._sign_in("g", name="  ")).name, "Google Name")
        self.firebase.add("p", "uid-p", "p@example.com")
        self.assertIsNone(self._user_for(self._sign_in("p")).name)

    def test_existing_account_is_linked_by_verified_email(self):
        with self.db() as db:
            legacy = User(name=None, email="legacy@example.com")
            db.add(legacy)
            db.commit()
            legacy_id = legacy.id
        self.firebase.add("t", "uid-legacy", "Legacy@Example.com".lower(), name="Legacy")
        response = self._sign_in("t")
        self.assertFalse(response.json()["is_new_user"])
        user = self._user_for(response)
        self.assertEqual(user.id, legacy_id)
        self.assertEqual(user.firebase_uid, "uid-legacy")
        self.assertEqual(user.name, "Legacy")

    def test_existing_account_is_not_linked_by_unverified_email(self):
        with self.db() as db:
            db.add(User(email="legacy@example.com"))
            db.commit()
        self.firebase.add("t", "uid-legacy", "legacy@example.com", email_verified=False)
        response = self._sign_in("t")
        self.assertStatus(response, 409)
        self.assertIn("Verify your email", response.json()["detail"])
        with self.db() as db:
            user = db.scalar(select(User).where(User.email == "legacy@example.com"))
            self.assertIsNone(user.firebase_uid)

    def test_email_already_linked_to_another_firebase_account(self):
        self.firebase.add("t", "uid-other", "one@example.com")
        self.assertStatus(self._sign_in("t"), 409)

    def test_firebase_account_without_email_is_rejected(self):
        self.firebase.add("t", "uid-phone", None)
        self.assertStatus(self._sign_in("t"), 400)

    def test_invalid_token_is_rejected(self):
        response = self._sign_in("not-a-real-token")
        self.assertStatus(response, 401)
        self.assertEqual(response.json()["detail"], "Invalid sign-in token")

    def test_inactive_user_cannot_sign_in(self):
        with self.db() as db:
            db.get(User, 1).is_active = False
            db.commit()
        self.firebase.add("t", "uid-one", "one@example.com")
        self.assertStatus(self._sign_in("t"), 403)

    def test_missing_or_empty_token_is_a_validation_error(self):
        self.assertStatus(self.client.post("/auth/firebase", json={}), 422)
        self.assertStatus(self._sign_in(""), 422)

    def test_access_token_from_sign_in_works_on_protected_routes(self):
        self.firebase.add("t", "uid-one", "one@example.com")
        token = self._sign_in("t").json()["access_token"]
        response = self.client.get("/users/me", headers={"Authorization": f"Bearer {token}"})
        self.assertStatus(response, 200)
        self.assertEqual(response.json()["email"], "one@example.com")

    def test_password_sign_in_and_sign_up_are_gone(self):
        self.assertStatus(
            self.client.post("/auth/login", data={"username": "one@example.com", "password": "x"}),
            404,
        )
        self.assertStatus(
            self.client.post("/users", json={"email": "a@example.com", "password": "s3cret-pass"}),
            404,
        )


class FirebaseConfigurationTests(unittest.TestCase):
    def test_sign_in_is_unavailable_without_a_project_id(self):
        with mock.patch.dict(os.environ, {"FIREBASE_PROJECT_ID": " "}):
            with self.assertRaises(HTTPException) as raised:
                firebase.get_firebase_verifier()
        self.assertEqual(raised.exception.status_code, 503)

    def test_project_id_selects_the_google_verifier(self):
        with mock.patch.dict(os.environ, {"FIREBASE_PROJECT_ID": "my-project"}):
            verifier = firebase.get_firebase_verifier()
        self.assertIsInstance(verifier, firebase.GoogleFirebaseVerifier)
        self.assertEqual(verifier.project_id, "my-project")


class FirebaseClaimsTests(unittest.TestCase):
    CLAIMS = {
        "iss": "https://securetoken.google.com/my-project",
        "aud": "my-project",
        "sub": "uid-123",
        "email": " Person@Example.com ",
        "email_verified": True,
        "name": " Person ",
        "firebase": {"sign_in_provider": "google.com"},
    }

    def test_identity_is_read_from_claims(self):
        identity = firebase.identity_from_claims(self.CLAIMS, "my-project")
        self.assertEqual(
            identity,
            firebase.FirebaseIdentity(
                uid="uid-123",
                email="person@example.com",
                email_verified=True,
                name="Person",
                sign_in_provider="google.com",
            ),
        )

    def test_token_from_another_project_is_rejected(self):
        with self.assertRaises(firebase.FirebaseTokenError):
            firebase.identity_from_claims(self.CLAIMS, "other-project")

    def test_missing_subject_is_rejected(self):
        for sub in (None, "", "x" * 129):
            with self.subTest(sub=sub), self.assertRaises(firebase.FirebaseTokenError):
                firebase.identity_from_claims({**self.CLAIMS, "sub": sub}, "my-project")

    def test_email_verified_must_be_exactly_true(self):
        identity = firebase.identity_from_claims({**self.CLAIMS, "email_verified": "true"}, "my-project")
        self.assertFalse(identity.email_verified)

    def test_google_verifier_turns_library_errors_into_token_errors(self):
        verifier = firebase.GoogleFirebaseVerifier("my-project")
        with mock.patch(
            "google.oauth2.id_token.verify_firebase_token", side_effect=ValueError("expired")
        ):
            with self.assertRaises(firebase.FirebaseTokenError):
                verifier.verify("token")
        with mock.patch(
            "google.oauth2.id_token.verify_firebase_token", return_value=dict(self.CLAIMS)
        ) as verify:
            self.assertEqual(verifier.verify("token").uid, "uid-123")
        self.assertEqual(verify.call_args.kwargs["audience"], "my-project")


class RefreshTokenTests(ApiTestCase):
    def test_refresh_issues_new_tokens(self):
        refresh_token = auth.create_refresh_token(subject="1")
        response = self.client.post("/auth/refresh", json={"refresh_token": refresh_token})
        self.assertStatus(response, 200)
        self.assertEqual(auth.decode_token_payload(response.json()["access_token"])["sub"], "1")

    def test_access_token_cannot_be_used_to_refresh(self):
        access_token = auth.create_access_token(subject="1")
        response = self.client.post("/auth/refresh", json={"refresh_token": access_token})
        self.assertStatus(response, 401)

    def test_garbage_and_expired_refresh_tokens_are_rejected(self):
        expired = auth.create_refresh_token(subject="1", expires_days=-1)
        for token in ("not-a-jwt", expired):
            with self.subTest(token=token[:12]):
                response = self.client.post("/auth/refresh", json={"refresh_token": token})
                self.assertStatus(response, 401)

    def test_refresh_token_signed_with_another_secret_is_rejected(self):
        forged = jwt.encode(
            {
                "sub": "1",
                "token_type": "refresh",
                "exp": datetime.now(timezone.utc) + timedelta(days=1),
            },
            "y" * 32,
            algorithm="HS256",
        )
        self.assertStatus(self.client.post("/auth/refresh", json={"refresh_token": forged}), 401)

    def test_refresh_for_deleted_or_inactive_user(self):
        with self.db() as db:
            db.get(User, 2).is_active = False
            db.commit()
        inactive = self.client.post(
            "/auth/refresh", json={"refresh_token": auth.create_refresh_token(subject="2")}
        )
        self.assertStatus(inactive, 403)

        missing = self.client.post(
            "/auth/refresh", json={"refresh_token": auth.create_refresh_token(subject="999")}
        )
        self.assertStatus(missing, 401)

    def test_empty_refresh_token_is_a_validation_error(self):
        self.assertStatus(self.client.post("/auth/refresh", json={"refresh_token": ""}), 422)


class AccessTokenTests(ApiTestCase):
    def test_protected_route_without_token(self):
        self.logout()
        response = self.client.get("/users/1")
        self.assertStatus(response, 401)
        self.assertEqual(response.headers.get("www-authenticate"), "Bearer")

    def test_refresh_token_is_not_accepted_as_access_token(self):
        self.client.headers["Authorization"] = f"Bearer {auth.create_refresh_token(subject='1')}"
        self.assertStatus(self.client.get("/users/1"), 401)

    def test_expired_access_token(self):
        self.client.headers["Authorization"] = (
            f"Bearer {auth.create_access_token(subject='1', expires_minutes=-1)}"
        )
        self.assertStatus(self.client.get("/users/1"), 401)

    def test_token_with_non_numeric_subject(self):
        self.client.headers["Authorization"] = f"Bearer {auth.create_access_token(subject='abc')}"
        self.assertStatus(self.client.get("/users/me"), 401)

    def test_token_for_deleted_user(self):
        self.login_as(999)
        self.assertStatus(self.client.get("/users/me"), 401)

    def test_inactive_user_is_forbidden(self):
        with self.db() as db:
            db.get(User, 1).is_active = False
            db.commit()
        self.assertStatus(self.client.get("/users/me"), 403)


if __name__ == "__main__":
    unittest.main()
