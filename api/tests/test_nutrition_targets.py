"""Unit tests for the calorie, macro and water target maths."""

import support  # noqa: F401  (must come before app imports)

import unittest
from datetime import date

from app.services import nutrition_targets as nt
from support import ApiTestCase


class FormulaTests(unittest.TestCase):
    def test_bmr_uses_mifflin_st_jeor(self):
        self.assertEqual(nt._calculate_bmr(weight_kg=80, height_cm=180, age_years=30, gender="Male"), 1780)
        self.assertEqual(nt._calculate_bmr(weight_kg=60, height_cm=165, age_years=30, gender="female"), 1320.25)
        # Unknown or missing gender uses no offset.
        self.assertEqual(nt._calculate_bmr(weight_kg=70, height_cm=170, age_years=30, gender=None), 1612.5)

    def test_calorie_floor(self):
        self.assertEqual(nt._apply_calorie_floor(1000, gender="male"), 1500)
        self.assertEqual(nt._apply_calorie_floor(1000, gender="Female"), 1200)
        self.assertEqual(nt._apply_calorie_floor(1000, gender="other"), 1350)
        self.assertEqual(nt._apply_calorie_floor(2500, gender="male"), 2500)

    def test_water_target(self):
        self.assertEqual(nt._calculate_recommended_water_ml(weight_kg=80, activity_level="Active"), 3300)
        self.assertEqual(nt._calculate_recommended_water_ml(weight_kg=61, activity_level="Not Active"), 2150)
        self.assertEqual(nt._calculate_recommended_water_ml(weight_kg=70, activity_level="Unknown"), 2450)

    def test_rounding(self):
        self.assertEqual(nt._round_to_nearest(2124, increment=50), 2100)
        self.assertEqual(nt._round_to_nearest(2125, increment=50), 2150)
        self.assertEqual(nt._round_to_nearest(7.3, increment=0), 7.3)

    def test_age_counts_birthdays(self):
        today = date.today()
        birthday_passed = today.replace(year=today.year - 30)
        self.assertEqual(nt._calculate_age(birthday_passed), 30)
        if today.month < 12:
            not_yet = date(today.year - 30, today.month + 1, 1)
            self.assertEqual(nt._calculate_age(not_yet), 29)


class CalculatorTests(ApiTestCase):
    def _calculate(self):
        with self.db() as db:
            return nt.NutritionTargetCalculator().calculate_for_user(db, 1)

    def test_maintain_weight_without_goal(self):
        dob = date.today().replace(year=date.today().year - 30)
        self.create_profile(date_of_birth=dob.isoformat(), height_cm=180, weight_kg=80,
                            gender="male", activity_level="Active")
        result = self._calculate()
        self.assertEqual(result.age_years, 30)
        self.assertEqual(result.bmr_kcal, 1780)
        self.assertEqual(result.tdee_kcal, 2759)  # 1780 * 1.55
        self.assertEqual(result.goal_type, "Maintain Weight")
        self.assertEqual(result.calorie_adjustment_kcal, 0)
        self.assertEqual(result.recommended_calories_kcal, 2760)  # nearest 10
        self.assertIsNone(result.calorie_floor_kcal)
        self.assertEqual(result.expected_weekly_change_kg, 0)
        # 1.2 g/kg protein, 30% fat, carbs make up the rest.
        self.assertEqual(result.recommended_protein_g, 96)  # 80 * 1.2
        self.assertEqual(result.recommended_fat_g, 92)  # 2760 * 0.30 / 9
        self.assertEqual(result.recommended_carbs_g, 387)  # (2760 - 384 - 828) / 4
        self.assertEqual(result.recommended_fibre_g, 30)
        self.assertEqual(result.recommended_sugar_g_max, 90)

    def test_weekly_goal_adjusts_calories(self):
        dob = date.today().replace(year=date.today().year - 30)
        self.create_profile(date_of_birth=dob.isoformat())
        self.client.post("/users/1/goals",
                         json={"goal_type": "Lose Weight", "goal_start_weight": 80, "weekly_goal": -0.5})
        result = self._calculate()
        self.assertEqual(result.calorie_adjustment_kcal, -550)  # 0.5 kg * 7700 / 7
        self.assertEqual(result.recommended_calories_kcal, 2210)  # 2209 to the nearest 10
        self.assertEqual(result.expected_weekly_change_kg, -0.5)
        self.assertEqual(result.recommended_protein_g, 128)  # 80 * 1.6

    def test_aggressive_deficit_hits_the_floor(self):
        dob = date.today().replace(year=date.today().year - 70)
        self.create_profile(date_of_birth=dob.isoformat(), gender="female", height_cm=150,
                            weight_kg=45, activity_level="Not Active")
        self.client.post("/users/1/goals",
                         json={"goal_type": "Lose Weight", "goal_start_weight": 45, "weekly_goal": -1.0})
        result = self._calculate()
        self.assertEqual(result.recommended_calories_kcal, 1200)
        self.assertEqual(result.calorie_floor_kcal, 1200)
        # BMR 876.5 * 1.2 = 1051.8 kcal, so 1,200 is actually a small surplus.
        self.assertEqual(result.expected_weekly_change_kg, 0.13)

    def test_floor_reports_the_slower_pace(self):
        dob = date.today().replace(year=date.today().year - 30)
        self.create_profile(date_of_birth=dob.isoformat(), gender="female", height_cm=165,
                            weight_kg=70, activity_level="Lightly Active")
        self.client.post("/users/1/goals",
                         json={"goal_type": "Lose Weight", "goal_start_weight": 70, "weekly_goal": -1.0})
        result = self._calculate()
        # TDEE 1420.25 * 1.375 = 1952.8; 1 kg a week would need 853 kcal.
        self.assertEqual(result.recommended_calories_kcal, 1200)
        self.assertEqual(result.calorie_floor_kcal, 1200)
        self.assertEqual(result.weekly_goal_kg, -1.0)
        self.assertEqual(result.expected_weekly_change_kg, -0.68)

    def test_heavy_user_protein_uses_a_healthy_reference_weight(self):
        dob = date.today().replace(year=date.today().year - 40)
        self.create_profile(date_of_birth=dob.isoformat(), gender="male", height_cm=180,
                            weight_kg=140, activity_level="Not Active")
        self.client.post("/users/1/goals",
                         json={"goal_type": "Lose Weight", "goal_start_weight": 140, "weekly_goal": -0.5})
        # BMI 25 at 1.8 m is 81 kg: 81 * 1.6 = 129.6 g, not 224 g.
        self.assertEqual(self._calculate().recommended_protein_g, 130)

    def test_protein_is_capped_on_a_low_target(self):
        protein, fat, carbs = nt._calculate_macros(
            calories_kcal=1500, weight_kg=100, height_cm=200, goal_type="Lose Weight")
        self.assertEqual(protein, 131)  # 35% of 1,500 kcal, not 160 g
        self.assertEqual(fat, 42)
        self.assertEqual(carbs, 150)

    def test_newest_goal_wins(self):
        self.create_profile()
        goal = {"goal_start_weight": 80, "weekly_goal": 0.25}
        self.client.post("/users/1/goals", json={**goal, "goal_type": "Lose Weight", "weekly_goal": -0.25})
        latest = self.client.post("/users/1/goals", json={**goal, "goal_type": "Gain Weight"}).json()
        result = self._calculate()
        self.assertEqual(result.goal_id, latest["goal_id"])
        self.assertEqual(result.goal_type, "Gain Weight")

    def test_incomplete_profile_lists_missing_fields(self):
        self.client.put("/users/profile", json={"weight_kg": 70})
        with self.assertRaisesRegex(ValueError, "date_of_birth, height_cm, activity_level"):
            self._calculate()


if __name__ == "__main__":
    unittest.main()
