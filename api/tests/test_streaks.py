import support  # noqa: F401  (must come before app imports)

import unittest
from datetime import date, datetime, timezone

from support import ApiTestCase

from app.models import WeightEntry
from app.services.streaks import compute_streak

TODAY = "2026-12-10"


def d(value: str) -> date:
    return date.fromisoformat(value)


class ComputeStreakTests(unittest.TestCase):
    def test_no_days_is_no_streak(self):
        streak = compute_streak(set(), today=d(TODAY))
        self.assertEqual((streak.current_days, streak.longest_days), (0, 0))
        self.assertFalse(streak.logged_today)
        self.assertIsNone(streak.last_logged_day)

    def test_counts_back_from_today(self):
        days = {d("2026-12-08"), d("2026-12-09"), d("2026-12-10")}
        streak = compute_streak(days, today=d(TODAY))
        self.assertEqual(streak.current_days, 3)
        self.assertTrue(streak.logged_today)

    def test_stays_alive_until_today_ends(self):
        days = {d("2026-12-08"), d("2026-12-09")}
        streak = compute_streak(days, today=d(TODAY))
        self.assertEqual(streak.current_days, 2)
        self.assertFalse(streak.logged_today)

    def test_a_missed_day_breaks_it(self):
        days = {d("2026-12-06"), d("2026-12-07"), d("2026-12-08")}
        streak = compute_streak(days, today=d(TODAY))
        self.assertEqual(streak.current_days, 0)
        self.assertEqual(streak.longest_days, 3)

    def test_longest_run_is_kept(self):
        days = {d("2026-11-01"), d("2026-11-02"), d("2026-11-03"), d("2026-11-04"),
                d("2026-12-09"), d("2026-12-10")}
        streak = compute_streak(days, today=d(TODAY))
        self.assertEqual(streak.current_days, 2)
        self.assertEqual(streak.longest_days, 4)

    def test_future_diary_days_are_ignored(self):
        days = {d("2026-12-11")}
        streak = compute_streak(days, today=d(TODAY))
        self.assertEqual((streak.current_days, streak.longest_days), (0, 0))

    def test_runs_across_month_ends(self):
        days = {d("2026-11-30"), d("2026-12-01")}
        streak = compute_streak(days, today=d("2026-12-01"))
        self.assertEqual(streak.current_days, 2)


class StreakEndpointTests(ApiTestCase):
    def _streak(self, user_id=1, **params):
        params.setdefault("today", TODAY)
        response = self.client.get(f"/users/{user_id}/streak", params=params)
        self.assertStatus(response, 200)
        return response.json()

    def _log_food(self, day, user_id=1):
        food_log = self.create_food_log(f"{day}T08:00:00", user_id=user_id)
        meal_log = self.create_meal_log(food_log["food_log_id"], "Breakfast", user_id=user_id)
        return self.create_meal_item(meal_log["meal_log_id"], user_id=user_id, calories=300)

    def _log_water(self, day, user_id=1):
        response = self.client.post(
            f"/users/{user_id}/water-entries",
            json={"amount_ml": 250, "log_day": day},
        )
        self.assertStatus(response, 201)

    def _add_weigh_in(self, created_at: datetime, recorded_at: datetime | None = None):
        with self.db() as db:
            db.add(
                WeightEntry(
                    user_id=1,
                    weight_kg=70,
                    recorded_at=recorded_at or created_at,
                    created_at=created_at,
                )
            )
            db.commit()

    def test_new_user_has_no_streak(self):
        streak = self._streak()
        self.assertEqual(streak["current_days"], 0)
        self.assertEqual(streak["longest_days"], 0)
        self.assertFalse(streak["logged_today"])
        self.assertIsNone(streak["last_logged_day"])

    def test_food_water_and_weight_all_count(self):
        self._log_food("2026-12-08")
        self._log_water("2026-12-09")
        self._add_weigh_in(datetime(2026, 12, 10, 9, tzinfo=timezone.utc))
        streak = self._streak()
        self.assertEqual(streak["current_days"], 3)
        self.assertTrue(streak["logged_today"])
        self.assertEqual(streak["last_logged_day"], TODAY)

    def test_a_meal_with_every_item_deleted_does_not_count(self):
        item = self._log_food("2026-12-10")
        response = self.client.delete(f"/users/1/meal-items/{item['meal_item_id']}")
        self.assertIn(response.status_code, (200, 204))
        self.assertEqual(self._streak()["current_days"], 0)

    def test_imported_weigh_ins_count_on_the_day_they_were_added(self):
        # A reading the scale took last week, imported today.
        self._add_weigh_in(
            created_at=datetime(2026, 12, 10, 9, tzinfo=timezone.utc),
            recorded_at=datetime(2026, 12, 3, 7, tzinfo=timezone.utc),
        )
        streak = self._streak()
        self.assertEqual(streak["current_days"], 1)
        self.assertTrue(streak["logged_today"])

    def test_weigh_ins_use_the_device_time_zone(self):
        # 23:30 UTC on the 9th is already the 10th in UTC+1.
        self._add_weigh_in(datetime(2026, 12, 9, 23, 30, tzinfo=timezone.utc))
        self.assertFalse(self._streak()["logged_today"])
        self.assertTrue(self._streak(utc_offset_minutes=60)["logged_today"])

    def test_bad_offset_is_rejected(self):
        response = self.client.get("/users/1/streak", params={"utc_offset_minutes": 5000})
        self.assertStatus(response, 400)

    def test_cannot_read_another_users_streak(self):
        response = self.client.get("/users/2/streak", params={"today": TODAY})
        self.assertEqual(response.status_code, 403)


if __name__ == "__main__":
    unittest.main()
