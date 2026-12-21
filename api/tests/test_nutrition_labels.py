"""Nutrition label tests. Gemini and Open Food Facts are never called."""

import support  # noqa: F401  (must come before app imports)

import base64
import unittest
from unittest import mock

from app.controllers import foods_controller, label_foods_controller
from app.models import UserLabelFood
from app.schemas import FoodLookupResult
from app.services.gemini_client import GeminiConfigError, GeminiError
from app.services.nutrition_labels import UnreadableLabelError, _result_from_answer
from support import ApiTestCase

BARCODE = "5000123456789"
PHOTO = base64.b64encode(b"\xff\xd8\xff\xe0 label").decode()


def _answer(per_100=None, per_serving=None, **overrides):
    return {
        "has_nutrition_table": True,
        "name": "Oat Biscuits",
        "brand": "Oat Co",
        "unit": "g",
        "serving_size": 30,
        "per_100": per_100,
        "per_serving": per_serving,
        **overrides,
    }


PER_100 = {
    "kcal": 471, "kj": 1974, "protein": 7.5, "carbs": 62.5, "fat": 20, "fibre": 5.5, "sugar": 21,
}
FOOD = {
    "name": "Oat Biscuits", "brand": "Oat Co", "unit": "g", "serving_size": 30,
    "calories_per_100g": 471, "protein_per_100g": 7.5, "carbs_per_100g": 62.5,
    "fat_per_100g": 20, "fibre_per_100g": 5.5, "sugar_per_100g": 21,
}


class ReadLabelTests(unittest.TestCase):
    def test_reads_the_per_100_column(self):
        result = _result_from_answer(_answer(PER_100, {"kcal": 141, "protein": 2.3}))
        self.assertEqual(result.calories_per_100g, 471)
        self.assertEqual(result.protein_per_100g, 7.5)
        self.assertEqual(result.serving_size, 30)
        self.assertFalse(result.needs_checking)

    def test_works_out_per_100_from_a_serving(self):
        serving = {"kcal": 120, "protein": 3, "carbs": 15, "fat": 5, "fibre": 1.5}
        result = _result_from_answer(_answer(None, serving, serving_size=30))
        self.assertEqual(result.calories_per_100g, 400)
        self.assertEqual(result.protein_per_100g, 10)
        self.assertEqual(result.fibre_per_100g, 5)
        self.assertIsNone(result.sugar_per_100g)

    def test_converts_kilojoules_when_there_are_no_kilocalories(self):
        result = _result_from_answer(_answer({**PER_100, "kcal": None}))
        self.assertEqual(result.calories_per_100g, 471.8)

    def test_flags_numbers_that_do_not_add_up(self):
        for changes in (
            {"kcal": 47.1},  # misplaced decimal point
            {"sugar": 72},  # more sugar than carbs
            {"fat": None},  # a value is missing
            {"protein": 75},  # more than 100 g in 100 g
        ):
            with self.subTest(changes=changes):
                self.assertTrue(_result_from_answer(_answer({**PER_100, **changes})).needs_checking)

    def test_leaves_out_impossible_values(self):
        result = _result_from_answer(_answer({**PER_100, "kcal": 1974, "fat": 200}))
        self.assertIsNone(result.calories_per_100g)
        self.assertIsNone(result.fat_per_100g)
        self.assertEqual(result.protein_per_100g, 7.5)
        self.assertTrue(result.needs_checking)

    def test_copes_with_text_and_odd_values(self):
        result = _result_from_answer(
            _answer(
                {**PER_100, "fibre": "<0.5g", "sugar": "2,5", "protein": True},
                name="  Oat \n Biscuits ", brand=7, unit="oz", serving_size=0,
            )
        )
        self.assertEqual((result.fibre_per_100g, result.sugar_per_100g), (0.5, 2.5))
        self.assertIsNone(result.protein_per_100g)
        self.assertEqual((result.name, result.brand, result.unit), ("Oat Biscuits", None, "g"))
        self.assertIsNone(result.serving_size)

    def test_refuses_photos_without_values(self):
        for answer in (
            {},
            _answer(PER_100, has_nutrition_table=False),
            _answer({}, {}),
            _answer(None, {"kcal": 120}, serving_size=None),
        ):
            with self.subTest(answer=answer), self.assertRaises(UnreadableLabelError):
                _result_from_answer(answer)


class LabelFoodApiTests(ApiTestCase):
    def setUp(self):
        super().setUp()
        off = mock.patch.object(foods_controller, "OpenFoodFactsService")
        self.off = off.start().return_value
        self.off.lookup_product.side_effect = LookupError("No product")
        self.addCleanup(off.stop)
        gemini = mock.patch.object(
            label_foods_controller._label_reader.client, "generate_json",
            return_value=_answer(PER_100),
        )
        self.gemini = gemini.start()
        self.addCleanup(gemini.stop)

    def _scan(self, image=PHOTO):
        return self.client.post("/users/me/foods/label-scan", json={"image_base64": image})

    def _save(self, barcode=BARCODE, **overrides):
        return self.client.put(f"/users/me/foods/barcode/{barcode}", json={**FOOD, **overrides})

    def _lookup(self, barcode=BARCODE):
        return self.client.get(f"/foods/barcode/{barcode}")

    def test_scan_returns_values_and_saves_nothing(self):
        response = self._scan()
        self.assertStatus(response, 200)
        self.assertEqual(response.json(), {**FOOD, "needs_checking": False})
        image = self.gemini.call_args.args[0][1]["inline_data"]
        self.assertEqual((image["mime_type"], image["data"]), ("image/jpeg", PHOTO))
        with self.db() as db:
            self.assertEqual(db.query(UserLabelFood).count(), 0)

    def test_scan_refuses_bad_photos_without_calling_gemini(self):
        self.assertStatus(self._scan("nope!"), 422)
        with mock.patch("app.services.gemini_client.MAX_PHOTO_BASE64_LENGTH", 8):
            self.assertStatus(self._scan(), 413)
        self.gemini.assert_not_called()

    def test_scan_failures_have_friendly_messages(self):
        for failure, code, text in (
            (GeminiError("raw", status_code=429), 503, "busy"),
            (GeminiError("raw"), 503, "isn't available"),
            (GeminiConfigError("raw"), 503, "isn't available"),
        ):
            self.gemini.side_effect = failure
            response = self._scan()
            self.assertStatus(response, code)
            self.assertIn(text, response.json()["detail"])
            self.assertNotIn("raw", response.json()["detail"])

        self.gemini.side_effect = None
        self.gemini.return_value = _answer(PER_100, has_nutrition_table=False)
        response = self._scan()
        self.assertStatus(response, 422)
        self.assertIn("couldn't read", response.json()["detail"])

    def test_scans_are_limited_per_user(self):
        for _ in range(10):
            self.assertStatus(self._scan(), 200)
        self.assertStatus(self._scan(), 429)
        self.login_as(2)
        self.assertStatus(self._scan(), 200)

    def test_saved_food_is_found_next_time(self):
        self.assertStatus(self._lookup(), 404)
        self.assertStatus(self._save("5000-1234-56789"), 200)

        food = self._lookup().json()
        self.assertEqual(food["source"], "my_label")
        self.assertEqual((food["barcode"], food["name"], food["brand"]), (BARCODE, "Oat Biscuits", "Oat Co"))
        self.assertEqual((food["serving_size"], food["serving_quantity"], food["unit"]), ("30 g", 30, "g"))
        self.assertEqual(food["nutrients"]["calories_per_100g"], 471)
        self.assertEqual(food["nutrients"]["sugar_per_100g"], 21)

    def test_saving_again_replaces_it(self):
        self._save()
        self.assertStatus(
            self._save(name=" Oat Bars ", brand="  ", serving_size=None, sugar_per_100g=None), 200
        )
        food = self._lookup().json()
        self.assertEqual((food["name"], food["brand"], food["serving_size"]), ("Oat Bars", None, None))
        self.assertIsNone(food["nutrients"]["sugar_per_100g"])
        with self.db() as db:
            self.assertEqual(db.query(UserLabelFood).count(), 1)

    def test_other_barcodes_come_from_open_food_facts(self):
        self.off.lookup_product.side_effect = None
        self.off.lookup_product.return_value = FoodLookupResult(
            source_id=BARCODE, barcode=BARCODE, name="Beans"
        )
        self.assertEqual(self._lookup().json()["name"], "Beans")

    def test_saved_foods_are_private(self):
        self._save()
        self.login_as(2)
        self.assertStatus(self._lookup(), 404)
        self.logout()
        self.assertStatus(self._lookup(), 404)
        self.assertStatus(self._save(), 401)
        self.assertStatus(self._scan(), 401)

    def test_saved_foods_are_checked_for_allergies(self):
        self.create_profile(allergies="milk, eggs")
        for food in (self._save(name="Cheese crackers").json(), self._lookup().json()):
            self.assertEqual(food["allergy_check"]["likely"], ["milk"])
            self.assertEqual(food["allergy_check"]["unknown"], ["eggs"])

    def test_save_validation(self):
        for overrides in (
            {"name": "  "}, {"calories_per_100g": None}, {"calories_per_100g": 1974},
            {"fat_per_100g": 101}, {"protein_per_100g": -1}, {"serving_size": 0}, {"unit": "oz"},
        ):
            with self.subTest(overrides=overrides):
                self.assertStatus(self._save(**overrides), 422)
        self.assertStatus(self._save("123"), 422)

    def test_saved_foods_are_exported_and_deleted_with_the_account(self):
        self._save()
        export = self.client.get("/users/me/export").json()
        self.assertEqual(export["data"]["user_label_foods"][0]["name"], "Oat Biscuits")


if __name__ == "__main__":
    unittest.main()
