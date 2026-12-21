"""Allergen-aware food matching for AI meal plans.

A user who writes "shellfish" means shrimp, prawns, crab and so on, not only
the word "shellfish". This module turns the user's allergy and disliked-food
text into blocks that cover the UK/EU 14 major allergens and their common
foods, and matches those blocks against meal text.

Matching works on whole words after light normalisation (lower case, simple
plurals reduced), so "eggs" blocks "egg noodles" but not "eggplant".
"""

from __future__ import annotations

import re
from dataclasses import dataclass


def normalize_for_matching(value: str) -> str:
    """Lower-case, strip punctuation and reduce plurals, padded with spaces.

    The padding lets callers match whole words with f" {term} " in text.
    """
    words = re.sub(r"[^a-z0-9]+", " ", value.lower()).split()
    return f" {' '.join(singular(word) for word in words)} "


def singular(word: str) -> str:
    """Reduce simple English plurals so "peanuts" also blocks "peanut butter".

    Both the user's terms and the meal text go through this, so the rule only
    has to be consistent, not grammatically perfect.
    """
    if len(word) <= 3:
        return word
    if word.endswith("ies"):
        return word[:-3] + "y"
    if word.endswith(("oes", "ches", "shes", "sses", "xes")):
        return word[:-2]
    if word.endswith("s") and not word.endswith(("ss", "us", "is")):
        return word[:-1]
    return word


def _norm(value: str) -> str:
    return normalize_for_matching(value).strip()


@dataclass(frozen=True)
class AllergenCategory:
    """One of the 14 major allergens.

    triggers: what a user might write to mean the whole category.
    foods: foods and ingredients that contain it.
    safe_phrases: phrases that contain a food word but not the allergen,
        such as "peanut butter" for dairy or "almond milk" for milk.
    free_from: words that make "<word> free ..." a safe phrase, such as
        "dairy free cheese".
    """

    name: str
    triggers: tuple[str, ...]
    foods: tuple[str, ...]
    safe_phrases: tuple[str, ...] = ()
    free_from: tuple[str, ...] = ()


_PLANT_MILKS = (
    "almond milk", "oat milk", "soy milk", "soya milk", "rice milk", "cashew milk",
    "coconut milk", "hemp milk", "pea milk", "plant milk", "hazelnut milk",
)

ALLERGEN_CATEGORIES: tuple[AllergenCategory, ...] = (
    AllergenCategory(
        name="Cereals containing gluten",
        triggers=(
            "gluten", "coeliac", "coeliac disease", "celiac", "celiac disease",
            "cereals containing gluten",
        ),
        foods=(
            "gluten", "wheat", "barley", "rye", "oat", "oatmeal", "spelt", "kamut",
            "khorasan", "einkorn", "emmer", "triticale", "durum", "semolina", "farro",
            "freekeh", "bulgur", "bulgar", "couscous", "seitan", "malt", "flour",
            "bread", "breadcrumb", "panko", "pasta", "spaghetti", "penne", "fusilli",
            "macaroni", "lasagne", "lasagna", "tagliatelle", "linguine", "noodle",
            "udon", "ramen", "orzo", "gnocchi", "pitta", "pita", "naan", "chapati",
            "roti", "tortilla", "wrap", "bagel", "croissant", "crouton", "cracker",
            "biscuit", "cake", "pastry", "pizza", "muesli", "granola", "cereal",
            "beer",
        ),
        safe_phrases=(
            "rice flour", "almond flour", "coconut flour", "chickpea flour",
            "gram flour", "corn flour", "maize flour", "potato flour", "tapioca flour",
            "buckwheat flour", "rice noodle", "glass noodle", "rice paper wrap",
            "lettuce wrap", "rice cracker", "rice cake", "corn tortilla",
            "rice pasta", "lentil pasta", "chickpea pasta", "sweet potato noodle",
            "courgette noodle", "zucchini noodle", "cauliflower rice pizza",
            "ginger beer", "root beer",
        ),
        free_from=("gluten",),
    ),
    AllergenCategory(
        name="Crustaceans",
        triggers=("crustacean", "shellfish", "seafood"),
        foods=(
            "crustacean", "shellfish", "seafood", "shrimp", "prawn", "crab", "lobster",
            "crayfish", "crawfish", "langoustine", "scampi", "krill",
        ),
    ),
    AllergenCategory(
        name="Molluscs",
        triggers=("mollusc", "mollusk", "shellfish", "seafood"),
        foods=(
            "mollusc", "mollusk", "shellfish", "seafood", "mussel", "oyster", "clam", "scallop",
            "squid", "calamari", "octopus", "cuttlefish", "snail", "escargot",
            "whelk", "cockle", "winkle", "abalone", "conch", "oyster sauce",
        ),
    ),
    AllergenCategory(
        name="Eggs",
        triggers=("egg",),
        foods=(
            "egg", "mayonnaise", "mayo", "aioli", "meringue", "omelette", "omelet",
            "frittata", "quiche", "custard", "hollandaise", "bearnaise", "eggnog",
            "albumen", "brioche",
        ),
        safe_phrases=("vegan mayo", "vegan mayonnaise", "vegan aioli"),
        free_from=("egg",),
    ),
    AllergenCategory(
        name="Fish",
        triggers=("fish", "seafood"),
        foods=(
            "fish", "seafood", "salmon", "tuna", "cod", "haddock", "mackerel", "sardine",
            "anchovy", "trout", "tilapia", "pollock", "hake", "sea bass", "seabass",
            "sea bream", "halibut", "plaice", "herring", "kipper", "pilchard",
            "swordfish", "monkfish", "snapper", "catfish", "carp", "basa", "coley",
            "whitebait", "caviar", "roe", "fish sauce", "worcestershire",
        ),
    ),
    AllergenCategory(
        name="Lupin",
        triggers=("lupin", "lupine"),
        foods=("lupin", "lupine", "lupini"),
    ),
    AllergenCategory(
        name="Milk",
        triggers=(
            "milk", "dairy", "lactose", "cow milk", "cow s milk", "cows milk",
            "milk protein", "casein", "whey",
        ),
        foods=(
            "milk", "dairy", "lactose", "cheese", "butter", "buttermilk", "cream",
            "creme fraiche", "yogurt", "yoghurt", "whey", "casein", "ghee", "curd",
            "kefir", "paneer", "ricotta", "mozzarella", "cheddar", "parmesan",
            "feta", "halloumi", "mascarpone", "brie", "camembert", "gouda",
            "stilton", "quark", "skyr", "lassi", "custard", "ice cream", "gelato",
            "milkshake", "latte", "cappuccino", "bechamel", "tzatziki", "raita",
            "fromage frais",
        ),
        safe_phrases=_PLANT_MILKS + (
            "peanut butter", "almond butter", "cashew butter", "nut butter",
            "seed butter", "cocoa butter", "shea butter", "apple butter",
            "coconut cream", "coconut yogurt", "coconut yoghurt", "soy yogurt",
            "soya yogurt", "soy yoghurt", "soya yoghurt", "oat cream", "soy cream",
            "soya cream", "cream of tartar", "bean curd", "vegan cheese",
            "vegan butter", "vegan yogurt", "vegan yoghurt", "butter bean",
            "butter lettuce", "cream soda", "cream cracker",
        ),
        # Not "lactose": lactose-free milk still has milk protein.
        free_from=("dairy", "milk"),
    ),
    AllergenCategory(
        name="Mustard",
        triggers=("mustard",),
        foods=("mustard", "dijon"),
    ),
    AllergenCategory(
        name="Peanuts",
        triggers=("peanut", "groundnut", "nut"),
        foods=("peanut", "groundnut", "monkey nut", "arachis", "satay"),
        free_from=("peanut",),
    ),
    AllergenCategory(
        name="Sesame",
        triggers=("sesame",),
        foods=(
            "sesame", "tahini", "tahina", "halva", "halvah", "hummus", "houmous",
            "baba ganoush", "baba ghanoush", "gomasio", "zaatar", "za atar",
        ),
    ),
    AllergenCategory(
        name="Soya",
        triggers=("soy", "soya", "soybean", "soya bean", "soy bean"),
        foods=(
            "soy", "soya", "soybean", "edamame", "tofu", "tempeh", "miso",
            "tamari", "natto", "yuba", "tvp", "textured vegetable protein",
        ),
    ),
    AllergenCategory(
        name="Sulphites",
        triggers=(
            "sulphite", "sulfite", "sulphur dioxide", "sulfur dioxide",
        ),
        foods=(
            "sulphite", "sulfite", "sulphur dioxide", "sulfur dioxide",
            "metabisulphite", "metabisulfite", "wine", "dried apricot",
        ),
    ),
    AllergenCategory(
        name="Tree nuts",
        triggers=("tree nut", "nut"),
        foods=(
            "tree nut", "nut", "almond", "hazelnut", "walnut", "cashew", "pecan",
            "brazil nut", "pistachio", "macadamia", "queensland nut", "pine nut",
            "praline", "marzipan", "frangipane", "nougat", "gianduja", "pesto",
            "amaretto",
        ),
        # Kola and tiger nuts aren't nuts.
        safe_phrases=("kola nut", "cola nut", "tiger nut"),
        free_from=("nut",),
    ),
    AllergenCategory(
        name="Celery",
        triggers=("celery", "celeriac"),
        foods=("celery", "celeriac"),
    ),
)


@dataclass(frozen=True)
class FoodBlock:
    """Foods to keep out of a meal, from one user term or one allergen category."""

    label: str
    terms: frozenset[str]
    safe_patterns: tuple[re.Pattern[str], ...] = ()

    def matches(self, searchable_text: str) -> bool:
        """searchable_text must come from normalize_for_matching."""
        text = searchable_text
        for pattern in self.safe_patterns:
            text = pattern.sub(" ", text)
        return any(f" {term} " in text for term in self.terms)


def _whole_words(phrase_pattern: str) -> re.Pattern[str]:
    return re.compile(rf"(?<= ){phrase_pattern}(?= )")


def _category_block(category: AllergenCategory) -> FoodBlock:
    safe_patterns = [
        _whole_words(re.escape(_norm(phrase))) for phrase in category.safe_phrases
    ]
    if category.free_from:
        words = "|".join(re.escape(_norm(word)) for word in category.free_from)
        safe_patterns.append(_whole_words(rf"(?:{words}) free [a-z0-9]+"))
    if category.name in ("Milk", "Eggs"):
        # "vegan cheese", "vegan mayo" and the like are plant-based.
        safe_patterns.append(_whole_words(r"vegan [a-z0-9]+"))
    return FoodBlock(
        label=category.name,
        terms=frozenset(_norm(food) for food in category.foods),
        safe_patterns=tuple(safe_patterns),
    )


_CATEGORY_BLOCKS: dict[str, FoodBlock] = {
    category.name: _category_block(category) for category in ALLERGEN_CATEGORIES
}

_TRIGGERS: dict[str, tuple[str, ...]] = {}
for _category in ALLERGEN_CATEGORIES:
    for _trigger in _category.triggers:
        _key = _norm(_trigger)
        _TRIGGERS[_key] = _TRIGGERS.get(_key, ()) + (_category.name,)


def categories_for_term(term: str) -> list[AllergenCategory]:
    """The allergen categories a user term names, e.g. "shellfish" names two."""
    names = _TRIGGERS.get(_norm(term), ())
    return [category for category in ALLERGEN_CATEGORIES if category.name in names]


def blocks_for_term(term: str) -> list[FoodBlock]:
    """Blocks for one user term: its categories, or the literal term."""
    normalized = _norm(term)
    if len(normalized) < 3:
        return []
    names = _TRIGGERS.get(normalized)
    if names:
        return [_CATEGORY_BLOCKS[name] for name in names]
    return [FoodBlock(label=normalized, terms=frozenset({normalized}))]


def split_user_food_terms(value: str | None) -> list[str]:
    """The separate foods in free text such as "Peanuts, dairy and eggs"."""
    if value is None or not value.strip():
        return []
    return [
        normalized
        for term in re.split(r"[,;/\n]|\band\b", value, flags=re.IGNORECASE)
        if (normalized := _normalize_user_food_term(term))
    ]


def _normalize_user_food_term(value: str) -> str:
    normalized = normalize_for_matching(value).strip()
    if not normalized:
        return ""

    normalized = re.sub(r"^(i m|im|i am|i have|i ve got|i got)\s+(an?\s+)?", "", normalized)
    normalized = re.sub(
        r"^(allergic to|allergy to|intolerant to|intolerance to|avoid|no)\s+",
        "",
        normalized,
    )
    normalized = re.sub(
        r"\s+(allergy|intolerance|product|food)$",
        "",
        normalized,
    )
    normalized = re.sub(r"\s+", " ", normalized).strip()
    return normalized


def categories_with_food(term: str) -> list[AllergenCategory]:
    """The categories a single food belongs to, e.g. "almond" is a tree nut."""
    normalized = _norm(term)
    return [
        category
        for category in ALLERGEN_CATEGORIES
        if normalized in _CATEGORY_BLOCKS[category.name].terms
    ]


def category_block(category: AllergenCategory) -> FoodBlock:
    return _CATEGORY_BLOCKS[category.name]


def describe_categories(terms: list[str]) -> str | None:
    """A prompt line naming each allergen category the user's terms cover."""
    seen: list[AllergenCategory] = []
    for term in terms:
        for category in categories_for_term(term):
            if category not in seen:
                seen.append(category)
    if not seen:
        return None
    return "; ".join(
        f"{category.name} (includes {', '.join(category.foods[:12])})"
        for category in seen
    )
