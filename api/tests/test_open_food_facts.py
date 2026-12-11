import support  # noqa: F401  (must come before app imports)

import unittest
from unittest import mock
from urllib import parse

from app.services import open_food_facts
from app.services.open_food_facts import (
    OpenFoodFactsConfig,
    OpenFoodFactsError,
    OpenFoodFactsService,
    _search_terms,
)


def _hit(code, name, kcal=50.0, protein=3.6, carbs=4.8, fat=1.6, brands=None, serving=100):
    nutriments = {}
    if kcal is not None:
        nutriments["energy-kcal_100g"] = kcal
    if protein is not None:
        nutriments["proteins_100g"] = protein
    if carbs is not None:
        nutriments["carbohydrates_100g"] = carbs
    if fat is not None:
        nutriments["fat_100g"] = fat
    return {
        "code": code,
        "product_name": name,
        "brands": brands if brands is not None else ["xx:tesco"],
        "serving_quantity": serving,
        "nutriments": nutriments,
    }


class OpenFoodFactsSearchTests(unittest.TestCase):
    def setUp(self):
        open_food_facts._search_cache.clear()
        open_food_facts._product_cache.clear()
        self.addCleanup(open_food_facts._search_cache.clear)
        self.addCleanup(open_food_facts._product_cache.clear)
        self.service = OpenFoodFactsService(OpenFoodFactsConfig(max_retries=0))
        patcher = mock.patch.object(self.service, "_fetch_json")
        self.fetch = patcher.start()
        self.addCleanup(patcher.stop)

    def test_uses_search_a_licious_with_uk_filter(self):
        self.fetch.return_value = {"hits": [_hit("1", "Semi Skimmed Milk")]}

        results = self.service.search_products("semi skimmed milk", page_size=5)

        self.assertEqual([r.name for r in results], ["Semi Skimmed Milk"])
        self.assertEqual(results[0].brand, "tesco")
        path, params = self.fetch.call_args.args
        self.assertEqual(path, "/search")
        self.assertEqual(self.fetch.call_args.kwargs["base_url"], "https://search.openfoodfacts.org")
        self.assertEqual(params["q"], 'semi skimmed milk countries:"en:united-kingdom"')
        self.assertEqual(params["langs"], "en")

    def test_drops_missing_and_implausible_calories_and_duplicates(self):
        self.fetch.return_value = {
            "hits": [
                _hit("1", "Heinz Baked Beans", kcal=None, brands=["xx:heinz"]),
                # kJ typed into the kcal field.
                _hit("2", "Heinz Baked Beans", kcal=330, protein=4.7, carbs=12.5, fat=0.2, brands=["xx:heinz"]),
                _hit("3", "Heinz Baked Beans", kcal=78, protein=4.7, carbs=12.5, fat=0.2, brands=["xx:heinz"]),
                _hit("4", "HEINZ baked beans", kcal=78, protein=4.7, carbs=12.5, fat=0.2, brands=["xx:heinz"]),
                # Too few macros to judge, so it stays.
                _hit("5", "Red wine", kcal=80, protein=0, carbs=2.6, fat=0, brands=[]),
            ]
        }

        results = self.service.search_products("heinz beans")

        self.assertEqual([r.source_id for r in results], ["3", "5"])

    def test_complete_entries_move_up(self):
        self.fetch.return_value = {
            "hits": [
                _hit("1", "Chicken breast", kcal=106, protein=None, carbs=None, fat=None, serving=None),
                _hit("2", "Chicken breast fillets", kcal=106, protein=24, carbs=0, fat=1.1),
            ]
        }

        results = self.service.search_products("chicken breast")

        self.assertEqual([r.source_id for r in results], ["2", "1"])

    def test_results_are_cached(self):
        self.fetch.return_value = {"hits": [_hit("1", "Banana", kcal=90, protein=1.2, carbs=20, fat=0.3)]}

        first = self.service.search_products("Banana")
        second = OpenFoodFactsService().search_products("  banana ")

        self.assertEqual(first, second)
        self.assertEqual(self.fetch.call_count, 1)

    def test_falls_back_to_legacy_search(self):
        self.fetch.side_effect = [
            OpenFoodFactsError("down"),
            {"products": [_hit("1", "Porridge Oats", kcal=375, protein=11, carbs=60, fat=8, brands="Quaker")]},
        ]

        results = self.service.search_products("porridge oats")

        self.assertEqual([r.brand for r in results], ["Quaker"])
        path, params = self.fetch.call_args.args
        self.assertEqual(path, "/cgi/search.pl")
        self.assertEqual(params["tag_0"], "en:united-kingdom")

    def test_raises_when_both_searches_fail(self):
        self.fetch.side_effect = OpenFoodFactsError("down")
        with self.assertRaises(OpenFoodFactsError):
            self.service.search_products("porridge oats")
        # Failures aren't cached.
        self.fetch.side_effect = None
        self.fetch.return_value = {"hits": []}
        self.assertEqual(self.service.search_products("porridge oats"), [])

    def test_query_errors_count_as_failures(self):
        self.fetch.side_effect = [{"errors": [{"title": "QueryCheckError"}]}, {"products": []}]
        self.assertEqual(self.service.search_products("milk"), [])

    def test_search_terms_strip_query_syntax(self):
        self.assertEqual(_search_terms('sainsbury\'s "beans" (x) :'), "sainsbury's beans x")
        self.assertEqual(_search_terms("Beans AND Toast"), "Beans and Toast")
        self.assertEqual(_search_terms("1.5% milk"), "1.5 milk")
        self.assertEqual(_search_terms('":()'), "")

    def test_country_filter_can_be_turned_off(self):
        service = OpenFoodFactsService(OpenFoodFactsConfig(country_tag=""))
        with mock.patch.object(service, "_fetch_json", return_value={"hits": []}) as fetch:
            service.search_products("milk")
        self.assertEqual(fetch.call_args.args[1]["q"], "milk")


class OpenFoodFactsLookupTests(unittest.TestCase):
    def setUp(self):
        open_food_facts._product_cache.clear()
        self.addCleanup(open_food_facts._product_cache.clear)

    def test_barcode_lookups_are_cached(self):
        service = OpenFoodFactsService()
        payload = {"status": 1, "product": _hit("5000157024671", "Baked Beans", kcal=78, protein=4.7, carbs=12.5, fat=0.2)}
        with mock.patch.object(service, "_fetch_json", return_value=payload) as fetch:
            first = service.lookup_product("5000157024671")
            first.name = "changed by caller"
            second = service.lookup_product("5000157024671")
        self.assertEqual(second.name, "Baked Beans")
        self.assertEqual(fetch.call_count, 1)

    def test_html_answer_is_an_error(self):
        service = OpenFoodFactsService(OpenFoodFactsConfig(max_retries=0))
        response = mock.MagicMock()
        response.__enter__.return_value.read.return_value = b"<html>Please sign in</html>"
        with mock.patch.object(open_food_facts.request, "urlopen", return_value=response):
            with self.assertRaises(OpenFoodFactsError):
                service._fetch_json("/cgi/search.pl", {"q": parse.quote("milk")})


if __name__ == "__main__":
    unittest.main()
