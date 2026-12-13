"""Works out whether a food is measured in grams or millilitres, and the size
of one item of its pack, from what Open Food Facts knows about it.

Drinks are labelled per 100 ml and sold by volume, so they are logged in ml.
Open Food Facts already treats 1 ml as 1 g for its per-100 values, so only
the unit shown changes, never the maths.
"""

import re
from typing import Any

_VOLUME_UNITS = {"ml": 1.0, "cl": 10.0, "dl": 100.0, "l": 1000.0, "litre": 1000.0, "liter": 1000.0}
_WEIGHT_UNITS = {"g": 1.0, "gr": 1.0, "kg": 1000.0, "mg": 0.001}

# "330 ml", "1.5l", "6 x 330ml", "4×125 g", "2 x 1 L".
_AMOUNT_PATTERN = re.compile(
    r"(?:(\d+)\s*[x×*]\s*)?(\d+(?:[.,]\d+)?)\s*(ml|cl|dl|l|litre|liter|kg|mg|gr|g)\b",
    re.IGNORECASE,
)

# Open Food Facts categories whose products are drunk. Only used when the
# product has no unit of its own.
_DRINK_CATEGORIES = (
    "en:beverages",
    "en:drinks",
    "en:waters",
    "en:sodas",
    "en:juices",
    "en:fruit-juices",
    "en:milks",
    "en:plant-based-milks",
    "en:milkshakes",
    "en:smoothies",
    "en:alcoholic-beverages",
    "en:beers",
    "en:wines",
    "en:energy-drinks",
    "en:iced-teas",
    "en:soups",
    "en:drinkable-yogurts",
)
# Drink categories that also hold dry products sold by weight.
_DRY_WORDS = ("powder", "dried", "instant", "beans", "ground", "tea-bags", "capsules", "pods", "syrups", "concentrate")

def parse_amount(text: str | None) -> tuple[float, str] | None:
    """The size of one item in [text] in g or ml, such as (330.0, "ml") for
    "6 x 33 cl"."""
    if not text:
        return None
    match = _AMOUNT_PATTERN.search(text)
    if match is None:
        return None
    try:
        value = float(match.group(2).replace(",", "."))
    except ValueError:
        return None
    unit = match.group(3).lower()
    if unit in _VOLUME_UNITS:
        return value * _VOLUME_UNITS[unit], "ml"
    return value * _WEIGHT_UNITS[unit], "g"


def _unit_word(value: Any) -> str | None:
    if not isinstance(value, str):
        return None
    word = value.strip().lower()
    if word in _VOLUME_UNITS:
        return "ml"
    if word in _WEIGHT_UNITS:
        return "g"
    return None


def is_drink_category(categories: Any) -> bool:
    if not isinstance(categories, list):
        return False
    tags = [tag.lower() for tag in categories if isinstance(tag, str)]
    if any(word in tag for tag in tags for word in _DRY_WORDS):
        return False
    return any(tag in _DRINK_CATEGORIES for tag in tags)


def measure_unit(product: dict[str, Any]) -> str:
    """ "ml" for a drink, "g" for everything else."""
    # The serving's own unit is the best guide: it is what the label shows.
    for key in ("serving_quantity_unit", "product_quantity_unit"):
        unit = _unit_word(product.get(key))
        if unit:
            return unit
    for key in ("serving_size", "quantity"):
        amount = parse_amount(product.get(key) if isinstance(product.get(key), str) else None)
        if amount:
            return amount[1]
    return "ml" if is_drink_category(product.get("categories_tags")) else "g"


def pack_size(product: dict[str, Any], unit: str) -> float | None:
    """One item of the pack in [unit]: 330 for a can, or for each can of a
    "6 x 330 ml" multipack. None when unknown or in a different unit."""
    quantity = product.get("quantity")
    amount = parse_amount(quantity if isinstance(quantity, str) else None)
    if amount and amount[1] == unit and 0 < amount[0] <= 100000:
        return round(amount[0], 1)
    return None
