import support  # noqa: F401  (must come before app imports)

import unittest

from app.models import UserProfile
from app.schemas import MealPlanModelResult
from app.services import gemini_meal_plans
from app.services.allergens import (
    ALLERGEN_CATEGORIES,
    blocks_for_term,
    normalize_for_matching,
)


def _blocks(term: str, food: str) -> bool:
    text = normalize_for_matching(food)
    return any(block.matches(text) for block in blocks_for_term(term))


class AllergenCategoryTests(unittest.TestCase):
    def test_covers_the_14_major_allergens(self):
        self.assertEqual(len(ALLERGEN_CATEGORIES), 14)

    def test_category_names_block_their_foods(self):
        cases = {
            "shellfish": ["shrimp", "king prawns", "crab meat", "lobster tail", "mussels", "squid rings"],
            "crustaceans": ["shrimp", "prawn", "langoustine", "crayfish"],
            "molluscs": ["mussels", "oysters", "scallops", "calamari"],
            "seafood": ["salmon fillet", "prawns", "clams"],
            "tree nuts": ["almonds", "cashew nuts", "walnut", "pecans", "pistachio", "macadamia", "brazil nuts"],
            "nuts": ["peanut butter", "almonds", "mixed nuts"],
            "dairy": ["cheddar cheese", "butter", "double cream", "greek yogurt", "whey protein", "ghee"],
            "milk": ["cheese", "semi-skimmed milk", "casein"],
            "lactose": ["cheese", "milk"],
            "cow's milk": ["mozzarella"],
            "gluten": ["wholemeal bread", "barley", "rye crackers", "spaghetti", "couscous", "plain flour"],
            "coeliac": ["wheat tortilla", "seitan"],
            "eggs": ["mayonnaise", "scrambled eggs", "meringue"],
            "fish": ["salmon", "tuna steak", "anchovies", "fish sauce", "cod"],
            "soy": ["tofu", "edamame beans", "miso paste", "soy sauce", "tempeh"],
            "soya": ["soya milk", "tofu"],
            "sesame": ["tahini", "sesame oil", "hummus"],
            "mustard": ["dijon dressing", "wholegrain mustard"],
            "celery": ["celery sticks", "celeriac mash"],
            "lupin": ["lupin flour"],
            "sulphites": ["red wine", "dried apricots"],
            "peanuts": ["peanut butter", "satay sauce", "groundnut oil"],
        }
        for term, foods in cases.items():
            for food in foods:
                with self.subTest(term=term, food=food):
                    self.assertTrue(_blocks(term, food))

    def test_categories_do_not_block_unrelated_foods(self):
        cases = {
            "shellfish": ["salmon", "chicken breast"],
            "crustaceans": ["mussels", "salmon"],
            "fish": ["shellfish", "chicken"],
            "tree nuts": ["peanut butter", "coconut", "nutmeg", "butternut squash"],
            "peanuts": ["almonds", "cashews"],
            "dairy": [
                "peanut butter", "almond milk", "oat milk", "coconut milk",
                "coconut cream", "dairy-free yogurt", "vegan cheese", "butter beans",
                "cocoa butter",
            ],
            "gluten": [
                "rice noodles", "gluten-free pasta", "buckwheat", "rice flour",
                "corn tortilla", "brown rice",
            ],
            "eggs": ["eggplant", "egg-free pasta", "vegan mayo"],
            "soy": ["chickpeas"],
        }
        for term, foods in cases.items():
            for food in foods:
                with self.subTest(term=term, food=food):
                    self.assertFalse(_blocks(term, food))

    def test_milk_allergy_still_blocks_lactose_free_milk(self):
        # Lactose-free milk still contains milk protein.
        self.assertTrue(_blocks("milk", "lactose-free milk"))

    def test_plain_food_terms_still_match_literally(self):
        self.assertTrue(_blocks("strawberries", "strawberry jam"))
        self.assertFalse(_blocks("strawberries", "raspberries"))
        self.assertTrue(_blocks("coconut milk", "coconut milk"))

    def test_very_short_terms_are_ignored(self):
        self.assertEqual(blocks_for_term("a"), [])


def _result(*options: tuple[str, str]) -> MealPlanModelResult:
    return MealPlanModelResult.model_validate(
        {
            "summary": "Meals match the target.",
            "meal_groups": [
                {
                    "meal_type": "Dinner",
                    "options": [
                        {
                            "meal_type": "Dinner",
                            "name": name,
                            "calories": 500,
                            "protein": 30,
                            "carbs": 50,
                            "fat": 15,
                            "fibre": 6,
                            "sugar": 5,
                            "ingredients": [{"name": ingredient, "quantity": 100, "unit": "g"}],
                            "match_reason": "Fits the target.",
                        }
                        for name, ingredient in options
                    ],
                }
            ],
        }
    )


class MealPlanAllergenFilterTests(unittest.TestCase):
    def _kept(self, allergies: str, *options: tuple[str, str]) -> list[str]:
        result = gemini_meal_plans._filter_model_result_safety(
            _result(*options),
            profile=UserProfile(user_id=1, allergies=allergies),
            preferences=None,
        )
        return [option.name for option in result.meal_groups[0].options]

    def test_shellfish_allergy_removes_shrimp_meals(self):
        kept = self._kept(
            "shellfish",
            ("Garlic shrimp pasta", "shrimp"),
            ("Moules frites", "mussels"),
            ("Chicken stir fry", "chicken breast"),
        )
        self.assertEqual(kept, ["Chicken stir fry"])

    def test_several_allergies_in_one_sentence(self):
        kept = self._kept(
            "I'm allergic to tree nuts, dairy and gluten",
            ("Almond crusted cod", "almonds"),
            ("Cheese omelette", "cheddar"),
            ("Spaghetti bolognese", "spaghetti"),
            ("Rice and beans", "black beans"),
        )
        self.assertEqual(kept, ["Rice and beans"])

    def test_allergy_phrasing_is_understood(self):
        for allergies in ("I have a shellfish allergy", "shellfish allergies", "allergic to crustaceans"):
            with self.subTest(allergies=allergies):
                kept = self._kept(allergies, ("Prawn salad", "prawns"), ("Bean salad", "beans"))
                self.assertEqual(kept, ["Bean salad"])

    def test_match_in_meal_name_counts(self):
        kept = self._kept(
            "crustaceans",
            ("Prawn curry", "rice"),
            ("Lentil dahl", "red lentils"),
        )
        self.assertEqual(kept, ["Lentil dahl"])

    def test_disliked_foods_use_categories_too(self):
        from app.schemas import MealPlanGenerateRequest

        result = gemini_meal_plans._filter_model_result_safety(
            _result(("Tuna salad", "tuna"), ("Chicken salad", "chicken")),
            profile=UserProfile(user_id=1),
            preferences=MealPlanGenerateRequest(disliked_foods="fish"),
        )
        self.assertEqual(
            [option.name for option in result.meal_groups[0].options],
            ["Chicken salad"],
        )


class MealPlanPromptTests(unittest.TestCase):
    def test_prompt_lists_allergen_groups(self):
        from types import SimpleNamespace

        target = SimpleNamespace(
            age_years=30, weight_kg=70, height_cm=175, activity_level="Moderate",
            goal_type="Maintain", weekly_goal_kg=0, recommended_calories_kcal=2200,
            recommended_protein_g=140, recommended_carbs_g=250, recommended_fat_g=70,
        )
        service = gemini_meal_plans.GeminiMealPlanService.__new__(
            gemini_meal_plans.GeminiMealPlanService
        )
        prompt = service._build_prompt(
            profile=UserProfile(user_id=1, allergies="shellfish, dairy"),
            nutrition_target=target,
            preferences=None,
        )
        self.assertIn("Crustaceans (includes", prompt)
        self.assertIn("shrimp", prompt)
        self.assertIn("Molluscs (includes", prompt)
        self.assertIn("Milk (includes", prompt)
        self.assertIn("An allergy to a food group covers every food in it", prompt)


if __name__ == "__main__":
    unittest.main()
