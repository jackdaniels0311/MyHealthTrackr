import support  # noqa: F401  (must come before app imports)

import unittest
from datetime import date, datetime, timedelta, timezone

from support import ApiTestCase

from app.models import (
    FoodLog,
    MealItem,
    MealLog,
    UserAchievement,
    UserGoal,
    UserNutritionTarget,
    UserProfile,
    WaterEntry,
    WeightEntry,
)

TODAY = date(2026, 12, 10)


def days_back(count: int, end: date = TODAY) -> list[date]:
    """``count`` days in a row ending on ``end``."""
    return [end - timedelta(days=n) for n in range(count - 1, -1, -1)]


class AchievementsTests(ApiTestCase):
    # Data set up straight in the database, so long histories stay quick.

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

    def _food(self, days, calories=500, protein=20, user_id=1):
        with self.db() as db:
            for day in days:
                food_log = FoodLog(
                    user_id=user_id,
                    log_date=datetime(day.year, day.month, day.day, 8, tzinfo=timezone.utc),
                    log_day=day,
                )
                db.add(food_log)
                db.flush()
                meal_log = MealLog(food_log_id=food_log.food_log_id, meal_type="Breakfast")
                db.add(meal_log)
                db.flush()
                db.add(
                    MealItem(
                        meal_log_id=meal_log.meal_log_id,
                        meal_name="Porridge",
                        calories=calories,
                        protein=protein,
                    )
                )
            db.commit()

    def _water(self, days, amount_ml=500):
        with self.db() as db:
            for day in days:
                db.add(WaterEntry(user_id=1, amount_ml=amount_ml, log_day=day))
            db.commit()

    def _goal(self, goal_type="Lose Weight", start=90, goal=80, started=date(2026, 11, 1)):
        with self.db() as db:
            db.add(
                UserGoal(
                    user_id=1,
                    goal_type=goal_type,
                    goal_start_date=datetime(started.year, started.month, started.day, tzinfo=timezone.utc),
                    goal_start_weight=start,
                    weekly_goal=-0.5 if goal_type == "Lose Weight" else 0.5,
                    goal_weight=goal,
                )
            )
            db.commit()

    def _weigh_in(self, day: date, weight_kg: float):
        moment = datetime(day.year, day.month, day.day, 7, tzinfo=timezone.utc)
        with self.db() as db:
            db.add(WeightEntry(user_id=1, weight_kg=weight_kg, recorded_at=moment, created_at=moment))
            db.commit()

    def _achievements(self, user_id=1, **params):
        params.setdefault("today", TODAY.isoformat())
        response = self.client.get(f"/users/{user_id}/achievements", params=params)
        self.assertStatus(response, 200)
        return response.json()

    def _by_key(self, **params):
        return {item["key"]: item for item in self._achievements(**params)["achievements"]}

    # ------------------------------------------------------------------

    def test_new_user_has_every_badge_locked(self):
        result = self._achievements()
        self.assertEqual(result["earned_count"], 0)
        self.assertEqual(result["total_count"], len(result["achievements"]))
        self.assertGreaterEqual(result["total_count"], 15)
        for item in result["achievements"]:
            self.assertFalse(item["earned"])
            self.assertIsNone(item["earned_on"])
            self.assertFalse(item["is_new"])
        badges = {item["key"]: item for item in result["achievements"]}
        # Weight badges need a weight goal first.
        self.assertFalse(badges["weight_halfway"]["available"])
        self.assertTrue(badges["streak_3"]["available"])

    def test_streak_badges_are_dated_the_day_the_run_reached_them(self):
        self._food(days_back(8))
        badges = self._by_key()
        self.assertTrue(badges["first_log"]["earned"])
        self.assertEqual(badges["first_log"]["earned_on"], "2026-12-03")
        self.assertEqual(badges["streak_3"]["earned_on"], "2026-12-05")
        self.assertEqual(badges["streak_7"]["earned_on"], "2026-12-09")
        self.assertFalse(badges["streak_14"]["earned"])
        self.assertEqual(badges["streak_14"]["progress"], 8)
        self.assertEqual(badges["streak_14"]["target"], 14)

    def test_a_broken_streak_keeps_its_badges_and_counts_the_longest_run(self):
        self._food(days_back(4, end=date(2026, 11, 20)))
        self._food(days_back(2))
        badges = self._by_key()
        self.assertTrue(badges["streak_3"]["earned"])
        self.assertEqual(badges["streak_7"]["progress"], 4)
        self.assertEqual(badges["days_logged_30"]["progress"], 6)

    def test_future_diary_days_do_not_count(self):
        self._food([TODAY + timedelta(days=1)])
        self.assertFalse(self._by_key()["first_log"]["earned"])

    def test_calorie_badges_skip_today_and_days_off_target(self):
        self._set_targets(calories=2000)
        self._food([date(2026, 12, 7)], calories=1900)  # within 10%
        self._food([date(2026, 12, 8)], calories=2500)  # over
        self._food([TODAY], calories=2000)  # today can still go over
        badges = self._by_key()
        self.assertEqual(badges["calorie_goal_1"]["earned_on"], "2026-12-07")
        self.assertEqual(badges["calorie_goal_7"]["progress"], 1)

    def test_no_targets_means_no_target_badges(self):
        self._food(days_back(3), calories=2000, protein=200)
        self._water(days_back(3), amount_ml=5000)
        badges = self._by_key()
        for key in ("calorie_goal_1", "protein_goal_1", "water_goal_1"):
            self.assertFalse(badges[key]["earned"], key)

    def test_protein_and_water_count_today(self):
        self._set_targets(protein=150, water_ml=2500)
        self._food([TODAY], protein=160)
        self._water([TODAY], amount_ml=2500)
        self._water([date(2026, 12, 9)], amount_ml=1000)
        badges = self._by_key()
        self.assertEqual(badges["protein_goal_1"]["earned_on"], TODAY.isoformat())
        self.assertEqual(badges["water_goal_1"]["earned_on"], TODAY.isoformat())
        self.assertEqual(badges["water_goal_7"]["progress"], 1)

    def test_weight_badges_follow_the_goal(self):
        self._goal(start=90, goal=80)
        self._weigh_in(date(2026, 11, 10), 88)
        self._weigh_in(date(2026, 11, 20), 85)
        self._weigh_in(date(2026, 12, 5), 84)
        badges = self._by_key()
        self.assertEqual(badges["first_weigh_in"]["earned_on"], "2026-11-10")
        self.assertEqual(badges["weight_halfway"]["earned_on"], "2026-11-20")
        self.assertFalse(badges["weight_goal"]["earned"])
        self.assertEqual(badges["weight_goal"]["progress"], 60)
        self.assertTrue(badges["weight_goal"]["available"])

    def test_gaining_goal_counts_upwards(self):
        self._goal(goal_type="Gain Weight", start=60, goal=64)
        self._weigh_in(date(2026, 11, 10), 64.5)
        badges = self._by_key()
        self.assertTrue(badges["weight_halfway"]["earned"])
        self.assertEqual(badges["weight_goal"]["earned_on"], "2026-11-10")
        self.assertEqual(badges["weight_goal"]["progress"], 100)

    def test_maintain_goal_has_no_weight_progress_badges(self):
        self._goal(goal_type="Maintain Weight", start=70, goal=70)
        self._weigh_in(date(2026, 11, 10), 70)
        badges = self._by_key()
        self.assertTrue(badges["first_weigh_in"]["earned"])
        self.assertFalse(badges["weight_halfway"]["available"])

    def test_weigh_ins_before_the_goal_started_do_not_count(self):
        self._goal(start=90, goal=80, started=date(2026, 12, 1))
        self._weigh_in(date(2026, 11, 10), 80)
        self.assertFalse(self._by_key()["weight_goal"]["earned"])

    def test_earned_badges_are_kept_when_targets_change(self):
        self._set_targets(water_ml=2000)
        self._water([date(2026, 12, 9)], amount_ml=2000)
        self.assertTrue(self._by_key()["water_goal_1"]["earned"])
        with self.db() as db:
            target = db.query(UserNutritionTarget).one()
            target.recommended_water_ml = 4000
            db.commit()
        badges = self._by_key()
        self.assertTrue(badges["water_goal_1"]["earned"])
        self.assertEqual(badges["water_goal_1"]["earned_on"], "2026-12-09")
        self.assertEqual(badges["water_goal_1"]["progress"], 1)

    def test_new_badges_stay_new_until_marked_seen(self):
        self._food(days_back(3))
        badges = self._by_key()
        self.assertTrue(badges["streak_3"]["is_new"])
        self.assertTrue(self._by_key()["streak_3"]["is_new"])

        response = self.client.post("/users/1/achievements/seen")
        self.assertStatus(response, 204)
        badges = self._by_key()
        self.assertTrue(badges["streak_3"]["earned"])
        self.assertFalse(badges["streak_3"]["is_new"])

        # A badge earned later is new again.
        self._food([TODAY + timedelta(days=n) for n in range(1, 5)])
        badges = self._by_key(today=(TODAY + timedelta(days=4)).isoformat())
        self.assertTrue(badges["streak_7"]["is_new"])
        self.assertFalse(badges["streak_3"]["is_new"])

    def test_each_badge_is_stored_once(self):
        self._food(days_back(3))
        self._achievements()
        self._achievements()
        with self.db() as db:
            keys = [row.achievement_key for row in db.query(UserAchievement).all()]
        self.assertEqual(len(keys), len(set(keys)))
        self.assertIn("streak_3", keys)

    def test_bad_offset_is_rejected(self):
        response = self.client.get("/users/1/achievements", params={"utc_offset_minutes": 5000})
        self.assertStatus(response, 400)

    def test_cannot_read_or_mark_another_users_badges(self):
        self.assertEqual(self.client.get("/users/2/achievements").status_code, 403)
        self.assertEqual(self.client.post("/users/2/achievements/seen").status_code, 403)

    def test_other_users_logs_do_not_count(self):
        self._food(days_back(3), user_id=2)
        self.assertEqual(self._achievements()["earned_count"], 0)

    def _feature(self, keys, expected=200):
        response = self.client.put(
            "/users/1/achievements/featured",
            params={"today": TODAY.isoformat()},
            json={"keys": keys},
        )
        self.assertStatus(response, expected)
        return response.json()

    def test_profile_shows_the_three_most_recent_until_some_are_picked(self):
        self.assertEqual(self._achievements()["featured_keys"], [])
        self._food(days_back(7))
        result = self._achievements()
        self.assertFalse(result["featured_chosen"])
        # streak_7 on the 10th, then streak_3 on the 6th, then first_log.
        self.assertEqual(result["featured_keys"], ["streak_7", "streak_3", "first_log"])

    def test_picked_badges_show_in_the_chosen_order(self):
        self._food(days_back(7))
        self._achievements()
        result = self._feature(["first_log", "streak_7"])
        self.assertTrue(result["featured_chosen"])
        self.assertEqual(result["featured_keys"], ["first_log", "streak_7"])
        self.assertEqual(self._achievements()["featured_keys"], ["first_log", "streak_7"])
        # Picking again replaces the old pick; an empty pick goes back to recent.
        self.assertEqual(self._feature(["streak_3"])["featured_keys"], ["streak_3"])
        result = self._feature([])
        self.assertFalse(result["featured_chosen"])
        self.assertEqual(result["featured_keys"][0], "streak_7")

    def test_only_earned_badges_can_be_picked(self):
        self._food(days_back(3))
        self._achievements()
        self._feature(["streak_100"], expected=400)
        self._feature(["streak_3", "streak_3"], expected=400)
        self._feature(["streak_3", "first_log", "streak_3", "first_log"], expected=422)

    def test_cannot_pick_another_users_badges(self):
        response = self.client.put("/users/2/achievements/featured", json={"keys": []})
        self.assertEqual(response.status_code, 403)


if __name__ == "__main__":
    unittest.main()
