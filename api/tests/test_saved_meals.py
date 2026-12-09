import support  # noqa: F401  (must come before app imports)

import unittest

from support import ApiTestCase

MEAL = {
    "name": " Usual breakfast ",
    "meal_type": "breakfast",
    "items": [
        {"meal_name": "Oats", "serving_size": 40, "quantity": 1, "calories": 150, "protein": 5},
        {"meal_name": " Banana ", "quantity": 1, "calories": 90},
    ],
}


class SavedMealTests(ApiTestCase):
    def _create(self, user_id=1, **changes):
        response = self.client.post(f"/users/{user_id}/saved-meals", json={**MEAL, **changes})
        self.assertStatus(response, 201)
        return response.json()

    def test_create_normalises_name_type_and_items(self):
        meal = self._create()
        self.assertEqual(meal["name"], "Usual breakfast")
        self.assertEqual(meal["meal_type"], "Breakfast")
        self.assertEqual([i["meal_name"] for i in meal["items"]], ["Oats", "Banana"])

    def test_snack_is_stored_as_snacks(self):
        self.assertEqual(self._create(meal_type="Snack")["meal_type"], "Snacks")

    def test_invalid_meal_type_and_empty_items(self):
        self.assertStatus(self.client.post("/users/1/saved-meals", json={**MEAL, "meal_type": "Brunch"}), 400)
        self.assertStatus(self.client.post("/users/1/saved-meals", json={**MEAL, "meal_type": "  "}), 400)
        self.assertStatus(self.client.post("/users/1/saved-meals", json={**MEAL, "items": []}), 422)

    def test_list_filters_by_meal_type(self):
        breakfast = self._create()
        dinner = self._create(name="Curry", meal_type="Dinner")
        all_ids = [m["saved_meal_id"] for m in self.client.get("/users/1/saved-meals").json()]
        self.assertCountEqual(all_ids, [breakfast["saved_meal_id"], dinner["saved_meal_id"]])

        only_dinner = self.client.get("/users/1/saved-meals", params={"meal_type": "dinner"}).json()
        self.assertEqual([m["saved_meal_id"] for m in only_dinner], [dinner["saved_meal_id"]])
        self.assertStatus(self.client.get("/users/1/saved-meals", params={"meal_type": "brunch"}), 400)

    def test_get_update_delete(self):
        meal_id = self._create()["saved_meal_id"]
        self.assertStatus(self.client.get(f"/users/1/saved-meals/{meal_id}"), 200)

        renamed = self.client.put(f"/users/1/saved-meals/{meal_id}", json={"name": "Weekday breakfast"})
        self.assertStatus(renamed, 200)
        self.assertEqual(renamed.json()["name"], "Weekday breakfast")
        self.assertEqual(len(renamed.json()["items"]), 2)

        replaced = self.client.put(
            f"/users/1/saved-meals/{meal_id}",
            json={"meal_type": "lunch", "items": [{"meal_name": "Toast", "calories": 120}]},
        )
        self.assertEqual(replaced.json()["meal_type"], "Lunch")
        self.assertEqual([i["meal_name"] for i in replaced.json()["items"]], ["Toast"])

        self.assertStatus(self.client.delete(f"/users/1/saved-meals/{meal_id}"), 204)
        self.assertStatus(self.client.get(f"/users/1/saved-meals/{meal_id}"), 404)

    def test_logging_a_saved_meal_adds_grouped_items_to_the_diary(self):
        meal = self._create()
        response = self.client.post(
            f"/users/1/saved-meals/{meal['saved_meal_id']}/log",
            json={"meal_type": "Breakfast", "log_date": "2026-12-09T08:00:00"},
        )
        self.assertStatus(response, 201)
        result = response.json()
        self.assertEqual(result["items_created"], 2)

        items = self.client.get("/users/1/meal-items", params={"meal_log_id": result["meal_log_id"]}).json()
        self.assertEqual([i["meal_name"] for i in items], ["Oats", "Banana"])
        self.assertEqual({i["meal_group_name"] for i in items}, {"Usual breakfast"})
        self.assertEqual(len({i["meal_group_id"] for i in items}), 1)

        # Logging it again lands in the same day and meal but as a new group.
        again = self.client.post(
            f"/users/1/saved-meals/{meal['saved_meal_id']}/log",
            json={"meal_type": "breakfast", "log_date": "2026-12-09T09:00:00"},
        ).json()
        self.assertEqual(again["meal_log_id"], result["meal_log_id"])
        items = self.client.get("/users/1/meal-items", params={"meal_log_id": result["meal_log_id"]}).json()
        self.assertEqual(len({i["meal_group_id"] for i in items}), 2)

    def test_logging_with_edited_items(self):
        meal = self._create()
        result = self.client.post(
            f"/users/1/saved-meals/{meal['saved_meal_id']}/log",
            json={
                "meal_type": "Lunch",
                "log_date": "2026-12-09T12:00:00",
                "items": [{"meal_name": "Oats", "quantity": 2, "calories": 300}],
            },
        ).json()
        self.assertEqual(result["items_created"], 1)
        items = self.client.get("/users/1/meal-items", params={"meal_log_id": result["meal_log_id"]}).json()
        self.assertEqual([(i["meal_name"], i["calories"]) for i in items], [("Oats", 300)])

    def test_other_users_saved_meals_are_off_limits(self):
        self.login_as(2)
        meal_id = self._create(user_id=2)["saved_meal_id"]
        self.login_as(1)
        self.assertStatus(self.client.get("/users/2/saved-meals"), 403)
        self.assertStatus(self.client.post("/users/2/saved-meals", json=MEAL), 403)
        self.assertEqual(self.client.get("/users/1/saved-meals").json(), [])
        self.assertStatus(self.client.get(f"/users/1/saved-meals/{meal_id}"), 404)
        self.assertStatus(self.client.put(f"/users/1/saved-meals/{meal_id}", json={"name": "Mine"}), 404)
        self.assertStatus(self.client.delete(f"/users/1/saved-meals/{meal_id}"), 404)
        response = self.client.post(
            f"/users/1/saved-meals/{meal_id}/log",
            json={"meal_type": "Lunch", "log_date": "2026-12-09T12:00:00"},
        )
        self.assertStatus(response, 404)


if __name__ == "__main__":
    unittest.main()
