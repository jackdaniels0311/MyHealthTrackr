import support  # noqa: F401  (must come before app imports)

import unittest
from unittest import mock

from fastapi import HTTPException

from app.controllers import meal_plans_controller
from app.core import rate_limit
from app.core.auth import create_refresh_token
from app.core.rate_limit import RateLimit, RateLimiter
from support import PASSWORD, ApiTestCase
from test_meal_plans import DEFAULT_GROUPS, gemini_response


class FakeClock:
    def __init__(self):
        self.now = 1000.0

    def __call__(self):
        return self.now


class RateLimiterTests(unittest.TestCase):
    def setUp(self):
        self.clock = FakeClock()
        self.limiter = RateLimiter(clock=self.clock)
        self.limiter.enabled = True
        self.limit = RateLimit(count=3, seconds=60)

    def test_allows_up_to_the_limit_then_rejects_with_retry_after(self):
        for _ in range(3):
            self.limiter.hit("k", self.limit)
        self.clock.now += 20
        with self.assertRaises(HTTPException) as ctx:
            self.limiter.hit("k", self.limit)
        self.assertEqual(ctx.exception.status_code, 429)
        self.assertEqual(ctx.exception.headers["Retry-After"], "40")

    def test_window_slides(self):
        for _ in range(3):
            self.limiter.hit("k", self.limit)
        self.clock.now += 60
        self.limiter.hit("k", self.limit)  # the old hits have expired

    def test_keys_are_independent(self):
        for _ in range(3):
            self.limiter.hit("a", self.limit)
        self.limiter.hit("b", self.limit)

    def test_rejected_requests_do_not_extend_the_wait(self):
        for _ in range(3):
            self.limiter.hit("k", self.limit)
        for _ in range(5):
            with self.assertRaises(HTTPException):
                self.limiter.hit("k", self.limit)
        self.clock.now += 60
        self.limiter.hit("k", self.limit)

    def test_disabled_limiter_never_rejects(self):
        self.limiter.enabled = False
        for _ in range(10):
            self.limiter.hit("k", self.limit)

    def test_parse(self):
        self.assertEqual(RateLimit.parse(" 10/60 "), RateLimit(10, 60.0))
        for bad in ("10", "ten/60", "0/60", "5/0", "5/-1"):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                RateLimit.parse(bad)


class EndpointRateLimitTests(ApiTestCase):
    def _login(self, email="one@example.com", password=PASSWORD):
        return self.client.post("/auth/login", data={"username": email, "password": password})

    def test_login_is_limited_per_client(self):
        with mock.patch.object(rate_limit, "LOGIN_PER_CLIENT", RateLimit(3, 60)):
            for _ in range(3):
                self.assertStatus(self._login(password="wrong-password"), 401)
            blocked = self._login()  # even the right password is refused now
        self.assertStatus(blocked, 429)
        self.assertIn("Retry-After", blocked.headers)
        self.assertIn("try again", blocked.json()["detail"])

    def test_login_is_limited_per_email(self):
        with mock.patch.object(rate_limit, "LOGIN_PER_EMAIL", RateLimit(2, 900)):
            self._login(password="wrong-password")
            self._login(email="ONE@example.com", password="wrong-password")
            self.assertStatus(self._login(), 429)
            # Another account from the same client is unaffected.
            self.assertStatus(self._login(email="two@example.com"), 200)

    def test_default_login_limit(self):
        for _ in range(rate_limit.LOGIN_PER_CLIENT.count):
            self.assertStatus(self._login(password="wrong-password"), 401)
        self.assertStatus(self._login(), 429)

    def test_refresh_is_limited(self):
        token = create_refresh_token(subject="1")
        with mock.patch.object(rate_limit, "REFRESH_PER_CLIENT", RateLimit(2, 60)):
            for _ in range(2):
                self.assertStatus(self.client.post("/auth/refresh", json={"refresh_token": token}), 200)
            self.assertStatus(self.client.post("/auth/refresh", json={"refresh_token": token}), 429)

    def test_sign_up_is_limited(self):
        with mock.patch.object(rate_limit, "SIGNUP_PER_CLIENT", RateLimit(2, 3600)):
            for i in range(2):
                body = {"email": f"new{i}@example.com", "password": "s3cret-pass"}
                self.assertStatus(self.client.post("/users", json=body), 201)
            body = {"email": "new9@example.com", "password": "s3cret-pass"}
            self.assertStatus(self.client.post("/users", json=body), 429)

    def _patch_gemini(self):
        return mock.patch.object(
            meal_plans_controller._meal_plan_service,
            "_post_generate_content",
            return_value=gemini_response(DEFAULT_GROUPS),
        )

    def test_meal_plan_generation_is_limited_per_user(self):
        self.create_profile()
        with self._patch_gemini() as gemini, \
                mock.patch.object(rate_limit, "MEAL_PLAN_SHORT", RateLimit(2, 600)):
            for _ in range(2):
                self.assertStatus(self.client.post("/users/1/meal-plans/generate"), 200)

            blocked = self.client.post("/users/1/meal-plans/generate")
            self.assertStatus(blocked, 429)
            self.assertEqual(gemini.call_count, 2)  # Gemini wasn't called again

            # User 2 has their own allowance.
            self.login_as(2)
            self.create_profile(user_id=2)
            self.assertStatus(self.client.post("/users/2/meal-plans/generate"), 200)
            self.assertEqual(gemini.call_count, 3)

    def test_meal_plan_daily_limit(self):
        self.create_profile()
        with self._patch_gemini(), mock.patch.object(rate_limit, "MEAL_PLAN_DAILY", RateLimit(1, 86400)):
            self.assertStatus(self.client.post("/users/1/meal-plans/generate"), 200)
            self.assertStatus(self.client.post("/users/1/meal-plans/generate"), 429)

    def test_meal_plan_limit_needs_authentication_first(self):
        self.logout()
        self.assertStatus(self.client.post("/users/1/meal-plans/generate"), 401)


if __name__ == "__main__":
    unittest.main()
