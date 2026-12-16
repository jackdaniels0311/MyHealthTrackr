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

# Words in Open Food Facts category and food group tags, such as
# "en:carbonated-drinks" or "en:colas", whose products are drunk.
_DRINK_TAG_WORDS = (
    "beverage", "drink", "water", "soda", "juice", "nectar", "milk", "milkshake",
    "smoothie", "cola", "lemonade", "squash", "cordial", "tonic", "kombucha",
    "beer", "lager", "ale", "cider", "wine", "spirit", "liqueur", "iced-tea",
    "iced-coffee", "kefir", "lassi",
)
# A form that is sold by weight whatever else the tags say: coffee beans,
# tea bags, milk powder.
_DRY_FORM_WORDS = (
    "powder", "dried", "instant", "beans", "ground", "tea-bag", "teabag",
    "capsule", "pod", "granules",
)
# A tag with one of these isn't a drink tag, though it names one: "milk
# chocolates", "milk-and-yogurt".
_DRY_WORDS = _DRY_FORM_WORDS + (
    "chocolate", "biscuit", "cereal", "cheese", "butter",
    "yogurt", "yoghurt", "dessert", "cake", "sweets", "candy", "confectionery",
    "bar", "jelly", "jellies", "lolly", "lollies", "ice-cream",
)
# Words in a product's name that mark a drink, for products with no unit
# or categories at all. Matched as whole words.
_DRINK_NAME_WORDS = {
    "drink", "drinks", "juice", "cola", "coke", "lemonade", "smoothie",
    "squash", "cordial", "water", "soda", "tonic", "kombucha", "beer",
    "lager", "ale", "cider", "wine", "latte", "frappe", "milkshake", "shake",
    "pop", "energy", "isotonic", "kefir", "fizz", "spritz",
}
_DRY_NAME_WORDS = {
    "powder", "bar", "bars", "chocolate", "biscuit", "biscuits", "sweets",
    "gum", "jelly", "crisps", "cake", "cereal", "granola", "tablets", "capsules",
}
_NAME_WORD = re.compile(r"[a-z]+")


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


def _tag_words(tags: Any) -> list[str]:
    if isinstance(tags, str):
        tags = [tags]
    if not isinstance(tags, list):
        return []
    return [tag.lower().split(":", 1)[-1] for tag in tags if isinstance(tag, str)]


def _tag_has(tag: str, words: tuple[str, ...]) -> bool:
    """Whether [tag] holds one of [words] as a whole word or its plural:
    "colas" in "en:colas", but not "sweet" in "sweetened-beverages"."""
    parts = tag.split("-")
    for word in words:
        if "-" in word:
            if word in tag:
                return True
        elif any(part in (word, f"{word}s", f"{word}es") for part in parts):
            return True
    return False


def is_drink_category(categories: Any) -> bool:
    """Whether a list of tags, such as categories_tags, says the product is
    drunk. A dry tag anywhere, such as "instant-coffees", wins."""
    # Umbrella groups such as "plant-based-foods-and-beverages" hold crisps
    # as much as juice, so they say nothing either way.
    tags = [tag for tag in _tag_words(categories) if "foods" not in tag.split("-")]
    if any(_tag_has(tag, _DRY_FORM_WORDS) for tag in tags):
        return False
    return any(
        _tag_has(tag, _DRINK_TAG_WORDS) and not _tag_has(tag, _DRY_WORDS)
        for tag in tags
    )


def _name_says_drink(name: Any) -> bool:
    if not isinstance(name, str):
        return False
    words = set(_NAME_WORD.findall(name.lower()))
    return bool(words & _DRINK_NAME_WORDS) and not words & _DRY_NAME_WORDS


def measure_unit(product: dict[str, Any]) -> str:
    """ "ml" for a drink, "g" for everything else.

    Open Food Facts fills in "g" as a default all over, even for a can of
    cola, so any sign of volume wins: a pack, serving or unit in ml, cl or
    l, or a drink category or food group. Only then do weights count, and
    last of all the name ("Orange Juice") for products with little else.
    """
    def text(key: str) -> str | None:
        value = product.get(key)
        return value if isinstance(value, str) else None

    amounts = [parse_amount(text(key)) for key in ("quantity", "serving_size")]
    units = [_unit_word(product.get(key)) for key in ("product_quantity_unit", "serving_quantity_unit")]
    if any(amount and amount[1] == "ml" for amount in amounts) or "ml" in units:
        return "ml"

    tags = [
        *_tag_words(product.get("categories_tags")),
        *_tag_words(product.get("food_groups_tags")),
        *_tag_words(product.get("pnns_groups_1")),
    ]
    if is_drink_category(tags):
        return "ml"
    if tags or any(amounts) or any(units):
        return "g"
    name = text("product_name_en") or text("product_name") or text("generic_name")
    return "ml" if _name_says_drink(name) else "g"


def pack_size(product: dict[str, Any], unit: str) -> float | None:
    """One item of the pack in [unit]: 330 for a can, or for each can of a
    "6 x 330 ml" multipack. None when unknown or in a different unit."""
    quantity = product.get("quantity")
    amount = parse_amount(quantity if isinstance(quantity, str) else None)
    if amount and amount[1] == unit and 0 < amount[0] <= 100000:
        return round(amount[0], 1)
    return None
