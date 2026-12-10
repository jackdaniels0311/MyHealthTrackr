import support  # noqa: F401  (must come before app imports)

import unittest

from support import ApiTestCase

from app.models import UserNutritionTarget, UserProfile

START = "2026-12-03"
END = "2026-12-09"


class TrendsTests(ApiTestCase):
    def _set_targets(self, calories=2000, protein=150, water_ml=2500):
        with self.db() as db:
            profile = UserProfile(user_id=1)
            db.add(profile)
            db.flush()
            db.add(
                UserNutritionTarget(
                    user_id=1,
                    profile_id=profile.profile_id,
                    age_years=30,
                    weight_kg=70,
                    height_cm=175,
                    activity_level="Active",
                    activity_multiplier=1.55,
                    goal_type="Maintain Weight",
                    weekly_goal_kg=0,
                    bmr_kcal=1700,
                    tdee_kcal=2600,
                    calorie_adjustment_kcal=0,
                    recommended_calories_kcal=calories,
                    recommended_protein_g=protein,
                    recommended_carbs_g=220,
                    recommended_fat_g=70,
                    recommended_fibre_g=30,
                    recommended_sugar_g_max=50,
                    recommended_water_ml=water_ml,
                )
            )
            db.commit()

    def _log_food(self, day, user_id=1, meal_type="Breakfast", **values):
        food_log = self.create_food_log(f"{day}T08:00:00", user_id=user_id)
        meal_log = self.create_meal_log(food_log["food_log_id"], meal_type, user_id=user_id)
        return self.create_meal_item(meal_log["meal_log_id"], user_id=user_id, **values)

    def _log_water(self, day, amount_ml, user_id=1):
        response = self.client.post(
            f"/users/{user_id}/water-entries",
            json={"amount_ml": amount_ml, "log_day": day},
        )
        self.assertStatus(response, 201)

    def _trends(self, start=START, end=END, user_id=1):
        response = self.client.get(
            f"/users/{user_id}/trends", params={"start_day": start, "end_day": end}
        )
        self.assertStatus(response, 200)
        return response.json()

    def test_every_day_in_the_range_is_returned_even_when_empty(self):
        trends = self._trends()
        self.assertEqual(
            [day["log_day"] for day in trends["days"]],
            [f"2026-12-0{n}" for n in range(3, 10)],
        )
        self.assertTrue(all(not day["food_logged"] for day in trends["days"]))
        summary = trends["summary"]
        self.assertEqual(summary["total_days"], 7)
        self.assertEqual(summary["days_food_logged"], 0)
        self.assertIsNone(summary["average_calories_kcal"])
        self.assertIsNone(summary["average_water_ml"])
        # No targets calculated yet.
        self.assertIsNone(trends["targets"]["calories_kcal"])
        self.assertEqual(summary["days_calorie_goal_hit"], 0)

    def test_daily_totals_add_up_every_meal_and_drink(self):
        self._log_food("2026-12-05", calories=400, protein=30, carbs=50, fat=10)
        self._log_food("2026-12-05", meal_type="Dinner", calories=600.5, protein=40, carbs=60, fat=20)
        self._log_water("2026-12-05", 500)
        self._log_water("2026-12-05", 250)

        day = self._trends()["days"][2]
        self.assertEqual(day["log_day"], "2026-12-05")
        self.assertTrue(day["food_logged"])
        self.assertAlmostEqual(day["calories_kcal"], 1000.5)
        self.assertEqual(day["protein_g"], 70)
        self.assertEqual(day["carbs_g"], 110)
        self.assertEqual(day["fat_g"], 30)
        self.assertEqual(day["water_ml"], 750)

    def test_days_outside_the_range_are_left_out(self):
        self._log_food("2026-12-02", calories=999)
        self._log_food("2026-12-10", calories=999)
        self._log_water("2026-12-10", 1000)

        summary = self._trends()["summary"]
        self.assertEqual(summary["days_food_logged"], 0)
        self.assertEqual(summary["days_water_logged"], 0)

    def test_averages_only_count_logged_days(self):
        self._log_food("2026-12-03", calories=1800, protein=100)
        self._log_food("2026-12-04", calories=2200, protein=140)
        self._log_water("2026-12-03", 2000)

        summary = self._trends()["summary"]
        self.assertEqual(summary["days_food_logged"], 2)
        self.assertEqual(summary["average_calories_kcal"], 2000)
        self.assertEqual(summary["average_protein_g"], 120)
        self.assertEqual(summary["days_water_logged"], 1)
        self.assertEqual(summary["average_water_ml"], 2000)

    def test_goal_days_are_counted_against_the_targets(self):
        self._set_targets(calories=2000, protein=150, water_ml=2500)
        self._log_food("2026-12-03", calories=2150, protein=150)  # within 10%, protein met
        self._log_food("2026-12-04", calories=1799, protein=149)  # just under both
        self._log_food("2026-12-05", calories=2200, protein=200)  # exactly +10%
        self._log_water("2026-12-03", 2500)
        self._log_water("2026-12-04", 2499)

        trends = self._trends()
        self.assertEqual(
            trends["targets"],
            {"calories_kcal": 2000, "protein_g": 150, "carbs_g": 220, "fat_g": 70, "water_ml": 2500},
        )
        hits = [
            (d["calorie_goal_hit"], d["protein_goal_hit"], d["water_goal_hit"])
            for d in trends["days"][:4]
        ]
        self.assertEqual(
            hits,
            [(True, True, True), (False, False, False), (True, True, False), (False, False, False)],
        )
        summary = trends["summary"]
        self.assertEqual(summary["days_calorie_goal_hit"], 2)
        self.assertEqual(summary["days_protein_goal_hit"], 2)
        self.assertEqual(summary["days_water_goal_hit"], 1)

    def test_an_unlogged_day_never_hits_the_calorie_goal(self):
        self._set_targets(calories=2000)
        trends = self._trends()
        self.assertEqual(trends["summary"]["days_calorie_goal_hit"], 0)

    def test_other_users_data_is_not_counted(self):
        self.login_as(2)
        self._log_food("2026-12-05", user_id=2, calories=500)
        self._log_water("2026-12-05", 500, user_id=2)
        self.login_as(1)

        summary = self._trends()["summary"]
        self.assertEqual(summary["days_food_logged"], 0)
        self.assertEqual(summary["days_water_logged"], 0)

    def test_a_full_year_is_allowed(self):
        trends = self._trends(start="2025-12-10", end="2026-12-09")
        self.assertEqual(len(trends["days"]), 365)

    def test_ranges_longer_than_a_leap_year_are_rejected(self):
        response = self.client.get(
            "/users/1/trends", params={"start_day": "2025-12-08", "end_day": "2026-12-09"}
        )
        self.assertStatus(response, 400)

    def test_a_backwards_range_is_rejected(self):
        response = self.client.get(
            "/users/1/trends", params={"start_day": END, "end_day": START}
        )
        self.assertStatus(response, 400)

    def test_both_ends_of_the_range_are_required(self):
        response = self.client.get("/users/1/trends", params={"start_day": START})
        self.assertStatus(response, 422)


if __name__ == "__main__":
    unittest.main()
