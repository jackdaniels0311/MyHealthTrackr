"""Smart goals: weekly calorie target adjustments from the real weight trend."""

import support  # noqa: F401  (must come before app imports)

import unittest
from datetime import date, datetime, timedelta, timezone

from sqlalchemy import select

from app.models import FoodLog, GoalAdjustment, MealItem, MealLog, UserProfile, WeightEntry
from app.services import goal_adjustments as ga
from support import ApiTestCase

# Male, 30, 180 cm, 80 kg, Active: formula TDEE 1780 * 1.55 = 2759 kcal.
FORMULA_TDEE = 2759.0
# The target itself is rounded to the nearest 10 kcal.
FORMULA_TARGET = 2760.0


class NextCorrectionTests(unittest.TestCase):
    def test_small_gaps_are_ignored(self):
        self.assertEqual(
            ga.next_correction(previous_correction=0, measured_tdee_kcal=2720, formula_tdee_kcal=FORMULA_TDEE),
            0,
        )

    def test_moves_at_most_one_step_a_week(self):
        self.assertEqual(
            ga.next_correction(previous_correction=0, measured_tdee_kcal=2300, formula_tdee_kcal=FORMULA_TDEE),
            -150,
        )
        self.assertEqual(
            ga.next_correction(previous_correction=-150, measured_tdee_kcal=2659, formula_tdee_kcal=FORMULA_TDEE),
            -100,
        )
        self.assertEqual(
            ga.next_correction(previous_correction=0, measured_tdee_kcal=3100, formula_tdee_kcal=FORMULA_TDEE),
            150,
        )

    def test_never_more_than_a_fifth_of_the_formula(self):
        limit = 0.2 * FORMULA_TDEE
        self.assertAlmostEqual(
            ga.next_correction(previous_correction=-500, measured_tdee_kcal=500, formula_tdee_kcal=FORMULA_TDEE),
            -limit,
        )

    def test_slope_is_kg_per_day(self):
        start = date(2026, 1, 1)
        weights = {start + timedelta(days=d): 80 - 0.1 * d for d in range(0, 15, 2)}
        self.assertAlmostEqual(ga._slope_per_day(weights), -0.1)
        self.assertEqual(ga._slope_per_day({start: 80.0}), 0.0)


class SmartGoalsApiTests(ApiTestCase):
    def setUp(self):
        super().setUp()
        dob = date.today().replace(year=date.today().year - 30)
        self.create_profile(date_of_birth=dob.isoformat(), height_cm=180, weight_kg=80,
                            gender="male", activity_level="Active")
        self.today = datetime.now(timezone.utc).date()

    # Data helpers -----------------------------------------------------------

    def _log_days(self, days: int, calories: float, *, first_ago: int = 1) -> None:
        """Logs one item of ``calories`` on each of the ``days`` days before today."""
        with self.db() as db:
            for ago in range(first_ago, first_ago + days):
                day = self.today - timedelta(days=ago)
                food_log = FoodLog(
                    user_id=1,
                    log_date=datetime.combine(day, datetime.min.time(), tzinfo=timezone.utc),
                    log_day=day,
                )
                db.add(food_log)
                db.flush()
                meal_log = MealLog(food_log_id=food_log.food_log_id, meal_type="Lunch")
                db.add(meal_log)
                db.flush()
                db.add(MealItem(meal_log_id=meal_log.meal_log_id, meal_name="Food", calories=calories))
            db.commit()

    def _weigh(self, days_ago: int, weight: float) -> None:
        with self.db() as db:
            db.add(
                WeightEntry(
                    user_id=1,
                    weight_kg=weight,
                    recorded_at=datetime.combine(
                        self.today - timedelta(days=days_ago),
                        datetime.min.time(),
                        tzinfo=timezone.utc,
                    ) + timedelta(hours=7),
                )
            )
            db.commit()

    def _steady_weight(self, weight: float = 80.0, *, change_per_day: float = 0.0) -> None:
        for ago in (21, 14, 7, 1):
            self._weigh(ago, weight + change_per_day * (21 - ago))

    def _targets(self) -> dict:
        response = self.client.get("/users/me/nutrition-targets")
        self.assertStatus(response, 200)
        return response.json()

    def _smart(self) -> dict:
        response = self.client.get("/users/1/smart-goals")
        self.assertStatus(response, 200)
        return response.json()

    def _check_again(self, days_later: int = 8):
        """Runs the check as if ``days_later`` days had passed; returns (outcome, correction)."""
        with self.db() as db:
            row = ga.GoalAdjustmentService().evaluate_if_due(
                db,
                user_id=1,
                now=datetime.now(timezone.utc) + timedelta(days=days_later),
            )
            result = None if row is None else (row.outcome, float(row.correction_kcal))
            db.commit()
            return result

    # Tests ------------------------------------------------------------------

    def test_collects_data_before_changing_anything(self):
        smart = self._smart()
        self.assertTrue(smart["enabled"])
        self.assertEqual(smart["state"], "collecting")
        self.assertEqual(smart["weigh_in_days_needed"], 3)
        self.assertEqual(smart["tracking_days_needed"], 14)
        self.assertEqual(smart["logged_days_needed"], 10)
        self.assertEqual(smart["history"], [])
        self.assertEqual(self._targets()["recommended_calories_kcal"], FORMULA_TARGET)

        self._steady_weight()
        self._log_days(5, 2500)
        smart = self._smart()
        self.assertEqual(smart["state"], "collecting")
        self.assertEqual(smart["weigh_in_days_needed"], 0)
        self.assertEqual(smart["tracking_days_needed"], 0)
        # 21 tracked days need 70% logged: 15, and 5 are.
        self.assertEqual(smart["logged_days_needed"], 10)

    def test_lowers_the_target_when_weight_holds_on_fewer_calories(self):
        self._steady_weight()
        self._log_days(21, 2500)

        targets = self._targets()
        self.assertEqual(targets["tdee_correction_kcal"], -150)
        self.assertEqual(targets["recommended_calories_kcal"], FORMULA_TARGET - 150)
        self.assertEqual(targets["tdee_kcal"], FORMULA_TDEE)

        smart = self._smart()
        self.assertEqual(smart["state"], "active")
        self.assertEqual(smart["correction_kcal"], -150)
        self.assertEqual(len(smart["history"]), 1)
        row = smart["history"][0]
        self.assertEqual(row["outcome"], "adjusted")
        self.assertEqual(row["previous_calories_kcal"], FORMULA_TARGET)
        self.assertEqual(row["new_calories_kcal"], FORMULA_TARGET - 150)
        self.assertEqual(row["measured_tdee_kcal"], 2500)
        self.assertEqual(row["weekly_weight_change_kg"], 0)
        self.assertEqual(row["logged_days"], 21)

    def test_checks_once_a_week_and_keeps_closing_the_gap(self):
        self._steady_weight()
        self._log_days(21, 2500)
        self._targets()
        self._targets()
        self._smart()
        with self.db() as db:
            self.assertEqual(len(db.execute(select(GoalAdjustment)).all()), 1)

        self.assertEqual(self._check_again(), ("adjusted", -259))
        self.assertEqual(self._targets()["recommended_calories_kcal"], 2500)

    def test_raises_the_target_when_losing_faster_than_planned(self):
        self.client.post("/users/1/goals",
                         json={"goal_type": "Lose Weight", "goal_start_weight": 80, "weekly_goal": -0.5})
        planned = self._targets()["recommended_calories_kcal"]  # 2759 - 550 = 2209, rounded
        self.assertEqual(planned, 2210)
        # Eating 2209 but losing 1 kg a week: burning ~1100 more a day than thought.
        self._steady_weight(change_per_day=-1 / 7)
        self._log_days(21, 2209)

        targets = self._targets()
        self.assertEqual(targets["recommended_calories_kcal"], 2210 + 150)
        row = self._smart()["history"][0]
        self.assertAlmostEqual(row["weekly_weight_change_kg"], -1.0, places=2)
        self.assertEqual(row["planned_weekly_change_kg"], -0.5)

    def test_on_track_leaves_the_target_alone(self):
        self._steady_weight()
        self._log_days(21, FORMULA_TDEE)
        self.assertEqual(self._targets()["recommended_calories_kcal"], FORMULA_TARGET)
        self.assertEqual(self._smart()["history"][0]["outcome"], "on_track")

    def test_light_days_do_not_count_as_logged(self):
        self._steady_weight()
        self._log_days(21, 600)  # under 800 kcal: probably not everything was logged
        self.assertEqual(self._targets()["recommended_calories_kcal"], FORMULA_TARGET)
        smart = self._smart()
        self.assertEqual(smart["state"], "collecting")
        self.assertEqual(smart["logged_days"], 0)

    def test_turning_off_restores_the_formula_and_on_brings_it_back(self):
        self._steady_weight()
        self._log_days(21, 2500)
        self._targets()

        response = self.client.put("/users/1/smart-goals", json={"enabled": False})
        self.assertStatus(response, 200)
        self.assertFalse(response.json()["enabled"])
        self.assertEqual(response.json()["state"], "off")
        self.assertEqual(self._targets()["recommended_calories_kcal"], FORMULA_TARGET)
        self.assertIsNone(self._check_again(days_later=30))

        response = self.client.put("/users/1/smart-goals", json={"enabled": True})
        self.assertStatus(response, 200)
        self.assertEqual(self._targets()["recommended_calories_kcal"], FORMULA_TARGET - 150)

    def test_reset_goes_back_to_the_formula(self):
        self._steady_weight()
        self._log_days(21, 2500)
        self._targets()

        response = self.client.post("/users/1/smart-goals/reset")
        self.assertStatus(response, 200)
        self.assertEqual(response.json()["correction_kcal"], 0)
        self.assertEqual(response.json()["history"][0]["outcome"], "reset")
        self.assertEqual(self._targets()["recommended_calories_kcal"], FORMULA_TARGET)
        # The next check is a week away, then it starts again from zero.
        self.assertIsNone(self._check_again(days_later=3))
        self.assertEqual(self._check_again(days_later=8), ("adjusted", -150))

    def test_profile_changes_keep_the_correction(self):
        self._steady_weight()
        self._log_days(21, 2500)
        self._targets()
        profile_id = self.client.get("/users/1/health-profiles").json()[0]["profile_id"]
        response = self.client.put(
            f"/users/1/health-profiles/{profile_id}", json={"activity_level": "Very Active"}
        )
        self.assertStatus(response, 200)
        targets = self._targets()
        self.assertEqual(targets["tdee_correction_kcal"], -150)
        self.assertEqual(
            targets["recommended_calories_kcal"], round((targets["tdee_kcal"] - 150) / 10) * 10
        )

    def test_needs_a_profile(self):
        self.login_as(2)
        response = self.client.get("/users/2/smart-goals")
        self.assertStatus(response, 200)
        self.assertEqual(response.json()["state"], "needs_profile")
        self.assertStatus(self.client.put("/users/2/smart-goals", json={"enabled": False}), 400)

    def test_new_profiles_have_smart_goals_on(self):
        with self.db() as db:
            profile = db.execute(select(UserProfile).where(UserProfile.user_id == 1)).scalar_one()
            self.assertTrue(profile.adaptive_goals_enabled)


if __name__ == "__main__":
    unittest.main()
