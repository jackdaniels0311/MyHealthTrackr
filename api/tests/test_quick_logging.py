import os
import sys
import unittest
from datetime import date, datetime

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
    from app.models import FoodLog, MealItem, MealLog, User, UserFoodItem
except ModuleNotFoundError as exc:
    raise unittest.SkipTest(f"API test dependency is missing: {exc.name}") from exc


YESTERDAY = date(2026, 12, 8)
TODAY = date(2026, 12, 9)


class QuickLoggingTests(unittest.TestCase):
    def setUp(self):
        # Each test gets its own in-memory database, whatever DATABASE_URL says.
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

    # Helpers -----------------------------------------------------------

    def _log_item(self, day, meal_type, name, **values):
        """Log a food through the normal meal item endpoints."""
        log_date = datetime.combine(day, datetime.min.time()).replace(hour=8)
        food_log = self.client.post(
            "/users/1/food-logs", json={"log_date": log_date.isoformat()}
        ).json()
        meal_logs = self.client.get(
            "/users/1/meal-logs", params={"food_log_id": food_log["food_log_id"]}
        ).json()
        meal_log = next((m for m in meal_logs if m["meal_type"] == meal_type), None)
        if meal_log is None:
            meal_log = self.client.post(
                "/users/1/meal-logs",
                json={
                    "food_log_id": food_log["food_log_id"],
                    "meal_type": meal_type,
                    "meal_logged_at": log_date.isoformat(),
                },
            ).json()
        response = self.client.post(
            "/users/1/meal-items",
            json={
                "meal_log_id": meal_log["meal_log_id"],
                "meal_name": name,
                "meal_logged_at": log_date.isoformat(),
                **values,
            },
        )
        self.assertEqual(response.status_code, 201, response.text)
        return response.json()

    def _items_for(self, day, meal_type=None):
        with self.SessionLocal() as db:
            query = (
                select(MealItem, MealLog.meal_type)
                .join(MealLog, MealItem.meal_log_id == MealLog.meal_log_id)
                .join(FoodLog, MealLog.food_log_id == FoodLog.food_log_id)
                .where(FoodLog.user_id == 1, FoodLog.log_day == day)
                .order_by(MealItem.meal_item_id)
            )
            if meal_type is not None:
                query = query.where(MealLog.meal_type == meal_type)
            return [(item, kind) for item, kind in db.execute(query).all()]

    def _history_item(self, name, meal_type):
        with self.SessionLocal() as db:
            return db.execute(
                select(UserFoodItem).where(
                    UserFoodItem.user_id == 1,
                    UserFoodItem.normalized_name == name.lower(),
                    UserFoodItem.meal_type == meal_type,
                )
            ).scalar_one_or_none()

    # Recent foods ------------------------------------------------------

    def test_recent_food_relogs_last_portion_in_one_call(self):
        self._log_item(
            YESTERDAY, "Breakfast", "Porridge",
            serving_size=40, quantity=1, calories=150, protein=5, carbs=27, fat=3,
        )
        history = self._history_item("Porridge", "Breakfast")

        response = self.client.post(
            f"/users/1/recent-foods/{history.user_food_item_id}/log",
            json={"log_date": f"{TODAY}T08:30:00"},
        )

        self.assertEqual(response.status_code, 201, response.text)
        body = response.json()
        self.assertEqual(body["meal_name"], "Porridge")
        self.assertEqual(body["serving_size"], 40)
        self.assertEqual(body["calories"], 150)
        today_items = self._items_for(TODAY)
        self.assertEqual(len(today_items), 1)
        self.assertEqual(today_items[0][1], "Breakfast")
        self.assertEqual(self._history_item("Porridge", "Breakfast").times_logged, 2)

    def test_recent_food_can_scale_servings_and_change_meal(self):
        self._log_item(
            YESTERDAY, "Snacks", "Banana", serving_size=120, quantity=1, calories=105,
        )
        history = self._history_item("Banana", "Snacks")

        response = self.client.post(
            f"/users/1/recent-foods/{history.user_food_item_id}/log",
            json={"log_date": f"{TODAY}T12:00:00", "meal_type": "lunch", "servings": 2},
        )

        self.assertEqual(response.status_code, 201, response.text)
        self.assertEqual(response.json()["calories"], 210)
        self.assertEqual(response.json()["quantity"], 2)
        self.assertEqual(self._items_for(TODAY)[0][1], "Lunch")

    def test_recent_food_of_another_user_is_not_found(self):
        self._log_item(YESTERDAY, "Lunch", "Soup", calories=200)
        history = self._history_item("Soup", "Lunch")
        self.current_user_id = 2

        response = self.client.post(
            f"/users/2/recent-foods/{history.user_food_item_id}/log",
            json={"log_date": f"{TODAY}T12:00:00"},
        )

        self.assertEqual(response.status_code, 404)

    def test_recent_food_requires_own_user_scope(self):
        response = self.client.post(
            "/users/2/recent-foods/1/log",
            json={"log_date": f"{TODAY}T12:00:00"},
        )
        self.assertEqual(response.status_code, 403)

    # Copy meals --------------------------------------------------------

    def test_copy_single_meal_from_yesterday(self):
        self._log_item(YESTERDAY, "Lunch", "Chicken wrap", calories=450, protein=30)
        self._log_item(YESTERDAY, "Lunch", "Apple", calories=80)
        self._log_item(YESTERDAY, "Dinner", "Pasta", calories=700)

        response = self.client.post(
            "/users/1/diary/copy",
            json={"source_day": str(YESTERDAY), "target_day": str(TODAY), "meal_type": "Lunch"},
        )

        self.assertEqual(response.status_code, 201, response.text)
        self.assertEqual(response.json()["items_copied"], 2)
        self.assertEqual(response.json()["meal_types"], ["Lunch"])
        copied = self._items_for(TODAY)
        self.assertEqual([item.meal_name for item, _ in copied], ["Chicken wrap", "Apple"])
        self.assertTrue(all(kind == "Lunch" for _, kind in copied))
        self.assertEqual(copied[0][0].meal_logged_at.date(), TODAY)
        # The source day is untouched.
        self.assertEqual(len(self._items_for(YESTERDAY)), 3)

    def test_copy_meal_into_a_different_meal(self):
        self._log_item(YESTERDAY, "Dinner", "Curry", calories=650)

        response = self.client.post(
            "/users/1/diary/copy",
            json={
                "source_day": str(YESTERDAY),
                "target_day": str(TODAY),
                "meal_type": "Dinner",
                "target_meal_type": "Lunch",
            },
        )

        self.assertEqual(response.status_code, 201, response.text)
        self.assertEqual(self._items_for(TODAY, "Lunch")[0][0].meal_name, "Curry")

    def test_copy_whole_day_skips_water_and_keeps_saved_meal_groups(self):
        self._log_item(YESTERDAY, "Breakfast", "Toast", calories=180)
        self._log_item(YESTERDAY, "Water", "Water", serving_size=500, quantity=1, calories=0)
        with self.SessionLocal() as db:
            dinner = self._log_item(YESTERDAY, "Dinner", "Rice", calories=200)
            item = db.get(MealItem, dinner["meal_item_id"])
            item.meal_group_id = "old-group"
            item.meal_group_name = "Rice bowl"
            db.commit()

        response = self.client.post(
            "/users/1/diary/copy",
            json={"source_day": str(YESTERDAY), "target_day": str(TODAY)},
        )

        self.assertEqual(response.status_code, 201, response.text)
        self.assertEqual(response.json()["items_copied"], 2)
        self.assertEqual(response.json()["meal_types"], ["Breakfast", "Dinner"])
        copied = {item.meal_name: item for item, _ in self._items_for(TODAY)}
        self.assertNotIn("Water", copied)
        self.assertEqual(copied["Rice"].meal_group_name, "Rice bowl")
        self.assertNotIn(copied["Rice"].meal_group_id, (None, "old-group"))

    def test_copy_adds_to_existing_meal_on_target_day(self):
        self._log_item(YESTERDAY, "Lunch", "Salad", calories=300)
        self._log_item(TODAY, "Lunch", "Crisps", calories=150)

        self.client.post(
            "/users/1/diary/copy",
            json={"source_day": str(YESTERDAY), "target_day": str(TODAY), "meal_type": "Lunch"},
        )

        with self.SessionLocal() as db:
            lunch_logs = db.execute(
                select(MealLog)
                .join(FoodLog)
                .where(FoodLog.log_day == TODAY, MealLog.meal_type == "Lunch")
            ).scalars().all()
        self.assertEqual(len(lunch_logs), 1)
        self.assertEqual(len(self._items_for(TODAY, "Lunch")), 2)

    def test_copy_from_empty_day_is_not_found(self):
        response = self.client.post(
            "/users/1/diary/copy",
            json={"source_day": str(YESTERDAY), "target_day": str(TODAY), "meal_type": "Lunch"},
        )
        self.assertEqual(response.status_code, 404)

    def test_copy_onto_itself_is_rejected(self):
        self._log_item(TODAY, "Lunch", "Salad", calories=300)
        response = self.client.post(
            "/users/1/diary/copy",
            json={"source_day": str(TODAY), "target_day": str(TODAY), "meal_type": "Lunch"},
        )
        self.assertEqual(response.status_code, 400)

    def test_target_meal_type_needs_source_meal_type(self):
        response = self.client.post(
            "/users/1/diary/copy",
            json={
                "source_day": str(YESTERDAY),
                "target_day": str(TODAY),
                "target_meal_type": "Lunch",
            },
        )
        self.assertEqual(response.status_code, 400)

    # Quick add ---------------------------------------------------------

    def test_quick_add_logs_calories_without_a_food(self):
        response = self.client.post(
            "/users/1/quick-add",
            json={"log_date": f"{TODAY}T19:00:00", "meal_type": "dinner", "calories": 550, "protein": 20},
        )

        self.assertEqual(response.status_code, 201, response.text)
        body = response.json()
        self.assertEqual(body["meal_name"], "Quick add")
        self.assertEqual(body["calories"], 550)
        self.assertEqual(body["protein"], 20)
        self.assertEqual(self._items_for(TODAY)[0][1], "Dinner")
        # Plain quick adds stay out of the recent foods list.
        self.assertIsNone(self._history_item("Quick add", "Dinner"))

    def test_labelled_quick_add_joins_recent_foods(self):
        response = self.client.post(
            "/users/1/quick-add",
            json={"log_date": f"{TODAY}T15:00:00", "meal_type": "Snacks", "calories": 250, "name": " Office  cake "},
        )

        self.assertEqual(response.status_code, 201, response.text)
        self.assertEqual(response.json()["meal_name"], "Office cake")
        self.assertIsNotNone(self._history_item("Office cake", "Snacks"))

    def test_quick_add_validates_input(self):
        for payload in (
            {"log_date": f"{TODAY}T12:00:00", "meal_type": "Lunch", "calories": 0},
            {"log_date": f"{TODAY}T12:00:00", "meal_type": "Water", "calories": 100},
        ):
            with self.subTest(payload=payload):
                response = self.client.post("/users/1/quick-add", json=payload)
                self.assertIn(response.status_code, (400, 422))


if __name__ == "__main__":
    unittest.main()
