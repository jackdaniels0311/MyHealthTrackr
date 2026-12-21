"""Every endpoint is checked for authentication and user scoping.

The route list comes from the app itself, so a new endpoint fails these tests
until it is added to PUBLIC_ROUTES or USER_SCOPED_REQUESTS below.
"""

import support  # noqa: F401  (must come before app imports)

import unittest

from fastapi.routing import APIRoute

from support import ApiTestCase, app

# Endpoints that need no token.
PUBLIC_ROUTES = {
    ("GET", "/"),
    ("GET", "/health"),
    ("POST", "/auth/firebase"),
    ("POST", "/auth/refresh"),
    ("GET", "/foods/barcode/{barcode}"),
    ("GET", "/foods/search"),
    ("GET", "/foods/restaurant-chain"),
}

# Endpoints that act on the current user without a user id in the path.
CURRENT_USER_ROUTES = {
    ("GET", "/users/me"),
    ("PUT", "/users/me"),
    ("GET", "/users/profile"),
    ("PUT", "/users/profile"),
    ("GET", "/users/me/nutrition-targets"),
    ("GET", "/users/me/foods/search"),
    ("PUT", "/users/me/foods/barcode/{barcode}"),
    ("POST", "/users/me/foods/label-scan"),
    ("GET", "/users/me/avatar"),
    ("PUT", "/users/me/avatar"),
    ("DELETE", "/users/me/avatar"),
    ("GET", "/users/me/appearance"),
    ("PUT", "/users/me/appearance"),
    ("GET", "/users/me/export"),
    ("DELETE", "/users/me"),
}

LOG_DATE = "2026-12-09T08:00:00"
ITEM = {"meal_name": "Egg", "calories": 80}

# A valid request for every /users/{user_id}/... endpoint, so the only reason
# it can fail when aimed at another user is the scope check.
USER_SCOPED_REQUESTS = {
    ("GET", "/users/{user_id}"): None,
    ("PUT", "/users/{user_id}"): {"name": "Hacked"},
    ("DELETE", "/users/{user_id}"): None,
    ("GET", "/users/{user_id}/health-profiles"): None,
    ("POST", "/users/{user_id}/health-profiles"): {"height_cm": 170},
    ("GET", "/users/{user_id}/health-profiles/{profile_id}"): None,
    ("PUT", "/users/{user_id}/health-profiles/{profile_id}"): {"height_cm": 170},
    ("DELETE", "/users/{user_id}/health-profiles/{profile_id}"): None,
    ("GET", "/users/{user_id}/goals"): None,
    ("POST", "/users/{user_id}/goals"): {"goal_type": "Lose Weight", "goal_start_weight": 80, "weekly_goal": -0.5},
    ("GET", "/users/{user_id}/goals/{goal_id}"): None,
    ("PUT", "/users/{user_id}/goals/{goal_id}"): {"goal_weight": 70},
    ("DELETE", "/users/{user_id}/goals/{goal_id}"): None,
    ("GET", "/users/{user_id}/nutrition-targets"): None,
    ("GET", "/users/{user_id}/food-logs"): None,
    ("POST", "/users/{user_id}/food-logs"): {"log_date": LOG_DATE},
    ("GET", "/users/{user_id}/food-logs/{food_log_id}"): None,
    ("PUT", "/users/{user_id}/food-logs/{food_log_id}"): {"goal_weight": 70},
    ("DELETE", "/users/{user_id}/food-logs/{food_log_id}"): None,
    ("GET", "/users/{user_id}/meal-logs"): None,
    ("POST", "/users/{user_id}/meal-logs"): {"food_log_id": 1, "meal_type": "Lunch"},
    ("GET", "/users/{user_id}/meal-logs/{meal_log_id}"): None,
    ("PUT", "/users/{user_id}/meal-logs/{meal_log_id}"): {"meal_type": "Dinner"},
    ("DELETE", "/users/{user_id}/meal-logs/{meal_log_id}"): None,
    ("GET", "/users/{user_id}/meal-items"): None,
    ("POST", "/users/{user_id}/meal-items"): {"meal_log_id": 1, **ITEM},
    ("GET", "/users/{user_id}/meal-items/{meal_item_id}"): None,
    ("PUT", "/users/{user_id}/meal-items/{meal_item_id}"): {"calories": 1},
    ("DELETE", "/users/{user_id}/meal-items/{meal_item_id}"): None,
    ("GET", "/users/{user_id}/meal-plans/preferences"): None,
    ("PUT", "/users/{user_id}/meal-plans/preferences"): {},
    ("POST", "/users/{user_id}/meal-plans/generate"): None,
    ("POST", "/users/{user_id}/meal-estimates"): {"text": "Two eggs on toast"},
    ("POST", "/users/{user_id}/meal-estimates/log"): {
        "log_date": LOG_DATE,
        "meal_type": "Lunch",
        "items": [{"name": "Eggs", "amount": 120, "calories": 235}],
    },
    ("GET", "/users/{user_id}/saved-meals"): None,
    ("POST", "/users/{user_id}/saved-meals"): {"name": "M", "meal_type": "Lunch", "items": [ITEM]},
    ("GET", "/users/{user_id}/saved-meals/{saved_meal_id}"): None,
    ("PUT", "/users/{user_id}/saved-meals/{saved_meal_id}"): {"name": "Mine now"},
    ("DELETE", "/users/{user_id}/saved-meals/{saved_meal_id}"): None,
    ("POST", "/users/{user_id}/saved-meals/{saved_meal_id}/log"): {"meal_type": "Lunch", "log_date": LOG_DATE},
    ("POST", "/users/{user_id}/recent-foods/{user_food_item_id}/log"): {"log_date": LOG_DATE},
    ("PUT", "/users/{user_id}/recent-foods/{user_food_item_id}/favourite"): {"is_favourite": True},
    ("GET", "/users/{user_id}/favourite-foods"): None,
    ("POST", "/users/{user_id}/favourite-foods"): {"meal_name": "Banana", "meal_type": "Snacks"},
    ("POST", "/users/{user_id}/diary/copy"): {"source_day": "2026-12-08", "target_day": "2026-12-09"},
    ("POST", "/users/{user_id}/quick-add"): {"log_date": LOG_DATE, "meal_type": "Lunch", "calories": 100},
    ("GET", "/users/{user_id}/weight-entries"): None,
    ("POST", "/users/{user_id}/weight-entries"): {"weight_kg": 70},
    ("PUT", "/users/{user_id}/weight-entries/{weight_entry_id}"): {"weight_kg": 70},
    ("DELETE", "/users/{user_id}/weight-entries/{weight_entry_id}"): None,
    ("GET", "/users/{user_id}/water-entries"): None,
    ("GET", "/users/{user_id}/water-summary"): None,
    ("POST", "/users/{user_id}/water-entries"): {"amount_ml": 250, "log_day": "2026-12-09"},
    ("PUT", "/users/{user_id}/water-entries/{water_entry_id}"): {"amount_ml": 300},
    ("DELETE", "/users/{user_id}/water-entries/{water_entry_id}"): None,
    ("GET", "/users/{user_id}/trends"): None,
    ("GET", "/users/{user_id}/streak"): None,
    ("GET", "/users/{user_id}/achievements"): None,
    ("POST", "/users/{user_id}/achievements/seen"): None,
    ("PUT", "/users/{user_id}/achievements/featured"): {"keys": []},
    ("GET", "/users/{user_id}/smart-goals"): None,
    ("PUT", "/users/{user_id}/smart-goals"): {"enabled": False},
    ("POST", "/users/{user_id}/smart-goals/reset"): None,
}

QUERY_PARAMS = {
    "/users/{user_id}/water-summary": {"log_day": "2026-12-09"},
    "/users/{user_id}/trends": {"start_day": "2026-12-03", "end_day": "2026-12-09"},
}


def app_routes():
    for route in app.routes:
        if isinstance(route, APIRoute):
            for method in route.methods:
                yield method, route.path


def fill_path(path: str, user_id: int) -> str:
    filled = path.replace("{user_id}", str(user_id))
    # Every other id points at a row that exists for user 2 (see setUp).
    for name in ("profile_id", "goal_id", "food_log_id", "meal_log_id", "meal_item_id",
                 "saved_meal_id", "user_food_item_id", "weight_entry_id", "water_entry_id"):
        filled = filled.replace("{" + name + "}", "1")
    return filled


class RouteInventoryTests(unittest.TestCase):
    def test_every_route_is_covered(self):
        known = PUBLIC_ROUTES | CURRENT_USER_ROUTES | set(USER_SCOPED_REQUESTS)
        missing = sorted(set(app_routes()) - known)
        self.assertEqual(missing, [], "Add these routes to the access-control tables")
        stale = sorted(known - set(app_routes()))
        self.assertEqual(stale, [], "These routes no longer exist")


class AccessControlTests(ApiTestCase):
    def setUp(self):
        super().setUp()
        # Give user 2 one of everything, each with id 1.
        self.login_as(2)
        self.create_profile(user_id=2)
        food_log = self.create_food_log(user_id=2)
        meal_log = self.create_meal_log(food_log["food_log_id"], user_id=2)
        self.create_meal_item(meal_log["meal_log_id"], user_id=2)
        self.client.post("/users/2/goals", json=USER_SCOPED_REQUESTS[("POST", "/users/{user_id}/goals")])
        self.client.post("/users/2/saved-meals", json={"name": "M", "meal_type": "Lunch", "items": [ITEM]})
        self.client.post("/users/2/water-entries", json={"amount_ml": 250, "log_day": "2026-12-09"})
        self.login_as(1)

    def _request(self, method, path, user_id):
        return self.client.request(
            method,
            fill_path(path, user_id),
            json=USER_SCOPED_REQUESTS.get((method, path)),
            params=QUERY_PARAMS.get(path),
        )

    def test_every_non_public_route_needs_a_token(self):
        self.logout()
        for method, path in sorted(set(app_routes()) - PUBLIC_ROUTES):
            with self.subTest(method=method, path=path):
                response = self._request(method, path, user_id=2)
                self.assertEqual(response.status_code, 401, response.text)

    def test_no_route_lets_a_user_act_on_another_user(self):
        for method, path in sorted(USER_SCOPED_REQUESTS):
            with self.subTest(method=method, path=path):
                response = self._request(method, path, user_id=2)
                self.assertEqual(response.status_code, 403, response.text)

    def test_user_2_data_is_untouched(self):
        self.test_no_route_lets_a_user_act_on_another_user()
        self.login_as(2)
        self.assertEqual(self.client.get("/users/2").json()["name"], "Two")
        self.assertEqual(len(self.client.get("/users/2/meal-items").json()), 1)
        self.assertEqual(self.client.get("/users/2/saved-meals").json()[0]["name"], "M")
        self.assertEqual(len(self.client.get("/users/2/goals").json()), 1)


if __name__ == "__main__":
    unittest.main()
