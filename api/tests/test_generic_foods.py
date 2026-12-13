import support  # noqa: F401  (must come before app imports)

import tempfile
import unittest
from pathlib import Path

from app.services.generic_foods import GenericFoodService

ROWS = """food_code,name,group,calories,protein,carbs,fat,fibre,sugar
13-001,"Bananas, flesh only",FA,81,1.2,20.3,0.1,1.4,18.1
18-001,"Chicken, breast, casseroled, meat only",MCA,180,30,0,6.4,0,0
18-002,"Chicken, breast, grilled without skin, meat only",MCA,148,32,0,2.2,0,0
18-003,"Chicken, light meat, raw",MCA,106,24,0,1.1,0,0
11-001,"Banana bread, homemade",AN,330,5,55,10,,30
13-002,"Bananas, raw, flesh only, weighed with skin",FA,51,0.8,12.9,0.1,,
16-001,"Egg fu yung",DI,229,9,3,20,,
16-002,"Eggs, chicken, whole, raw",CA,131,12.6,0,9,,
14-001,"Rice, white, basmati, boiled",AA,124,2.8,27,0.4,0.6,0
15-001,"Broken row",AA,,1,1,1,,
17-001,"Milk, semi-skimmed, pasteurised, average",BAH,46,3.5,4.7,1.7,0,4.7
17-002,"Drinking chocolate, powder",PAA,365,5.5,77,6,,73
17-003,"Blackcurrant juice drink/squash, undiluted",PCC,90,0,23,0,,23
17-004,"Lager, standard",QA,29,0.3,1.4,0,,0
"""


class GenericFoodServiceTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        path = Path(directory.name) / "foods.csv"
        path.write_text(ROWS, encoding="utf-8")
        self.service = GenericFoodService(data_file=path)

    def test_matches_all_words_with_plurals(self):
        results = self.service.search("banana")
        self.assertEqual(
            [r.name for r in results], ["Bananas, flesh only", "Banana bread, homemade"]
        )
        banana = results[0]
        self.assertEqual(banana.source, "uk_generic")
        self.assertEqual(banana.source_id, "13-001")
        self.assertEqual(banana.barcode, "cofid-13-001")
        self.assertEqual(banana.nutrients.calories_per_100g, 81)
        self.assertEqual(banana.nutrients.protein_per_100g, 1.2)

    def test_prefers_plain_forms_and_every_word_must_match(self):
        names = [r.name for r in self.service.search("Chicken breast", limit=5)]
        self.assertEqual(
            names,
            [
                "Chicken, breast, grilled without skin, meat only",
                "Chicken, breast, casseroled, meat only",
            ],
        )
        self.assertEqual(self.service.search("chicken nuggets"), [])

    def test_names_starting_with_the_search_come_first(self):
        self.assertEqual(
            [r.name for r in self.service.search("egg")],
            ["Eggs, chicken, whole, raw", "Egg fu yung"],
        )

    def test_close_matches_only(self):
        self.assertEqual(
            [r.name for r in self.service.search("banana", close_matches_only=True)],
            ["Bananas, flesh only"],
        )

    def test_weighed_with_skin_rows_are_left_out(self):
        self.assertNotIn("13-002", [r.source_id for r in self.service.search("banana raw")])

    def test_limit_and_empty_queries(self):
        self.assertEqual(len(self.service.search("chicken", limit=1)), 1)
        self.assertEqual(self.service.search("   "), [])
        self.assertEqual(self.service.search("rice", limit=0), [])

    def test_rows_without_calories_are_skipped(self):
        self.assertEqual(self.service.search("broken row"), [])

    def test_everyday_foods_get_a_typical_portion_in_grams(self):
        banana = self.service.search("banana", limit=1)[0]
        self.assertEqual(banana.unit, "g")
        self.assertEqual(banana.serving_quantity, 100)
        self.assertEqual(banana.serving_size, "1 medium banana (100 g)")
        rice = self.service.search("rice", limit=1)[0]
        self.assertIsNone(rice.serving_quantity)
        self.assertEqual(rice.unit, "g")

    def test_drinks_are_measured_in_ml(self):
        milk = self.service.search("semi skimmed milk", limit=1)[0]
        self.assertEqual((milk.unit, milk.serving_quantity), ("ml", 200))
        lager = self.service.search("lager", limit=1)[0]
        self.assertEqual((lager.unit, lager.serving_quantity), ("ml", 568))
        squash = self.service.search("blackcurrant squash", limit=1)[0]
        self.assertEqual((squash.unit, squash.serving_quantity), ("ml", 50))

    def test_drink_powders_stay_in_grams(self):
        powder = self.service.search("drinking chocolate powder", limit=1)[0]
        self.assertEqual(powder.unit, "g")
        self.assertIsNone(powder.serving_quantity)

    def test_missing_data_file_means_no_results(self):
        service = GenericFoodService(data_file=Path("/nonexistent/foods.csv"))
        self.assertEqual(service.search("banana"), [])


if __name__ == "__main__":
    unittest.main()
