import support  # noqa: F401  (must come before app imports)

import unittest

from sqlalchemy import select

from app.core.security import verify_password
from app.models import User, UserNutritionTarget, WeightEntry
from support import ApiTestCase


class SignUpTests(ApiTestCase):
    def test_sign_up_creates_user_with_hashed_password(self):
        self.logout()
        response = self.client.post(
            "/users",
            json={"name": "  Jack  ", "email": "New@Example.com", "password": "s3cret-pass"},
        )
        self.assertStatus(response, 201)
        body = response.json()
        self.assertEqual(body["email"], "new@example.com")
        self.assertEqual(body["name"], "Jack")
        self.assertTrue(body["is_active"])
        self.assertNotIn("password", body)
        self.assertNotIn("password_hashed", body)

        with self.db() as db:
            user = db.get(User, body["id"])
            self.assertNotEqual(user.password_hashed, "s3cret-pass")
            self.assertTrue(verify_password("s3cret-pass", user.password_hashed))

        login = self.client.post(
            "/auth/login", data={"username": "new@example.com", "password": "s3cret-pass"}
        )
        self.assertStatus(login, 200)

    def test_duplicate_email_is_a_conflict_whatever_the_case(self):
        response = self.client.post(
            "/users", json={"email": "ONE@example.com", "password": "s3cret-pass"}
        )
        self.assertStatus(response, 409)

    def test_sign_up_validation(self):
        for body in (
            {"email": "not-an-email", "password": "s3cret-pass"},
            {"email": "a@example.com", "password": "short"},
            {"email": "a@example.com", "password": "x" * 73},
            {"email": "a@example.com"},
        ):
            with self.subTest(body=body):
                self.assertStatus(self.client.post("/users", json=body), 422)

    def test_blank_name_is_stored_as_none(self):
        response = self.client.post(
            "/users", json={"name": "   ", "email": "blank@example.com", "password": "s3cret-pass"}
        )
        self.assertStatus(response, 201)
        self.assertIsNone(response.json()["name"])


class UserTests(ApiTestCase):
    def test_read_me_and_by_id(self):
        self.assertEqual(self.client.get("/users/me").json()["id"], 1)
        response = self.client.get("/users/1")
        self.assertStatus(response, 200)
        self.assertEqual(response.json()["email"], "one@example.com")

    def test_update_name(self):
        response = self.client.put("/users/1", json={"name": " Renamed "})
        self.assertStatus(response, 200)
        self.assertEqual(response.json()["name"], "Renamed")

        response = self.client.put("/users/me", json={"name": "Me"})
        self.assertStatus(response, 200)
        self.assertEqual(self.client.get("/users/1").json()["name"], "Me")

    def test_delete_user_removes_their_data(self):
        self.create_profile()
        self.client.post("/users/1/weight-entries", json={"weight_kg": 79})
        self.assertStatus(self.client.delete("/users/1"), 204)

        with self.db() as db:
            self.assertIsNone(db.get(User, 1))
            self.assertEqual(
                db.execute(select(WeightEntry).where(WeightEntry.user_id == 1)).all(), []
            )
        # The token now points at nobody.
        self.assertStatus(self.client.get("/users/me"), 401)

    def test_cannot_read_update_or_delete_another_user(self):
        self.assertStatus(self.client.get("/users/2"), 403)
        self.assertStatus(self.client.put("/users/2", json={"name": "Hacked"}), 403)
        self.assertStatus(self.client.delete("/users/2"), 403)
        with self.db() as db:
            self.assertEqual(db.get(User, 2).name, "Two")


class HealthProfileTests(ApiTestCase):
    def test_create_profile_records_weight_and_calculates_targets(self):
        profile = self.create_profile()
        self.assertEqual(profile["user_id"], 1)
        self.assertEqual(profile["gender"], "male")

        with self.db() as db:
            entries = db.execute(select(WeightEntry).where(WeightEntry.user_id == 1)).scalars().all()
            self.assertEqual([float(e.weight_kg) for e in entries], [80.0])
            target = db.execute(
                select(UserNutritionTarget).where(UserNutritionTarget.user_id == 1)
            ).scalar_one()
            self.assertEqual(target.profile_id, profile["profile_id"])

    def test_sex_is_accepted_as_an_alias_for_gender(self):
        response = self.client.post("/users/1/health-profiles", json={"sex": "female"})
        self.assertStatus(response, 201)
        self.assertEqual(response.json()["gender"], "female")

    def test_only_one_profile_per_user(self):
        self.create_profile()
        response = self.client.post("/users/1/health-profiles", json={"height_cm": 170})
        self.assertStatus(response, 409)

    def test_list_get_update_delete(self):
        profile = self.create_profile()
        profile_id = profile["profile_id"]

        listed = self.client.get("/users/1/health-profiles").json()
        self.assertEqual([p["profile_id"] for p in listed], [profile_id])
        self.assertStatus(self.client.get(f"/users/1/health-profiles/{profile_id}"), 200)

        updated = self.client.put(
            f"/users/1/health-profiles/{profile_id}", json={"weight_kg": 78.5, "allergies": "nuts"}
        )
        self.assertStatus(updated, 200)
        self.assertEqual(updated.json()["weight_kg"], 78.5)
        self.assertEqual(updated.json()["height_cm"], 180)  # untouched fields are kept
        with self.db() as db:
            weights = db.execute(
                select(WeightEntry.weight_kg).where(WeightEntry.user_id == 1)
            ).scalars().all()
            self.assertEqual(sorted(float(w) for w in weights), [78.5, 80.0])

        self.assertStatus(self.client.delete(f"/users/1/health-profiles/{profile_id}"), 204)
        self.assertStatus(self.client.get(f"/users/1/health-profiles/{profile_id}"), 404)

    def test_making_profile_incomplete_clears_stale_targets(self):
        profile = self.create_profile()
        self.client.put(f"/users/1/health-profiles/{profile['profile_id']}", json={"height_cm": None})
        with self.db() as db:
            self.assertIsNone(
                db.execute(
                    select(UserNutritionTarget).where(UserNutritionTarget.user_id == 1)
                ).scalar_one_or_none()
            )

    def test_validation(self):
        for body in (
            {"height_cm": -1},
            {"weight_kg": 701},
            {"activity_level": "Couch"},
            {"date_of_birth": "2999-01-01"},
        ):
            with self.subTest(body=body):
                self.assertStatus(self.client.post("/users/1/health-profiles", json=body), 422)

    def test_my_profile_upsert(self):
        self.assertStatus(self.client.get("/users/profile"), 404)
        created = self.client.put("/users/profile", json={"height_cm": 170, "weight_kg": 65})
        self.assertStatus(created, 200)
        updated = self.client.put("/users/profile", json={"weight_kg": 64})
        self.assertEqual(updated.json()["profile_id"], created.json()["profile_id"])
        self.assertEqual(self.client.get("/users/profile").json()["weight_kg"], 64)

    def test_profiles_of_other_users_are_off_limits(self):
        self.login_as(2)
        other = self.create_profile(user_id=2)
        self.login_as(1)

        self.assertStatus(self.client.get("/users/2/health-profiles"), 403)
        self.assertStatus(self.client.post("/users/2/health-profiles", json={}), 403)
        # Using your own user id with someone else's profile id finds nothing.
        pid = other["profile_id"]
        self.assertStatus(self.client.get(f"/users/1/health-profiles/{pid}"), 404)
        self.assertStatus(self.client.put(f"/users/1/health-profiles/{pid}", json={"weight_kg": 1}), 404)
        self.assertStatus(self.client.delete(f"/users/1/health-profiles/{pid}"), 404)


class GoalTests(ApiTestCase):
    GOAL = {"goal_type": "Lose Weight", "goal_start_weight": 80, "weekly_goal": -0.5, "goal_weight": 72}

    def _target(self):
        return self.client.get("/users/1/nutrition-targets").json()

    def test_goal_crud_keeps_targets_in_sync(self):
        self.create_profile()
        maintain = self._target()
        self.assertEqual(maintain["goal_type"], "Maintain Weight")
        self.assertIsNone(maintain["goal_id"])

        created = self.client.post("/users/1/goals", json=self.GOAL)
        self.assertStatus(created, 201)
        goal_id = created.json()["goal_id"]
        lose = self._target()
        self.assertEqual(lose["goal_id"], goal_id)
        self.assertEqual(lose["weekly_goal_kg"], -0.5)
        self.assertLess(lose["recommended_calories_kcal"], maintain["recommended_calories_kcal"])

        self.assertEqual([g["goal_id"] for g in self.client.get("/users/1/goals").json()], [goal_id])
        self.assertStatus(self.client.get(f"/users/1/goals/{goal_id}"), 200)

        updated = self.client.put(
            f"/users/1/goals/{goal_id}", json={"goal_type": "Gain Weight", "weekly_goal": 0.25}
        )
        self.assertStatus(updated, 200)
        self.assertEqual(updated.json()["goal_weight"], 72)
        self.assertEqual(self._target()["goal_type"], "Gain Weight")

        self.assertStatus(self.client.delete(f"/users/1/goals/{goal_id}"), 204)
        self.assertStatus(self.client.get(f"/users/1/goals/{goal_id}"), 404)
        self.assertEqual(self._target()["goal_type"], "Maintain Weight")

    def test_goal_without_profile_is_saved(self):
        self.assertStatus(self.client.post("/users/1/goals", json=self.GOAL), 201)

    def test_goal_validation(self):
        for change in ({"goal_type": "Bulk"}, {"weekly_goal": -0.3}, {"goal_start_weight": -1}):
            with self.subTest(change=change):
                self.assertStatus(self.client.post("/users/1/goals", json={**self.GOAL, **change}), 422)

    def test_goals_of_other_users_are_off_limits(self):
        self.login_as(2)
        goal_id = self.client.post("/users/2/goals", json=self.GOAL).json()["goal_id"]
        self.login_as(1)
        self.assertStatus(self.client.get("/users/2/goals"), 403)
        self.assertStatus(self.client.post("/users/2/goals", json=self.GOAL), 403)
        self.assertStatus(self.client.get(f"/users/1/goals/{goal_id}"), 404)
        self.assertStatus(self.client.put(f"/users/1/goals/{goal_id}", json={"goal_weight": 1}), 404)
        self.assertStatus(self.client.delete(f"/users/1/goals/{goal_id}"), 404)


class NutritionTargetEndpointTests(ApiTestCase):
    def test_targets_need_a_complete_profile(self):
        response = self.client.get("/users/1/nutrition-targets")
        self.assertStatus(response, 400)
        self.assertIn("health profile", response.json()["detail"])

        self.client.put("/users/profile", json={"height_cm": 180})
        response = self.client.get("/users/me/nutrition-targets")
        self.assertStatus(response, 400)
        self.assertIn("date_of_birth", response.json()["detail"])

    def test_me_and_by_id_agree(self):
        self.create_profile()
        by_id = self.client.get("/users/1/nutrition-targets").json()
        me = self.client.get("/users/me/nutrition-targets").json()
        self.assertEqual(by_id, me)
        self.assertEqual(me["recommended_water_ml"], 3300)  # 80 kg * 35 ml + 500 ml active bonus

    def test_target_without_water_is_recalculated(self):
        self.create_profile()
        with self.db() as db:
            target = db.execute(select(UserNutritionTarget)).scalar_one()
            target.recommended_water_ml = 0
            db.commit()
        self.assertEqual(self.client.get("/users/1/nutrition-targets").json()["recommended_water_ml"], 3300)

    def test_other_users_targets_are_off_limits(self):
        self.assertStatus(self.client.get("/users/2/nutrition-targets"), 403)


class WeightEntryTests(ApiTestCase):
    def _profile_weight(self):
        return self.client.get("/users/profile").json()["weight_kg"]

    def test_logging_weight_updates_profile_and_targets(self):
        self.create_profile()
        response = self.client.post(
            "/users/1/weight-entries", json={"weight_kg": 78.456, "recorded_at": "2099-01-01T09:00:00"}
        )
        self.assertStatus(response, 201)
        self.assertEqual(response.json()["weight_kg"], 78.46)
        self.assertEqual(self._profile_weight(), 78.46)
        self.assertEqual(self.client.get("/users/1/nutrition-targets").json()["weight_kg"], 78.5)

    def test_weight_entry_without_profile_creates_one(self):
        self.assertStatus(self.client.post("/users/1/weight-entries", json={"weight_kg": 70}), 201)
        self.assertEqual(self._profile_weight(), 70)

    def test_profile_follows_the_latest_entry_by_date(self):
        old = self.client.post(
            "/users/1/weight-entries", json={"weight_kg": 90, "recorded_at": "2020-01-01T08:00:00Z"}
        ).json()
        new = self.client.post(
            "/users/1/weight-entries", json={"weight_kg": 85, "recorded_at": "2021-01-01T08:00:00Z"}
        ).json()
        listed = self.client.get("/users/1/weight-entries").json()
        self.assertEqual([e["weight_entry_id"] for e in listed], [old["weight_entry_id"], new["weight_entry_id"]])

        # Editing the older entry doesn't change the profile.
        self.client.put(f"/users/1/weight-entries/{old['weight_entry_id']}", json={"weight_kg": 91})
        self.assertEqual(self._profile_weight(), 85)

        # Deleting the latest falls back to the one before it.
        self.assertStatus(self.client.delete(f"/users/1/weight-entries/{new['weight_entry_id']}"), 204)
        self.assertEqual(self._profile_weight(), 91)

        self.client.delete(f"/users/1/weight-entries/{old['weight_entry_id']}")
        self.assertIsNone(self._profile_weight())

    def test_validation(self):
        self.assertStatus(self.client.post("/users/1/weight-entries", json={"weight_kg": -1}), 422)
        self.assertStatus(self.client.post("/users/1/weight-entries", json={}), 422)

    def test_other_users_entries_are_off_limits(self):
        self.login_as(2)
        entry = self.client.post("/users/2/weight-entries", json={"weight_kg": 60}).json()
        self.login_as(1)
        entry_id = entry["weight_entry_id"]
        self.assertStatus(self.client.get("/users/2/weight-entries"), 403)
        self.assertStatus(self.client.put(f"/users/1/weight-entries/{entry_id}", json={"weight_kg": 1}), 404)
        self.assertStatus(self.client.delete(f"/users/1/weight-entries/{entry_id}"), 404)
        self.assertEqual(self.client.get("/users/1/weight-entries").json(), [])


if __name__ == "__main__":
    unittest.main()
