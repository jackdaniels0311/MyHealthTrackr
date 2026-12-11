import support  # noqa: F401  (must come before app imports)

import unittest
from unittest import mock

from sqlalchemy import select

from app.controllers import foods_controller
from app.models import UserFoodItem
from app.schemas import FoodSearchResult
from app.services.open_food_facts import OpenFoodFactsError
from support import ApiTestCase


class FoodLogTests(ApiTestCase):
    def test_one_food_log_per_day(self):
        first = self.create_food_log("2026-12-09T08:00:00")
        again = self.create_food_log("2026-12-09T19:30:00")
        self.assertEqual(first["food_log_id"], again["food_log_id"])
        other_day = self.create_food_log("2026-12-10T08:00:00")
        self.assertNotEqual(other_day["food_log_id"], first["food_log_id"])

        self.assertEqual(len(self.client.get("/users/1/food-logs").json()), 2)
        filtered = self.client.get("/users/1/food-logs", params={"log_day": "2026-12-10"}).json()
        self.assertEqual([f["food_log_id"] for f in filtered], [other_day["food_log_id"]])

    def test_goal_fields_update_only_when_sent(self):
        created = self.client.post(
            "/users/1/food-logs",
            json={"log_date": "2026-12-09T08:00:00", "goal_weight": 70, "goal_date": "2027-06-01"},
        ).json()
        self.assertEqual(created["goal_weight"], 70)
        again = self.client.post("/users/1/food-logs", json={"log_date": "2026-12-09T09:00:00"}).json()
        self.assertEqual(again["goal_weight"], 70)
        self.assertEqual(again["goal_date"], "2027-06-01")

    def test_get_update_delete(self):
        log = self.create_food_log()
        log_id = log["food_log_id"]
        self.assertStatus(self.client.get(f"/users/1/food-logs/{log_id}"), 200)

        updated = self.client.put(f"/users/1/food-logs/{log_id}", json={"goal_weight": 65})
        self.assertStatus(updated, 200)
        self.assertEqual(updated.json()["goal_weight"], 65)

        moved = self.client.put(f"/users/1/food-logs/{log_id}", json={"log_date": "2026-12-11T08:00:00"})
        self.assertStatus(moved, 200)
        self.assertEqual(
            len(self.client.get("/users/1/food-logs", params={"log_day": "2026-12-11"}).json()), 1
        )

        self.assertStatus(self.client.delete(f"/users/1/food-logs/{log_id}"), 204)
        self.assertStatus(self.client.get(f"/users/1/food-logs/{log_id}"), 404)

    def test_moving_onto_a_day_that_already_has_a_log_is_a_conflict(self):
        self.create_food_log("2026-12-09T08:00:00")
        other = self.create_food_log("2026-12-10T08:00:00")
        response = self.client.put(
            f"/users/1/food-logs/{other['food_log_id']}", json={"log_date": "2026-12-09T12:00:00"}
        )
        self.assertStatus(response, 409)

    def test_deleting_a_food_log_removes_its_meals(self):
        log = self.create_food_log()
        meal = self.create_meal_log(log["food_log_id"])
        self.create_meal_item(meal["meal_log_id"])
        self.client.delete(f"/users/1/food-logs/{log['food_log_id']}")
        self.assertEqual(self.client.get("/users/1/meal-logs").json(), [])
        self.assertEqual(self.client.get("/users/1/meal-items").json(), [])

    def test_other_users_logs_are_off_limits(self):
        self.login_as(2)
        log_id = self.create_food_log(user_id=2)["food_log_id"]
        self.login_as(1)
        self.assertStatus(self.client.get("/users/2/food-logs"), 403)
        self.assertStatus(self.client.get(f"/users/1/food-logs/{log_id}"), 404)
        self.assertStatus(self.client.put(f"/users/1/food-logs/{log_id}", json={"goal_weight": 1}), 404)
        self.assertStatus(self.client.delete(f"/users/1/food-logs/{log_id}"), 404)


class MealLogTests(ApiTestCase):
    def test_crud(self):
        log = self.create_food_log()
        meal = self.create_meal_log(log["food_log_id"], "Lunch")
        meal_id = meal["meal_log_id"]

        listed = self.client.get("/users/1/meal-logs", params={"food_log_id": log["food_log_id"]}).json()
        self.assertEqual([m["meal_log_id"] for m in listed], [meal_id])
        self.assertStatus(self.client.get(f"/users/1/meal-logs/{meal_id}"), 200)

        updated = self.client.put(f"/users/1/meal-logs/{meal_id}", json={"meal_type": "Dinner"})
        self.assertStatus(updated, 200)
        self.assertEqual(updated.json()["meal_type"], "Dinner")

        self.assertStatus(self.client.delete(f"/users/1/meal-logs/{meal_id}"), 204)
        self.assertStatus(self.client.get(f"/users/1/meal-logs/{meal_id}"), 404)

    def test_changing_meal_type_moves_recent_food_history(self):
        log = self.create_food_log()
        meal = self.create_meal_log(log["food_log_id"], "Lunch")
        self.create_meal_item(meal["meal_log_id"], meal_name="Soup")
        self.client.put(f"/users/1/meal-logs/{meal['meal_log_id']}", json={"meal_type": "Dinner"})
        with self.db() as db:
            types = db.execute(
                select(UserFoodItem.meal_type).where(UserFoodItem.user_id == 1)
            ).scalars().all()
        self.assertEqual([t.lower() for t in types], ["dinner"])

    def test_cannot_attach_meal_to_another_users_food_log(self):
        self.login_as(2)
        other_log_id = self.create_food_log(user_id=2)["food_log_id"]
        self.login_as(1)
        response = self.client.post(
            "/users/1/meal-logs", json={"food_log_id": other_log_id, "meal_type": "Lunch"}
        )
        self.assertStatus(response, 404)

        mine = self.create_meal_log(self.create_food_log()["food_log_id"])
        response = self.client.put(
            f"/users/1/meal-logs/{mine['meal_log_id']}", json={"food_log_id": other_log_id}
        )
        self.assertStatus(response, 404)

    def test_other_users_meal_logs_are_off_limits(self):
        self.login_as(2)
        meal_id = self.create_meal_log(self.create_food_log(user_id=2)["food_log_id"], user_id=2)["meal_log_id"]
        self.login_as(1)
        self.assertStatus(self.client.get("/users/2/meal-logs"), 403)
        self.assertEqual(self.client.get("/users/1/meal-logs").json(), [])
        self.assertStatus(self.client.get(f"/users/1/meal-logs/{meal_id}"), 404)
        self.assertStatus(self.client.put(f"/users/1/meal-logs/{meal_id}", json={"meal_type": "X"}), 404)
        self.assertStatus(self.client.delete(f"/users/1/meal-logs/{meal_id}"), 404)


class MealItemTests(ApiTestCase):
    def setUp(self):
        super().setUp()
        self.food_log = self.create_food_log()
        self.meal_log = self.create_meal_log(self.food_log["food_log_id"], "Breakfast")

    def test_crud_and_food_history(self):
        item = self.create_meal_item(
            self.meal_log["meal_log_id"], meal_name="Oats", serving_size=40, quantity=1.5, calories=150
        )
        item_id = item["meal_item_id"]
        listed = self.client.get(
            "/users/1/meal-items", params={"meal_log_id": self.meal_log["meal_log_id"]}
        ).json()
        self.assertEqual([i["meal_item_id"] for i in listed], [item_id])
        self.assertStatus(self.client.get(f"/users/1/meal-items/{item_id}"), 200)

        with self.db() as db:
            history = db.execute(select(UserFoodItem).where(UserFoodItem.user_id == 1)).scalars().all()
            self.assertEqual([h.meal_name for h in history], ["Oats"])

        updated = self.client.put(f"/users/1/meal-items/{item_id}", json={"meal_name": "Granola", "calories": 200})
        self.assertStatus(updated, 200)
        self.assertEqual(updated.json()["calories"], 200)
        self.assertEqual(updated.json()["serving_size"], 40)
        with self.db() as db:
            names = db.execute(select(UserFoodItem.meal_name).where(UserFoodItem.user_id == 1)).scalars().all()
            self.assertEqual(names, ["Granola"])

        self.assertStatus(self.client.delete(f"/users/1/meal-items/{item_id}"), 204)
        self.assertStatus(self.client.get(f"/users/1/meal-items/{item_id}"), 404)
        with self.db() as db:
            self.assertEqual(db.execute(select(UserFoodItem)).all(), [])

    def test_swapped_serving_size_and_quantity_are_corrected(self):
        item = self.create_meal_item(self.meal_log["meal_log_id"], serving_size=2, quantity=150)
        self.assertEqual(item["serving_size"], 150)
        self.assertEqual(item["quantity"], 2)

    def test_validation(self):
        for change in ({"meal_name": ""}, {"calories": -5}, {"serving_size": 100001}):
            with self.subTest(change=change):
                body = {"meal_log_id": self.meal_log["meal_log_id"], "meal_name": "Egg", **change}
                self.assertStatus(self.client.post("/users/1/meal-items", json=body), 422)

    def test_other_users_meal_items_are_off_limits(self):
        self.login_as(2)
        other_meal = self.create_meal_log(self.create_food_log(user_id=2)["food_log_id"], user_id=2)
        other_item = self.create_meal_item(other_meal["meal_log_id"], user_id=2)
        self.login_as(1)

        # Can't add to, read, move into, edit or delete another user's meal.
        response = self.client.post(
            "/users/1/meal-items", json={"meal_log_id": other_meal["meal_log_id"], "meal_name": "Egg"}
        )
        self.assertStatus(response, 404)
        item_id = other_item["meal_item_id"]
        self.assertStatus(self.client.get("/users/2/meal-items"), 403)
        self.assertEqual(self.client.get("/users/1/meal-items").json(), [])
        self.assertStatus(self.client.get(f"/users/1/meal-items/{item_id}"), 404)
        self.assertStatus(self.client.put(f"/users/1/meal-items/{item_id}", json={"calories": 1}), 404)
        self.assertStatus(self.client.delete(f"/users/1/meal-items/{item_id}"), 404)

        mine = self.create_meal_item(self.meal_log["meal_log_id"])
        response = self.client.put(
            f"/users/1/meal-items/{mine['meal_item_id']}", json={"meal_log_id": other_meal["meal_log_id"]}
        )
        self.assertStatus(response, 404)


def _result(name, source="open_food_facts"):
    return FoodSearchResult(source=source, source_id=name, barcode="12345678", name=name)


class FoodSearchTests(ApiTestCase):
    def setUp(self):
        super().setUp()
        patcher = mock.patch.object(foods_controller, "OpenFoodFactsService")
        self.off = patcher.start().return_value
        self.addCleanup(patcher.stop)
        generic_patcher = mock.patch.object(foods_controller, "GenericFoodService")
        self.generic = generic_patcher.start().return_value
        self.generic.search.return_value = []
        self.addCleanup(generic_patcher.stop)

    def test_barcode_lookup(self):
        self.off.lookup_product.return_value = _result("Beans")
        response = self.client.get("/foods/barcode/5000-1234-5678")
        self.assertStatus(response, 200)
        self.assertEqual(response.json()["name"], "Beans")
        self.off.lookup_product.assert_called_once_with("500012345678")

    def test_barcode_errors(self):
        self.assertStatus(self.client.get("/foods/barcode/123"), 422)

        self.off.lookup_product.side_effect = LookupError("No product")
        self.assertStatus(self.client.get("/foods/barcode/12345678"), 404)

        self.off.lookup_product.side_effect = OpenFoodFactsError("down")
        self.assertStatus(self.client.get("/foods/barcode/12345678"), 502)

    def test_search(self):
        self.off.search_products.return_value = [_result("Apple")]
        response = self.client.get("/foods/search", params={"q": " apple ", "page_size": 5})
        self.assertStatus(response, 200)
        self.assertEqual([r["name"] for r in response.json()], ["Apple"])
        self.off.search_products.assert_called_once_with("apple", page_size=5)

    def test_search_validation_and_upstream_failure(self):
        self.assertStatus(self.client.get("/foods/search", params={"q": "a"}), 422)
        self.assertStatus(self.client.get("/foods/search", params={"q": "  a  "}), 422)
        self.assertStatus(self.client.get("/foods/search", params={"q": "apple", "page_size": 21}), 422)

        self.off.search_products.side_effect = OpenFoodFactsError("rate limited")
        response = self.client.get("/foods/search", params={"q": "apple"})
        self.assertStatus(response, 503)
        self.assertIn("isn't available", response.json()["detail"])

    def test_my_search_puts_history_first_and_dedupes(self):
        meal = self.create_meal_log(self.create_food_log()["food_log_id"])
        self.create_meal_item(meal["meal_log_id"], meal_name="Apple pie")
        self.off.search_products.return_value = [_result("apple pie"), _result("Apple juice")]

        response = self.client.get("/users/me/foods/search", params={"q": "apple"})
        self.assertStatus(response, 200)
        results = response.json()
        self.assertEqual([r["name"] for r in results], ["Apple pie", "Apple juice"])
        self.assertEqual(results[0]["source"], "user_history")

    def test_my_search_with_short_query_only_uses_history(self):
        meal = self.create_meal_log(self.create_food_log()["food_log_id"])
        self.create_meal_item(meal["meal_log_id"], meal_name="Toast")
        results = self.client.get("/users/me/foods/search").json()
        self.assertEqual([r["name"] for r in results], ["Toast"])
        self.off.search_products.assert_not_called()

    def test_my_search_says_when_upstream_is_down(self):
        self.off.search_products.side_effect = OpenFoodFactsError("down")
        response = self.client.get("/users/me/foods/search", params={"q": "apple"})
        self.assertStatus(response, 503)

    def test_my_search_keeps_history_when_upstream_is_down(self):
        meal = self.create_meal_log(self.create_food_log()["food_log_id"])
        self.create_meal_item(meal["meal_log_id"], meal_name="Apple pie")
        self.off.search_products.side_effect = OpenFoodFactsError("down")
        response = self.client.get("/users/me/foods/search", params={"q": "apple"})
        self.assertStatus(response, 200)
        self.assertEqual([r["name"] for r in response.json()], ["Apple pie"])

    def test_search_puts_generic_foods_before_products(self):
        self.generic.search.return_value = [_result("Bananas, flesh only", source="uk_generic")]
        self.off.search_products.return_value = [_result("Banana chips"), _result("bananas, flesh only")]

        response = self.client.get("/foods/search", params={"q": "banana"})

        self.assertStatus(response, 200)
        self.assertEqual(
            [(r["name"], r["source"]) for r in response.json()],
            [("Bananas, flesh only", "uk_generic"), ("Banana chips", "open_food_facts")],
        )
        self.assertEqual(
            self.generic.search.call_args_list,
            [
                mock.call("banana", limit=3, close_matches_only=True),
                mock.call("banana", limit=3),
            ],
        )

    def test_loose_generic_matches_come_after_products(self):
        def generic_search(query, limit, close_matches_only=False):
            close = [_result("Bananas, flesh only", source="uk_generic")]
            loose = [_result("Banana split, homemade", source="uk_generic")]
            return close if close_matches_only else close + loose

        self.generic.search.side_effect = generic_search
        self.off.search_products.return_value = [_result("Organic bananas")]

        names = [r["name"] for r in self.client.get("/foods/search", params={"q": "banana"}).json()]

        self.assertEqual(names, ["Bananas, flesh only", "Organic bananas", "Banana split, homemade"])

    def test_my_search_order_is_history_generic_then_products(self):
        meal = self.create_meal_log(self.create_food_log()["food_log_id"])
        self.create_meal_item(meal["meal_log_id"], meal_name="Banana bread")
        self.generic.search.return_value = [_result("Bananas, flesh only", source="uk_generic")]
        self.off.search_products.return_value = [_result("Banana chips")]

        results = self.client.get("/users/me/foods/search", params={"q": "banana"}).json()

        self.assertEqual(
            [r["source"] for r in results], ["user_history", "uk_generic", "open_food_facts"]
        )

    def test_generic_foods_still_show_when_upstream_is_down(self):
        self.generic.search.return_value = [_result("Bananas, flesh only", source="uk_generic")]
        self.off.search_products.side_effect = OpenFoodFactsError("down")

        response = self.client.get("/foods/search", params={"q": "banana"})

        self.assertStatus(response, 200)
        self.assertEqual([r["name"] for r in response.json()], ["Bananas, flesh only"])

    def test_chain_searches_drop_spin_off_products(self):
        self.off.search_products.return_value = [
            _result("walkers kfc crisps"),
            FoodSearchResult(source_id="2", barcode="2", name="KFC Gravy", brand="KFC"),
        ]
        names = [r["name"] for r in self.client.get("/foods/search", params={"q": "kfc"}).json()]
        self.assertEqual(names, ["KFC Gravy"])

    def test_restaurant_chain_lookup(self):
        response = self.client.get("/foods/restaurant-chain", params={"q": "maccies big mac"})
        self.assertStatus(response, 200)
        chain = response.json()["chain"]
        self.assertEqual(chain["name"], "McDonald's")
        self.assertTrue(chain["nutrition_url"].startswith("https://"))
        response = self.client.get("/foods/restaurant-chain", params={"q": "banana"})
        self.assertEqual(response.json(), {"chain": None})

    def test_my_search_only_sees_my_history(self):
        self.login_as(2)
        meal = self.create_meal_log(self.create_food_log(user_id=2)["food_log_id"], user_id=2)
        self.create_meal_item(meal["meal_log_id"], user_id=2, meal_name="Secret snack")
        self.login_as(1)
        self.off.search_products.return_value = []
        self.assertEqual(self.client.get("/users/me/foods/search", params={"q": "secret"}).json(), [])

    def test_my_search_needs_a_token(self):
        self.logout()
        self.assertStatus(self.client.get("/users/me/foods/search", params={"q": "apple"}), 401)


if __name__ == "__main__":
    unittest.main()
