import support  # noqa: F401  (must come before app imports)

import unittest

from app.models import UserAppearance
from support import ApiTestCase


class AppearanceTests(ApiTestCase):
    def test_nothing_saved_returns_empty_fields(self):
        response = self.client.get("/users/me/appearance")
        self.assertStatus(response, 200)
        self.assertEqual(
            response.json(),
            {"theme_mode": None, "accent": None, "updated_at": None},
        )

    def test_save_and_read_back(self):
        response = self.client.put(
            "/users/me/appearance", json={"theme_mode": "light", "accent": "teal"}
        )
        self.assertStatus(response, 200)
        body = response.json()
        self.assertEqual((body["theme_mode"], body["accent"]), ("light", "teal"))
        self.assertIsNotNone(body["updated_at"])

        body = self.client.get("/users/me/appearance").json()
        self.assertEqual((body["theme_mode"], body["accent"]), ("light", "teal"))

    def test_save_again_replaces_the_look(self):
        self.client.put("/users/me/appearance", json={"theme_mode": "light", "accent": "teal"})
        self.client.put("/users/me/appearance", json={"theme_mode": "dark", "accent": "orange"})
        body = self.client.get("/users/me/appearance").json()
        self.assertEqual((body["theme_mode"], body["accent"]), ("dark", "orange"))
        with self.db() as db:
            self.assertEqual(db.query(UserAppearance).count(), 1)

    def test_rejects_bad_requests(self):
        cases = [
            {},
            {"theme_mode": "dark"},
            {"accent": "orange"},
            {"theme_mode": "sepia", "accent": "orange"},
            {"theme_mode": "dark", "accent": "Not Valid!"},
            {"theme_mode": "dark", "accent": ""},
        ]
        for body in cases:
            with self.subTest(body=body):
                self.assertStatus(self.client.put("/users/me/appearance", json=body), 422)

    def test_needs_sign_in(self):
        self.logout()
        self.assertStatus(self.client.get("/users/me/appearance"), 401)


if __name__ == "__main__":
    unittest.main()
