import support  # noqa: F401  (must come before app imports)

import unittest
from unittest import mock

from app.models import UserProfile
from app.schemas import FoodAllergenInfo
from app.services import open_food_facts
from app.services.food_allergies import allergy_terms, check_food
from app.services.open_food_facts import OpenFoodFactsService


def _info(ingredients=None, declared=(), traces=(), english=True):
    return FoodAllergenInfo(
        declared=list(declared),
        traces=list(traces),
        ingredients=ingredients,
        ingredients_in_english=english and ingredients is not None,
    )


def _check(allergies, name="Product", info=None):
    check = check_food(allergy_terms(allergies), name, info)
    return {
        field: value
        for field, value in check.model_dump(exclude={"complete"}).items()
        if value
    }


class AllergyTermsTests(unittest.TestCase):
    def test_reads_the_profile_text(self):
        self.assertEqual(
            allergy_terms("Peanuts, Tree nuts, Dairy and kiwi"),
            ["peanut", "tree nut", "dairy", "kiwi"],
        )
        self.assertEqual(allergy_terms("I'm allergic to eggs"), ["egg"])

    def test_no_allergies_gives_no_terms(self):
        for value in (None, "", "None", "none", "N/A", "No", "No allergies", "no known allergies"):
            with self.subTest(value=value):
                self.assertEqual(allergy_terms(value), [])


class DeclaredAllergenTests(unittest.TestCase):
    def test_every_declared_allergen_warns(self):
        cases = {
            "Gluten": "gluten",
            "Shellfish": "crustaceans",
            "shellfish": "molluscs",
            "Eggs": "eggs",
            "Fish": "fish",
            "Lupin": "lupin",
            "Dairy": "milk",
            "Mustard": "mustard",
            "Peanuts": "peanuts",
            "Sesame": "sesame seeds",
            "Soy": "soybeans",
            "Sulphites": "sulphur dioxide and sulphites",
            "Tree nuts": "nuts",
            "Celery": "celery",
        }
        for allergy, tag in cases.items():
            with self.subTest(allergy=allergy):
                result = _check(allergy, info=_info(declared=[tag]))
                self.assertEqual(result, {"contains": [allergy.lower()]})

    def test_traces_are_may_contain(self):
        self.assertEqual(
            _check("Peanuts, Eggs", info=_info("sugar", traces=["peanuts"])),
            {"may_contain": ["peanuts"], "not_listed": ["eggs"]},
        )

    def test_single_foods_use_their_group(self):
        # The label may only say "nuts" or "gluten".
        self.assertEqual(
            _check("almond", info=_info(declared=["nuts"])), {"may_contain": ["almond"]}
        )
        self.assertEqual(
            _check("Wheat", info=_info(declared=["gluten"])), {"may_contain": ["wheat"]}
        )
        self.assertEqual(
            _check("Wheat", info=_info("Wheat flour, water", declared=["gluten"])),
            {"contains": ["wheat"]},
        )

    def test_says_milk_for_lactose_and_gluten_for_coeliac(self):
        info = _info(declared=["milk", "gluten"])
        self.assertEqual(
            _check("lactose, coeliac disease, milk", info=info), {"contains": ["milk", "gluten"]}
        )


class IngredientTests(unittest.TestCase):
    def test_finds_undeclared_and_other_allergies(self):
        info = _info("Water, kiwi puree (5%), skimmed _milk_ powder")
        self.assertEqual(
            _check("Kiwi, Dairy, Eggs", info=info),
            {"contains": ["kiwi", "dairy"], "not_listed": ["eggs"]},
        )

    def test_neighbouring_ingredients_are_not_joined(self):
        # Not "soya milk", which has no dairy.
        self.assertEqual(
            _check("Dairy", info=_info("Soya, milk, sugar")), {"contains": ["dairy"]}
        )
        self.assertEqual(
            _check("Dairy", info=_info("Water, soya milk, cocoa butter")),
            {"not_listed": ["dairy"]},
        )

    def test_may_contain_statement(self):
        for text in (
            "Oats, sugar. May contain traces of nuts, milk.",
            "Oats, sugar (may contain nuts, milk)",
            "Oats, sugar. Made in a factory that handles nuts and milk",
            "Oats. Not suitable for nut or milk allergy sufferers",
        ):
            with self.subTest(text=text):
                self.assertEqual(
                    _check("Tree nuts, Dairy", info=_info(text)),
                    {"may_contain": ["tree nuts", "dairy"]},
                )

    def test_ingredients_after_a_statement_still_count(self):
        for text in (
            "Chocolate (may contain nuts), milk powder",
            "May contain nuts. Contains milk",
            "Free from gluten, milk powder",
            "Free from nuts. Ingredients: milk",
        ):
            with self.subTest(text=text):
                self.assertEqual(
                    _check("Dairy", info=_info(text)), {"contains": ["dairy"]}
                )

    def test_free_from_is_not_a_warning(self):
        self.assertEqual(
            _check("Dairy", info=_info("Oats, water. Does not contain milk.")),
            {"not_listed": ["dairy"]},
        )

    def test_accents(self):
        self.assertEqual(
            _check("Dairy", info=_info("Crème fraîche")), {"contains": ["dairy"]}
        )


class MissingDataTests(unittest.TestCase):
    def test_no_details_is_unknown_not_unlisted(self):
        self.assertEqual(_check("Eggs", info=_info()), {"unknown": ["eggs"]})
        self.assertEqual(_check("Eggs", "Banana"), {"unknown": ["eggs"]})

    def test_foreign_ingredients_cannot_rule_anything_out(self):
        info = _info("Zucker, Haselnüsse", english=False)
        self.assertEqual(_check("Tree nuts", info=info), {"unknown": ["tree nuts"]})

    def test_declared_allergens_say_nothing_about_other_foods(self):
        self.assertEqual(
            _check("Kiwi, Eggs", info=_info(declared=["milk"])),
            {"unknown": ["kiwi"], "not_listed": ["eggs"]},
        )


class NameTests(unittest.TestCase):
    def test_guesses_from_the_name(self):
        cases = [
            ("Peanuts", "Peanut butter (Whole Earth)", "peanuts"),
            ("Dairy", "Cheese, Cheddar", "dairy"),
            ("Eggs", "Eggs, chicken, whole, raw", "eggs"),
            ("Wheat", "Bread, white, sliced", "wheat"),
            ("Shellfish", "King prawns", "shellfish"),
        ]
        for allergy, name, label in cases:
            with self.subTest(name=name):
                self.assertEqual(_check(allergy, name), {"likely": [label]})

    def test_names_that_only_sound_like_it(self):
        cases = [
            ("Dairy", "Peanut butter"),
            ("Dairy", "Vegan cheese slices"),
            ("Dairy", "Milk, soya, non-dairy alternative to milk"),
            ("Dairy", "Cream crackers"),
            ("Dairy", "Eggs, scrambled, without milk"),
            ("Eggs", "Eggplant"),
            ("Tree nuts", "Coconut"),
            ("Wheat", "Gluten free bread"),
        ]
        for allergy, name in cases:
            with self.subTest(name=name):
                self.assertNotIn("likely", _check(allergy, name))

    def test_ingredients_beat_a_guess_but_not_the_allergens_own_name(self):
        info = _info("Sugar, cocoa")
        self.assertEqual(_check("Dairy", "Custard flavour tart", info), {"not_listed": ["dairy"]})
        self.assertEqual(_check("Dairy", "Milk chocolate", info), {"likely": ["dairy"]})


class FoodAllergyApiTests(support.ApiTestCase):
    def setUp(self):
        super().setUp()
        open_food_facts._search_cache.clear()
        open_food_facts._product_cache.clear()
        self.addCleanup(open_food_facts._search_cache.clear)
        self.addCleanup(open_food_facts._product_cache.clear)
        patcher = mock.patch.object(OpenFoodFactsService, "_fetch_json")
        self.fetch = patcher.start()
        self.addCleanup(patcher.stop)
        self.product = {
            "code": "50000000",
            "product_name": "Choc bar",
            "lang": "en",
            "allergens_tags": ["en:milk"],
            "traces_tags": ["en:nuts"],
            "ingredients_text": "Sugar, milk powder",
            "nutriments": {"energy-kcal_100g": 500},
        }

    def _set_allergies(self, value, user_id=1):
        with self.db() as db:
            db.add(UserProfile(user_id=user_id, allergies=value))
            db.commit()

    def _scan(self):
        self.fetch.return_value = {"status": 1, "product": self.product}
        response = self.client.get("/foods/barcode/50000000")
        self.assertStatus(response, 200)
        return response.json()

    def test_scan_checks_the_users_own_allergies(self):
        self._set_allergies("Dairy, Tree nuts, Eggs")
        self._set_allergies("Eggs", user_id=2)

        body = self._scan()
        self.assertEqual(
            body["allergy_check"],
            {
                "contains": ["dairy"],
                "likely": [],
                "may_contain": ["tree nuts"],
                "not_listed": ["eggs"],
                "unknown": [],
                "complete": True,
            },
        )
        self.assertNotIn("allergen_info", body)

        # The cached product must not carry the first user's result.
        self.login_as(2)
        self.assertEqual(self._scan()["allergy_check"]["not_listed"], ["eggs"])
        self.assertEqual(self._scan()["allergy_check"]["contains"], [])
        self.logout()
        self.assertIsNone(self._scan()["allergy_check"])
        self.assertEqual(self.fetch.call_count, 1)

    def test_scan_without_allergies_or_with_a_bad_token(self):
        self.assertIsNone(self._scan()["allergy_check"])
        self._set_allergies("None")
        self.assertIsNone(self._scan()["allergy_check"])
        self.client.headers["Authorization"] = "Bearer nope"
        self.assertStatus(self.client.get("/foods/barcode/50000000"), 401)

    def test_search_is_incomplete_even_with_ingredients(self):
        # Search never returns the declared allergens or traces.
        self._set_allergies("Dairy, Tree nuts")
        hit = {k: v for k, v in self.product.items() if not k.endswith("_tags")}
        self.fetch.return_value = {"hits": [hit]}

        response = self.client.get("/users/me/foods/search", params={"q": "choc bar"})
        self.assertStatus(response, 200)
        check = next(f for f in response.json() if f["name"] == "Choc bar")["allergy_check"]
        self.assertEqual(check["contains"], ["dairy"])
        self.assertFalse(check["complete"])

        # Looking the barcode up finds the traces search left out.
        self.assertEqual(self._scan()["allergy_check"]["may_contain"], ["tree nuts"])

    def test_history_and_favourites_are_checked(self):
        self._set_allergies("Peanuts")
        meal = self.create_meal_log(self.create_food_log()["food_log_id"])
        self.create_meal_item(meal["meal_log_id"], meal_name="Peanut butter")

        foods = self.client.get("/users/me/foods/search").json()
        self.assertEqual(foods[0]["allergy_check"]["likely"], ["peanuts"])

        starred = self.client.put(
            f"/users/1/recent-foods/{foods[0]['source_id']}/favourite",
            json={"is_favourite": True},
        )
        self.assertStatus(starred, 200)
        self.assertEqual(starred.json()["allergy_check"]["likely"], ["peanuts"])
        favourites = self.client.get("/users/1/favourite-foods").json()
        self.assertEqual(favourites[0]["allergy_check"]["likely"], ["peanuts"])


if __name__ == "__main__":
    unittest.main()
