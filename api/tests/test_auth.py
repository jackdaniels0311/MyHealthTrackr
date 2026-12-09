import support  # noqa: F401  (must come before app imports)

import unittest
from datetime import datetime, timedelta, timezone

from jose import jwt

from app.core import auth
from app.models import User
from support import PASSWORD, ApiTestCase


class SystemEndpointTests(ApiTestCase):
    def test_root_and_health_need_no_token(self):
        self.logout()
        self.assertEqual(self.client.get("/").json(), {"message": "MyHealthTrackr API is running!"})
        self.assertEqual(self.client.get("/health").json(), {"status": "ok"})


class LoginTests(ApiTestCase):
    def _login(self, email="one@example.com", password=PASSWORD):
        return self.client.post("/auth/login", data={"username": email, "password": password})

    def test_login_returns_access_and_refresh_tokens(self):
        response = self._login()
        self.assertStatus(response, 200)
        body = response.json()
        self.assertEqual(body["token_type"], "bearer")

        access = auth.decode_token_payload(body["access_token"])
        refresh = auth.decode_token_payload(body["refresh_token"])
        self.assertEqual(access["sub"], "1")
        self.assertEqual(access["token_type"], "access")
        self.assertEqual(refresh["token_type"], "refresh")

    def test_login_email_is_case_insensitive(self):
        self.assertStatus(self._login(email="ONE@Example.com"), 200)

    def test_wrong_password_and_unknown_email_get_the_same_error(self):
        wrong_password = self._login(password="not-the-password")
        unknown_email = self._login(email="nobody@example.com")
        self.assertStatus(wrong_password, 401)
        self.assertStatus(unknown_email, 401)
        self.assertEqual(wrong_password.json(), unknown_email.json())

    def test_inactive_user_cannot_log_in(self):
        with self.db() as db:
            db.get(User, 1).is_active = False
            db.commit()
        self.assertStatus(self._login(), 403)

    def test_missing_form_fields_are_rejected(self):
        self.assertStatus(self.client.post("/auth/login", data={"username": "one@example.com"}), 422)

    def test_access_token_from_login_works_on_protected_routes(self):
        token = self._login().json()["access_token"]
        self.logout()
        response = self.client.get("/users/me", headers={"Authorization": f"Bearer {token}"})
        self.assertStatus(response, 200)
        self.assertEqual(response.json()["email"], "one@example.com")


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
