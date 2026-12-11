"""Spots UK restaurant chains in a food search.

Open Food Facts covers supermarket products, not what chains serve, so a
search such as "kfc zinger" used to list Walkers KFC crisps and "nandos
chicken" a jar of marinade. When the search names a chain, Open Food Facts
results are trimmed to that chain's own products, without the crisps,
sauces, seasonings and meal kits named after it.
"""

import re
from dataclasses import dataclass

from ..schemas import FoodSearchResult

_WORD_PATTERN = re.compile(r"[a-z0-9]+")

# Chain name -> (other ways people type it, the chain's nutrition page).
# Chains named after a food (Wasabi, Tortilla, Chipotle) are left out:
# "wasabi peas" isn't a chain search. Chains' terms don't allow copying their
# menus into the app, so the app links to their own nutrition information.
_CHAINS: dict[str, tuple[list[str], str]] = {
    "McDonald's": (["maccies", "maccas", "mcds", "mc donalds"], "https://www.mcdonalds.com/gb/en-gb/menu.html"),
    "Burger King": (["bk"], "https://www.burgerking.co.uk/nutritional-info"),
    "KFC": ([], "https://www.kfc.co.uk/nutrition-allergens"),
    "Five Guys": ([], "https://www.fiveguys.co.uk/nutritional-allergy-information/"),
    "Popeyes": ([], "https://popeyesuk.com/nutrition"),
    "Wendy's": ([], "https://www.wendys.com/en-gb"),
    "Nando's": ([], "https://www.nandos.co.uk/allergens"),
    "Wingstop": ([], "https://www.wingstop.co.uk/"),
    "Greggs": ([], "https://www.greggs.com/nutrition"),
    "Pret A Manger": (["pret"], "https://www.pret.co.uk/en-GB/allergenguide"),
    "Costa Coffee": (["costa"], "https://www.costa.co.uk/sustainability/nutrition"),
    "Starbucks": ([], "https://www.starbucks.co.uk/nutrition-allergens"),
    "Caffè Nero": (["caffe nero", "nero"], "https://caffenero.com/uk/"),
    "Tim Hortons": (["timmies"], "https://timhortons.co.uk/"),
    "Subway": ([], "https://www.subway.com/en-gb/menunutrition/nutrition"),
    "Leon": ([], "https://leon.co/allergens/"),
    "itsu": ([], "https://www.itsu.com/"),
    "Taco Bell": ([], "https://www.tacobell.co.uk/nutrition-information/"),
    "Domino's": ([], "https://corporate.dominos.co.uk/allergens-nutritional"),
    "Pizza Hut": ([], "https://www.pizzahut.co.uk/allergens/"),
    "Papa John's": (["papa johns"], "https://www.papajohns.co.uk/allergens-and-nutrition"),
    "PizzaExpress": (["pizza express"], "https://www.pizzaexpress.com/allergens-and-nutritionals"),
    "Wagamama": ([], "https://www.wagamama.com/allergen-information"),
    "Wetherspoon": (["spoons", "wetherspoons"], "https://www.jdwetherspoon.com/"),
    "Toby Carvery": ([], "https://www.tobycarvery.co.uk/"),
    "Harvester": ([], "https://www.harvester.co.uk/"),
    "Frankie & Benny's": (["frankie and bennys"], "https://www.frankieandbennys.com/"),
    "TGI Fridays": (["tgi"], "https://www.tgifridays.co.uk/"),
    "Zizzi": ([], "https://www.zizzi.co.uk/"),
    "Prezzo": ([], "https://www.prezzo.co.uk/hub/nutritional-and-allergen-information/"),
    "Bella Italia": ([], "https://www.bellaitalia.co.uk/"),
    "Franco Manca": ([], "https://www.francomanca.co.uk/allergens/"),
    "YO! Sushi": (["yo sushi"], "https://yosushi.com/allergen-information"),
    "German Doner Kebab": (["gdk"], "https://gdk.com/gb/allergen-information"),
    "Krispy Kreme": ([], "https://www.krispykreme.co.uk/nutritionals"),
    "Chopstix": ([], "https://www.chopstixnoodlebar.co.uk/"),
    "Shake Shack": ([], "https://www.shakeshack.co.uk/menu/allergen-information/"),
    "Honest Burgers": ([], "https://www.honestburgers.co.uk/"),
}

# Words in a chain's name that people leave out when searching.
_FILLER_WORDS = {"a", "the", "coffee", "s", "and"}

# Products named after a chain that aren't its food.
_SPIN_OFF_WORDS = {
    "crisp", "sauce", "marinade", "seasoning", "rub", "salt", "kit",
    "popcorn", "dip", "mayo", "mayonnaise", "perinaise", "dressing",
    "grinder", "spice", "ketchup", "glaze", "paste", "flavour", "flavoured",
}


def _stem(word: str) -> str:
    if len(word) > 4 and word.endswith("ies"):
        return word[:-3] + "y"
    if len(word) > 3 and word.endswith("s") and not word.endswith("ss"):
        return word[:-1]
    return word


def _words(text: str) -> set[str]:
    # "McDonald's" -> "mcdonalds" -> "mcdonald"; "Caffè" -> "caffe".
    text = text.lower().replace("'", "").replace("’", "")
    text = text.replace("è", "e").replace("é", "e").replace("&", " and ")
    return {_stem(word) for word in _WORD_PATTERN.findall(text)}


@dataclass(frozen=True)
class Chain:
    name: str
    nutrition_url: str
    aliases: tuple[frozenset[str], ...]

    @property
    def words(self) -> frozenset[str]:
        return frozenset().union(*self.aliases)


def _build_chains() -> list[Chain]:
    chains = []
    for name, (aliases, nutrition_url) in _CHAINS.items():
        word_sets = [frozenset(_words(name) - _FILLER_WORDS)]
        word_sets += [frozenset(_words(alias)) for alias in aliases]
        chains.append(
            Chain(
                name=name,
                nutrition_url=nutrition_url,
                aliases=tuple(w for w in word_sets if w),
            )
        )
    return chains


_ALL_CHAINS = _build_chains()


def chain_in_query(query: str) -> Chain | None:
    """The chain a search names, if any ("kfc zinger" -> KFC)."""
    query_words = _words(query)
    best: tuple[int, Chain] | None = None
    for chain in _ALL_CHAINS:
        for alias in chain.aliases:
            if alias <= query_words and (best is None or len(alias) > best[0]):
                best = (len(alias), chain)
    return best[1] if best else None


def filter_chain_products(
    results: list[FoodSearchResult], chain: Chain
) -> list[FoodSearchResult]:
    """Keeps the chain's own products: drops other brands' tie-ins (Walkers
    KFC crisps) and the chain's sauces, seasonings and meal kits."""
    kept = []
    for result in results:
        name_words = _words(result.name)
        brand_words = _words(result.brand or "")
        if (name_words | brand_words) & _SPIN_OFF_WORDS:
            continue
        if brand_words and not brand_words & chain.words:
            continue
        if not brand_words and not name_words & chain.words:
            continue
        kept.append(result)
    return kept
