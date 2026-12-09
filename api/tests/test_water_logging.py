import os
import sys
import unittest
from datetime import date

if sys.version_info < (3, 10):
    raise unittest.SkipTest("API tests require Python 3.10+ for PEP 604 annotations.")

os.environ.setdefault("DATABASE_URL", "sqlite:///:memory:")
os.environ.setdefault("JWT_SECRET", "x" * 32)

try:
    from fastapi.testclient import TestClient
    from sqlalchemy import create_engine, select
    from sqlalchemy.orm import sessionmaker
    from sqlalchemy.pool import StaticPool

    from app.core.auth import get_current_user
    from app.database.session import Base, get_db
    from app.main import app
    from app.models import User, UserNutritionTarget, UserProfile, WaterEntry
except ModuleNotFoundError as exc:
    raise unittest.SkipTest(f"API test dependency is missing: {exc.name}") from exc


YESTERDAY = date(2026, 12, 8)
TODAY = date(2026, 12, 9)


class WaterLoggingTests(unittest.TestCase):
    def setUp(self):
        self.engine = create_engine(
            "sqlite://",
            connect_args={"check_same_thread": False},
            poolclass=StaticPool,
        )
        Base.metadata.create_all(self.engine)
        self.SessionLocal = sessionmaker(bind=self.engine, autoflush=False)

        with self.SessionLocal() as db:
            db.add_all(
                [
                    User(id=1, email="one@example.com", password_hashed="x"),
                    User(id=2, email="two@example.com", password_hashed="x"),
                ]
            )
            db.commit()

        def override_get_db():
            db = self.SessionLocal()
            try:
                yield db
            finally:
                db.close()

        def override_current_user():
            with self.SessionLocal() as db:
                return db.get(User, self.current_user_id)

        self.current_user_id = 1
        app.dependency_overrides[get_db] = override_get_db
        app.dependency_overrides[get_current_user] = override_current_user
        self.client = TestClient(app)

    def tearDown(self):
        app.dependency_overrides.clear()
        self.engine.dispose()

    def _log(self, amount_ml, day=TODAY, user_id=1, **extra):
        response = self.client.post(
            f"/users/{user_id}/water-entries",
            json={"amount_ml": amount_ml, "log_day": day.isoformat(), **extra},
        )
        self.assertEqual(response.status_code, 201, response.text)
        return response.json()

    def _set_target(self, water_ml):
        with self.SessionLocal() as db:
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
                    recommended_calories_kcal=2600,
                    recommended_protein_g=140,
                    recommended_carbs_g=300,
                    recommended_fat_g=80,
                    recommended_fibre_g=30,
                    recommended_sugar_g_max=50,
                    recommended_water_ml=water_ml,
                )
            )
            db.commit()

    def test_each_drink_is_its_own_entry(self):
        first = self._log(250, logged_at="2026-12-09T08:00:00+00:00")
        second = self._log(500, logged_at="2026-12-09T12:30:00+00:00")
        self._log(330, day=YESTERDAY)

        self.assertNotEqual(first["water_entry_id"], second["water_entry_id"])
        entries = self.client.get(
            "/users/1/water-entries", params={"log_day": TODAY.isoformat()}
        ).json()
        self.assertEqual([entry["amount_ml"] for entry in entries], [250, 500])
        self.assertTrue(all(entry["log_day"] == TODAY.isoformat() for entry in entries))

    def test_logged_at_defaults_to_now(self):
        entry = self._log(250)
        self.assertIsNotNone(entry["logged_at"])

    def test_range_listing(self):
        self._log(100, day=date(2026, 12, 7))
        self._log(200, day=YESTERDAY)
        self._log(300, day=TODAY)
        entries = self.client.get(
            "/users/1/water-entries",
            params={"start_day": YESTERDAY.isoformat(), "end_day": TODAY.isoformat()},
        ).json()
        self.assertEqual([entry["amount_ml"] for entry in entries], [200, 300])

        response = self.client.get(
            "/users/1/water-entries",
            params={"log_day": TODAY.isoformat(), "start_day": YESTERDAY.isoformat()},
        )
        self.assertEqual(response.status_code, 400)

    def test_summary_without_target(self):
        self._log(250)
        self._log(500)
        summary = self.client.get(
            "/users/1/water-summary", params={"log_day": TODAY.isoformat()}
        ).json()
        self.assertEqual(summary["total_ml"], 750)
        self.assertIsNone(summary["target_ml"])
        self.assertIsNone(summary["remaining_ml"])
        self.assertEqual(len(summary["entries"]), 2)

    def test_summary_tracks_progress_against_target(self):
        self._set_target(2450.0)
        self._log(1000)
        summary = self.client.get(
            "/users/1/water-summary", params={"log_day": TODAY.isoformat()}
        ).json()
        self.assertEqual(summary["target_ml"], 2450)
        self.assertEqual(summary["remaining_ml"], 1450)

        self._log(2000)
        summary = self.client.get(
            "/users/1/water-summary", params={"log_day": TODAY.isoformat()}
        ).json()
        self.assertEqual(summary["total_ml"], 3000)
        self.assertEqual(summary["remaining_ml"], 0)

    def test_empty_day_summary(self):
        summary = self.client.get(
            "/users/1/water-summary", params={"log_day": TODAY.isoformat()}
        ).json()
        self.assertEqual(summary["total_ml"], 0)
        self.assertEqual(summary["entries"], [])

    def test_update_amount_and_move_day(self):
        entry = self._log(250)
        response = self.client.put(
            f"/users/1/water-entries/{entry['water_entry_id']}",
            json={"amount_ml": 400},
        )
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["amount_ml"], 400)
        self.assertEqual(response.json()["log_day"], TODAY.isoformat())

        response = self.client.put(
            f"/users/1/water-entries/{entry['water_entry_id']}",
            json={"log_day": YESTERDAY.isoformat()},
        )
        self.assertEqual(response.json()["log_day"], YESTERDAY.isoformat())
        self.assertEqual(response.json()["amount_ml"], 400)

        response = self.client.put(
            f"/users/1/water-entries/{entry['water_entry_id']}",
            json={"amount_ml": None},
        )
        self.assertEqual(response.status_code, 422)

    def test_delete(self):
        keep = self._log(250)
        remove = self._log(500)
        response = self.client.delete(f"/users/1/water-entries/{remove['water_entry_id']}")
        self.assertEqual(response.status_code, 204)
        with self.SessionLocal() as db:
            ids = db.execute(select(WaterEntry.water_entry_id)).scalars().all()
        self.assertEqual(ids, [keep["water_entry_id"]])

        response = self.client.delete(f"/users/1/water-entries/{remove['water_entry_id']}")
        self.assertEqual(response.status_code, 404)

    def test_rejects_invalid_amounts(self):
        for amount in (0, -100, 5001):
            response = self.client.post(
                "/users/1/water-entries",
                json={"amount_ml": amount, "log_day": TODAY.isoformat()},
            )
            self.assertEqual(response.status_code, 422, amount)

    def test_other_users_entries_are_off_limits(self):
        self.current_user_id = 2
        theirs = self._log(250, user_id=2)
        self.current_user_id = 1

        self.assertEqual(
            self.client.get("/users/2/water-entries").status_code, 403
        )
        self.assertEqual(
            self.client.post(
                "/users/2/water-entries",
                json={"amount_ml": 250, "log_day": TODAY.isoformat()},
            ).status_code,
            403,
        )
        # Someone else's entry id under your own user is simply not found.
        self.assertEqual(
            self.client.put(
                f"/users/1/water-entries/{theirs['water_entry_id']}",
                json={"amount_ml": 1},
            ).status_code,
            404,
        )
        self.assertEqual(
            self.client.delete(
                f"/users/1/water-entries/{theirs['water_entry_id']}"
            ).status_code,
            404,
        )
        self.assertEqual(self.client.get("/users/1/water-entries").json(), [])


if __name__ == "__main__":
    unittest.main()
