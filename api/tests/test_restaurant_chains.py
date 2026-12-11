import support  # noqa: F401  (must come before app imports)

import unittest

from app.schemas import FoodSearchResult
from app.services.restaurant_chains import chain_in_query, filter_chain_products


def _product(name, brand=None):
    return FoodSearchResult(source_id=name, barcode="12345678", name=name, brand=brand)


class ChainInQueryTests(unittest.TestCase):
    def test_finds_chains_however_they_are_typed(self):
        cases = {
            "kfc zinger": "KFC",
            "McDonald's big mac": "McDonald's",
            "mcdonalds fries": "McDonald's",
            "maccies nuggets": "McDonald's",
            "nandos peri peri chicken": "Nando's",
            "pret ham sandwich": "Pret A Manger",
            "costa latte": "Costa Coffee",
            "burger king whopper": "Burger King",
            "pizza express margherita": "PizzaExpress",
            "Domino's pepperoni": "Domino's",
        }
        for query, chain in cases.items():
            with self.subTest(query=query):
                self.assertEqual(chain_in_query(query).name, chain)

    def test_ordinary_searches_name_no_chain(self):
        for query in ["chicken burger", "burger", "pizza", "wasabi peas", "tortilla wraps", "king prawns"]:
            with self.subTest(query=query):
                self.assertIsNone(chain_in_query(query))


class FilterChainProductsTests(unittest.TestCase):
    def test_keeps_the_chains_own_food_only(self):
        products = [
            _product("walkers kfc crisps", "walkers"),
            _product("Max KFC Zinger", "walkers"),
            _product("KFC Original Recipe Chicken", "KFC"),
            _product("KFC gravy", None),
            _product("KFC Original Recipe seasoning", "KFC"),
            _product("Chicken strips", None),
        ]
        names = [p.name for p in filter_chain_products(products, chain_in_query("kfc"))]
        self.assertEqual(names, ["KFC Original Recipe Chicken", "KFC gravy"])

    def test_drops_sauces_and_kits(self):
        products = [
            _product("Nando's Lemon & Herb marinade", "Nando's"),
            _product("Nandos perinaise hot", None),
            _product("Nando's Peri-Peri Chicken Thighs", "nando-s"),
        ]
        names = [p.name for p in filter_chain_products(products, chain_in_query("nandos"))]
        self.assertEqual(names, ["Nando's Peri-Peri Chicken Thighs"])


if __name__ == "__main__":
    unittest.main()
