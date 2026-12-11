import support  # noqa: F401  (must come before app imports)

import base64
import unittest
from datetime import date

from sqlalchemy import func, select

from app.database.session import Base
from app.models import User
from support import ApiTestCase


class AccountDataTests(ApiTestCase):
    def _fill(self, user_id: int) -> None:
        """Give a user a little of every kind of data through the API."""
        self.login_as(user_id)
        self.create_profile(user_id)
        food_log = self.create_food_log(user_id=user_id)
        meal_log = self.create_meal_log(food_log["food_log_id"], user_id=user_id)
        self.create_meal_item(meal_log["meal_log_id"], user_id=user_id, meal_name=f"Oats {user_id}")
        self.assertStatus(
            self.client.post(f"/users/{user_id}/weight-entries", json={"weight_kg": 79.5}), 201
        )
        self.assertStatus(
            self.client.post(
                f"/users/{user_id}/water-entries",
                json={"amount_ml": 250, "log_day": date.today().isoformat()},
            ),
            201,
        )
        self.assertStatus(
            self.client.post(
                f"/users/{user_id}/saved-meals",
                json={
                    "name": "Usual breakfast",
                    "meal_type": "breakfast",
                    "items": [{"meal_name": "Toast", "quantity": 1, "calories": 120}],
                },
            ),
            201,
        )
        png = b"\x89PNG\r\n\x1a\n" + b"0" * 16
        self.assertStatus(
            self.client.put(
                "/users/me/avatar", json={"image_base64": base64.b64encode(png).decode()}
            ),
            200,
        )

    def _row_counts(self) -> dict[str, int]:
        with self.db() as db:
            return {
                table.name: db.scalar(select(func.count()).select_from(table))
                for table in Base.metadata.sorted_tables
            }

    def test_export_contains_only_my_data(self):
        self._fill(2)
        self._fill(1)

        response = self.client.get("/users/me/export")
        self.assertStatus(response, 200)
        body = response.json()

        self.assertEqual(body["format"], "myhealthtrackr-export")
        self.assertEqual(body["account"]["email"], "one@example.com")
        data = body["data"]
        self.assertEqual(len(data["health_profiles"]), 1)
        self.assertIn(79.5, [entry["weight_kg"] for entry in data["weight_entries"]])
        self.assertEqual(len(data["water_entries"]), 1)
        self.assertEqual(len(data["saved_meals"]), 1)
        self.assertEqual(len(data["saved_meal_items"]), 1)
        # Meal items are two steps away from the user (via meal and food logs).
        self.assertEqual([item["meal_name"] for item in data["meal_items"]], ["Oats 1"])
        self.assertTrue(data["user_avatars"][0]["image"])
        for rows in data.values():
            for row in rows:
                if "user_id" in row:
                    self.assertEqual(row["user_id"], 1)

    def test_export_with_no_data(self):
        body = self.client.get("/users/me/export").json()
        self.assertEqual(body["data"]["food_logs"], [])
        self.assertEqual(body["account"]["id"], 1)

    def test_export_needs_sign_in(self):
        self.logout()
        self.assertStatus(self.client.get("/users/me/export"), 401)

    def test_delete_me_removes_everything_and_leaves_others(self):
        self._fill(2)
        before_other = self._row_counts()
        self._fill(1)

        self.assertStatus(self.client.delete("/users/me"), 204)

        with self.db() as db:
            self.assertIsNone(db.get(User, 1))
            self.assertIsNotNone(db.get(User, 2))
        after = self._row_counts()
        # Only user 1 and their rows are gone: every table is back to what
        # user 2 alone had.
        expected = dict(before_other)
        expected["User"] = 1
        self.assertEqual(after, expected)
        self.assertStatus(self.client.get("/users/me"), 401)

    def test_delete_me_needs_sign_in(self):
        self.logout()
        self.assertStatus(self.client.delete("/users/me"), 401)

    def test_signing_up_again_after_deleting_starts_fresh(self):
        self._fill(1)
        self.assertStatus(self.client.delete("/users/me"), 204)

        token = self.firebase.add("new-token", "uid-new", "one@example.com")
        self.logout()
        response = self.client.post("/auth/firebase", json={"id_token": token})
        self.assertStatus(response, 200)
        self.client.headers["Authorization"] = f"Bearer {response.json()['access_token']}"
        body = self.client.get("/users/me/export").json()
        self.assertEqual(body["data"]["food_logs"], [])
        self.assertEqual(body["data"]["weight_entries"], [])


if __name__ == "__main__":
    unittest.main()
