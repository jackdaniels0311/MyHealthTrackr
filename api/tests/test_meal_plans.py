"""Meal plan tests. Gemini is never called: the HTTP layer is mocked."""

import support  # noqa: F401  (must come before app imports)

import io
import json
import unittest
from unittest import mock
from urllib import error

from app.controllers import meal_plans_controller
from app.services.gemini_meal_plans import (
    GeminiMealPlanConfig,
    GeminiMealPlanError,
    GeminiMealPlanService,
)
from support import ApiTestCase


def _meal(name, ingredient, meal_type="Lunch"):
    return {
        "meal_type": meal_type,
        "name": name,
        "calories": 550,
        "protein": 35,
        "carbs": 60,
        "fat": 15,
        "fibre": 8,
        "sugar": 6,
        "ingredients": [{"name": ingredient, "quantity": 120, "unit": "g"}],
        "match_reason": "Fits the target.",
    }


def gemini_response(meal_groups, summary="Balanced day."):
    """Wrap a model result the way the Gemini generateContent API does."""
    text = json.dumps({"summary": summary, "meal_groups": meal_groups})
    return {"candidates": [{"content": {"parts": [{"text": text}]}}]}


DEFAULT_GROUPS = [
    {"meal_type": "Lunch", "options": [_meal("Chicken rice bowl", "chicken breast")]},
]


class MealPlanTests(ApiTestCase):
    def setUp(self):
        super().setUp()
        service = GeminiMealPlanService(GeminiMealPlanConfig(api_key="test-key"))
        patcher = mock.patch.object(meal_plans_controller, "_meal_plan_service", service)
        patcher.start()
        self.addCleanup(patcher.stop)
        post = mock.patch.object(service, "_post_generate_content", return_value=gemini_response(DEFAULT_GROUPS))
        self.gemini = post.start()
        self.addCleanup(post.stop)

    def _generate(self, body=None, user_id=1):
        return self.client.post(f"/users/{user_id}/meal-plans/generate", json=body)

    def test_generate_returns_plan_with_targets(self):
        self.create_profile()
        response = self._generate()
        self.assertStatus(response, 200)
        plan = response.json()
        targets = self.client.get("/users/1/nutrition-targets").json()
        self.assertEqual(plan["targets"]["calories"], targets["recommended_calories_kcal"])
        self.assertEqual(plan["goal_type"], "Maintain Weight")
        self.assertEqual(plan["meal_groups"][0]["options"][0]["name"], "Chicken rice bowl")
        self.assertIn("estimates", plan["estimate_notice"])

        prompt = self.gemini.call_args.args[0]["contents"][0]["parts"][0]["text"]
        self.assertIn(str(int(targets["recommended_calories_kcal"])), prompt)

    def test_generate_saves_preferences_and_puts_them_in_the_prompt(self):
        self.create_profile()
        response = self._generate(
            {"dietary_preferences": "vegetarian", "meal_types": ["Lunch", " Lunch ", "Dinner"],
             "liked_cuisines": "Thai"}
        )
        self.assertStatus(response, 200)
        prompt = self.gemini.call_args.args[0]["contents"][0]["parts"][0]["text"]
        self.assertIn("vegetarian", prompt)
        self.assertIn("Thai", prompt)

        saved = self.client.get("/users/1/meal-plans/preferences").json()
        self.assertTrue(saved["has_saved_preferences"])
        self.assertEqual(saved["meal_types"], ["Lunch", "Dinner"])
        self.assertEqual(saved["liked_cuisines"], "Thai")

    def test_generate_needs_a_complete_profile(self):
        response = self._generate()
        self.assertStatus(response, 400)
        self.client.put("/users/profile", json={"height_cm": 170})
        self.assertStatus(self._generate(), 400)
        self.gemini.assert_not_called()

    def test_meals_containing_allergens_are_removed(self):
        self.create_profile(allergies="peanuts")
        self.gemini.return_value = gemini_response(
            [{"meal_type": "Lunch", "options": [
                _meal("Satay noodles", "peanut butter"),
                _meal("Chicken rice bowl", "chicken breast"),
            ]}]
        )
        plan = self._generate().json()
        self.assertEqual([o["name"] for o in plan["meal_groups"][0]["options"]], ["Chicken rice bowl"])

    def test_allergen_matching_ignores_plurals(self):
        self.create_profile()
        for allergy, ingredient in (
            ("egg allergy", "scrambled eggs"),
            ("prawns", "king prawn"),
            ("tomatoes", "tomato sauce"),
            ("berries", "mixed berry compote"),
        ):
            with self.subTest(allergy=allergy, ingredient=ingredient):
                self.gemini.return_value = gemini_response(
                    [{"meal_type": "Lunch", "options": [
                        _meal("Risky", ingredient), _meal("Safe", "chicken breast"),
                    ]}]
                )
                self.client.put("/users/profile", json={"allergies": allergy})
                plan = self._generate().json()
                self.assertEqual([o["name"] for o in plan["meal_groups"][0]["options"]], ["Safe"])

    def test_plan_with_only_unsafe_meals_is_an_error(self):
        self.create_profile()
        self.gemini.return_value = gemini_response(
            [{"meal_type": "Lunch", "options": [_meal("Shrimp stir fry", "shrimp")]}]
        )
        response = self._generate({"allergies": "shrimp"})
        self.assertStatus(response, 502)

    def test_unusable_gemini_output_is_a_bad_gateway(self):
        self.create_profile()
        for bad in (
            {},
            {"candidates": [{"content": {"parts": [{"text": ""}]}}]},
            {"candidates": [{"content": {"parts": [{"text": "not json"}]}}]},
            {"candidates": [{"content": {"parts": [{"text": json.dumps({"summary": "x"})}]}}]},
        ):
            with self.subTest(bad=bad):
                self.gemini.return_value = bad
                self.assertStatus(self._generate(), 502)

    def test_missing_api_key_is_service_unavailable(self):
        self.create_profile()
        unconfigured = GeminiMealPlanService(GeminiMealPlanConfig(api_key=None))
        with mock.patch.object(meal_plans_controller, "_meal_plan_service", unconfigured):
            response = self._generate()
        self.assertStatus(response, 503)
        self.assertIn("GEMINI_API_KEY", response.json()["detail"])

    def test_preferences_round_trip(self):
        empty = self.client.get("/users/1/meal-plans/preferences").json()
        self.assertFalse(empty["has_saved_preferences"])

        response = self.client.put(
            "/users/1/meal-plans/preferences",
            json={"goal_type": "Lose Weight", "allergies": "  ", "diet_targets": ["High protein", ""]},
        )
        self.assertStatus(response, 200)
        saved = response.json()
        self.assertTrue(saved["has_saved_preferences"])
        self.assertIsNone(saved["allergies"])
        self.assertEqual(saved["diet_targets"], ["High protein"])
        self.assertEqual(self.client.get("/users/1/meal-plans/preferences").json(), saved)

    def test_preference_validation(self):
        response = self.client.put("/users/1/meal-plans/preferences", json={"goal_type": "Bulk"})
        self.assertStatus(response, 422)

    def test_other_users_meal_plans_are_off_limits(self):
        self.assertStatus(self.client.get("/users/2/meal-plans/preferences"), 403)
        self.assertStatus(self.client.put("/users/2/meal-plans/preferences", json={}), 403)
        self.assertStatus(self._generate(user_id=2), 403)
        self.gemini.assert_not_called()


class GeminiHttpTests(unittest.TestCase):
    """The service's own HTTP handling, with urlopen mocked."""

    def setUp(self):
        self.service = GeminiMealPlanService(
            GeminiMealPlanConfig(api_key="test-key", model="test-model", api_base_url="https://gemini.test/v1")
        )

    def test_request_shape(self):
        response = mock.MagicMock()
        response.__enter__.return_value.read.return_value = b'{"ok": true}'
        with mock.patch("app.services.gemini_meal_plans.request.urlopen", return_value=response) as urlopen:
            self.assertEqual(self.service._post_generate_content({"contents": []}), {"ok": True})
        req = urlopen.call_args.args[0]
        self.assertEqual(req.full_url, "https://gemini.test/v1/models/test-model:generateContent")
        self.assertEqual(req.get_header("X-goog-api-key"), "test-key")

    def test_http_error_message_is_passed_on(self):
        http_error = error.HTTPError(
            "https://gemini.test", 429, "Too Many Requests", {},
            io.BytesIO(b'{"error": {"message": "Quota exceeded"}}'),
        )
        with mock.patch("app.services.gemini_meal_plans.request.urlopen", side_effect=http_error):
            with self.assertRaisesRegex(GeminiMealPlanError, "Quota exceeded"):
                self.service._post_generate_content({})

    def test_network_failure(self):
        with mock.patch(
            "app.services.gemini_meal_plans.request.urlopen", side_effect=error.URLError("offline")
        ):
            with self.assertRaisesRegex(GeminiMealPlanError, "could not be reached"):
                self.service._post_generate_content({})


if __name__ == "__main__":
    unittest.main()
