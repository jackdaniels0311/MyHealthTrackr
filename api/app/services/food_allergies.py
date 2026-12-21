"""Checks foods against the allergies saved in the user's profile.

Open Food Facts lists a product's allergens and ingredients, but contributors
type them in, so they can be missing or out of date. The check therefore only
ever says what is listed, never that a food is safe, and leans towards warning
when the data is unclear.
"""

from __future__ import annotations

import re
import unicodedata

from sqlalchemy import select
from sqlalchemy.orm import Session

from ..models import UserProfile
from ..schemas import FoodAllergenInfo, FoodAllergyCheck, FoodSearchResult
from .allergens import (
    AllergenCategory,
    FoodBlock,
    blocks_for_term,
    categories_for_term,
    categories_with_food,
    category_block,
    normalize_for_matching,
    split_user_food_terms,
)

# What people write when they have no allergies, after normalising.
_NO_ALLERGY_TERMS = frozenset(
    {"none", "nothing", "nil", "no", "n a", "na", "allergy", "known", "known allergy", "any"}
)

# How a term reads after "Contains". Terms are matched in the singular, and
# someone avoiding lactose or casein is warned about milk, since that is what
# labels declare.
_LABELS = {
    "casein": "milk",
    "celiac": "gluten",
    "celiac disease": "gluten",
    "cereal containing gluten": "gluten",
    "coeliac": "gluten",
    "coeliac disease": "gluten",
    "cow milk": "milk",
    "cow s milk": "milk",
    "crustacean": "crustaceans",
    "egg": "eggs",
    "groundnut": "peanuts",
    "lactose": "milk",
    "milk protein": "milk",
    "mollusc": "molluscs",
    "mollusk": "molluscs",
    "nut": "nuts",
    "peanut": "peanuts",
    "sulfite": "sulphites",
    "sulfur dioxide": "sulphites",
    "sulphite": "sulphites",
    "sulphur dioxide": "sulphites",
    "tree nut": "tree nuts",
    "whey": "milk",
}

# Not one of the 14 declared allergens, but nearly always the cereal behind a
# gluten declaration, so gluten foods such as bread count as a guess.
_WHEAT = "wheat"

_ANIMAL_CATEGORIES = frozenset({"Milk", "Eggs", "Fish", "Crustaceans", "Molluscs"})

_TRACES = (
    r"may (?:also |still )?contain|traces? of|not suitable for|cannot guarantee"
    r"|can't guarantee|(?:made|produced|packed|manufactured|prepared) (?:in|on) (?:a|an|the|our)\b"
    r"|factory|facility"
)
_ABSENT = r"free from|(?:does not|doesn't) contain|contains no\b"
_STATEMENT = re.compile(
    rf"(?P<traces>{_TRACES})|(?P<absent>{_ABSENT})"
    r"|(?P<listed>\bcontains\b|\bingredients?\b|\.(?!\d)|\n)"
    r"|(?P<open>[(\[])|(?P<close>[)\]])|(?P<comma>,)"
)
# Matching runs on one ingredient at a time, so "soya, milk" isn't read as
# "soya milk".
_SEPARATORS = re.compile(r"[,;:()\[\]{}.•*\n]")


def add_allergy_checks(
    db: Session,
    user_id: int,
    foods: list[FoodSearchResult],
    *,
    looked_up: bool = False,
) -> list[FoodSearchResult]:
    """Sets allergy_check on each food, if the user has saved any allergies.

    looked_up: the foods came from a barcode lookup, so there is nothing more
    to find out about them.
    """
    if not foods:
        return foods
    allergies = db.scalar(select(UserProfile.allergies).where(UserProfile.user_id == user_id))
    terms = allergy_terms(allergies)
    if not terms:
        return foods
    for food in foods:
        check = check_food(terms, food.name, food.allergen_info)
        # Search leaves out the declared allergens and traces, even for
        # products with ingredients, so only a barcode lookup has it all.
        check.complete = looked_up or food.allergen_info is None
        food.allergy_check = check
    return foods


def allergy_terms(value: str | None) -> list[str]:
    """The user's allergies as separate terms, without a typed "None"."""
    terms: list[str] = []
    for term in split_user_food_terms(value):
        if term not in _NO_ALLERGY_TERMS and term not in terms and blocks_for_term(term):
            terms.append(term)
    return terms


def check_food(
    terms: list[str], name: str, info: FoodAllergenInfo | None
) -> FoodAllergyCheck:
    """Checks one food. info is None for foods known only by their name."""
    check = FoodAllergyCheck()
    details = _FoodDetails(name, info or FoodAllergenInfo())
    # Strongest first, so "lactose, milk" doesn't list milk twice.
    seen: set[str] = set()
    findings = {term: _check_term(term, details) for term in terms}
    for field in ("contains", "likely", "may_contain", "unknown", "not_listed"):
        for term, finding in findings.items():
            label = _LABELS.get(term, term)
            if finding == field and label not in seen:
                seen.add(label)
                getattr(check, field).append(label)
    return check


class _FoodDetails:
    """A food's allergen details, ready to match."""

    def __init__(self, name: str, info: FoodAllergenInfo):
        listed, traces = _split_statements(info.ingredients or "")
        self.contains = [normalize_for_matching(tag) for tag in info.declared] + listed
        self.traces = [normalize_for_matching(tag) for tag in info.traces] + traces
        self.has_declared = bool(info.declared or info.traces)
        self.has_ingredients = info.ingredients_in_english
        # "Eggs, scrambled, without milk" doesn't have milk.
        plain_name = re.sub(r"\bwithout \w+", " ", _plain(name).lower())
        self.full_name = normalize_for_matching(plain_name)
        self.name = _segments(plain_name)


def _check_term(term: str, details: _FoodDetails) -> str:
    blocks = blocks_for_term(term)
    categories = categories_for_term(term)
    # "almond" is a tree nut: labels may only say "nuts".
    related = [] if categories else categories_with_food(term)

    if _any_match(blocks, details.contains):
        return "contains"
    if _name_suggests(term, blocks, categories, details):
        return "likely"
    if _any_match(blocks, details.traces) or _any_match(
        [category_block(category) for category in related],
        details.contains + details.traces,
    ):
        return "may_contain"
    if details.has_ingredients or (details.has_declared and (categories or related)):
        return "not_listed"
    return "unknown"


def _name_suggests(
    term: str,
    blocks: list[FoodBlock],
    categories: list[AllergenCategory],
    details: _FoodDetails,
) -> bool:
    if details.has_ingredients:
        # The allergen's own name counts even when the ingredients miss it.
        # Foods that usually contain it, such as cake, don't.
        own_names = {term} | {
            normalize_for_matching(trigger).strip()
            for category in categories
            for trigger in category.triggers
        }
        blocks = [
            FoodBlock(block.label, block.terms & own_names, block.safe_patterns)
            for block in blocks
        ]
    elif term == _WHEAT and not details.has_declared:
        categories = categories_for_term("gluten")
        blocks = blocks + [category_block(category) for category in categories]

    # A "vegan" or "dairy free" product's name lists what it replaces.
    claimed_free = {
        category.name for category in categories if _claims_free(category, details.full_name)
    }
    return _any_match(
        [block for block in blocks if block.label not in claimed_free], details.name
    )


def _claims_free(category: AllergenCategory, full_name: str) -> bool:
    if category.name in _ANIMAL_CATEGORIES and " vegan " in full_name:
        return True
    if category.name == "Milk" and " non dairy " in full_name:
        return True
    return any(
        f" {normalize_for_matching(word).strip()} free " in full_name
        for word in category.free_from
    )


def _any_match(blocks: list[FoodBlock], texts: list[str]) -> bool:
    return any(block.matches(text) for block in blocks for text in texts)


def _split_statements(ingredients: str) -> tuple[list[str], list[str]]:
    """The ingredients, and those only in a "may contain" statement.

    Anything in a "free from" statement is in neither.
    """
    text = _plain(ingredients).lower()
    parts: dict[str, list[str]] = {"listed": [], "traces": [], "absent": []}
    mode = "listed"
    depth = 0
    # How many brackets deep the current statement started.
    mode_depth = 0
    position = 0
    for match in _STATEMENT.finditer(text):
        parts[mode].extend(_segments(text[position : match.start()]))
        position = match.end()
        kind = match.lastgroup
        if kind == "open":
            depth += 1
        elif kind == "close":
            depth = max(depth - 1, 0)
            if depth < mode_depth:
                # "chocolate (may contain nuts), milk": back to ingredients.
                mode, mode_depth = "listed", 0
        elif kind == "comma":
            # "free from colours, milk powder": only trust the first item.
            if mode == "absent":
                mode, mode_depth = "listed", 0
        else:
            mode, mode_depth = kind, depth
    parts[mode].extend(_segments(text[position:]))
    return parts["listed"], parts["traces"]


def _segments(text: str) -> list[str]:
    segments = (normalize_for_matching(part) for part in _SEPARATORS.split(text))
    return [segment for segment in segments if segment.strip()]


def _plain(text: str) -> str:
    """Without accents or curly quotes: "crème fraîche" is "creme fraiche"."""
    decomposed = unicodedata.normalize("NFKD", text.replace("’", "'"))
    return "".join(char for char in decomposed if not unicodedata.combining(char))
