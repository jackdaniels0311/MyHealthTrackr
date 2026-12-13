"""Searches the UK's generic foods (CoFID) bundled with the API.

Open Food Facts is good at branded, packaged products but patchy for plain
foods such as a banana, raw chicken breast or boiled rice. CoFID
(McCance and Widdowson's Composition of Foods Integrated Dataset, published by
the UK government) covers those with lab-measured values. The data ships as
app/data/cofid_generic_foods.csv, built by scripts/import_cofid.py, and is
searched in memory: about 2,900 rows, so no database table or network call is
needed.
"""

import csv
import re
import threading
from dataclasses import dataclass
from pathlib import Path

from ..schemas import FoodNutrients, FoodSearchResult

_DATA_FILE = Path(__file__).resolve().parents[1] / "data" / "cofid_generic_foods.csv"
_WORD_PATTERN = re.compile(r"[a-z0-9]+")

# Everyday forms and plain cooking methods cost little, so a plain search
# ("chicken breast") prefers them over, say, "chicken breast, coated, baked".
_PREFERRED_WORDS = {
    "raw", "flesh", "only", "average", "boiled", "fresh", "whole", "plain",
    "grilled", "steamed", "baked", "roasted", "pasteurised", "meat", "skin",
    "white", "peeled", "eating", "chicken", "semi", "skimmed",
}
# Joining words that say nothing about the food.
_IGNORED_WORDS = {"in", "with", "without", "and", "of", "unsalted", "water"}
# CoFID also lists some foods per 100 g weighed with their skin, stones or
# bones. Those figures would be wrong for anyone weighing the edible part.
_EXCLUDED_PHRASES = ("weighed with",)


# CoFID food groups that are drunk, so they are logged in ml: milks (BA..),
# fruit juices (FC), coffee and tea (P, PAC), soft drinks (PC..), juices (PE)
# and alcohol (Q..).
_DRINK_GROUP_PREFIXES = ("BA", "FC", "PAC", "PC", "PE", "Q")
_DRINK_GROUPS = {"BC", "P"}
# ...except these, which are measured by weight.
_DRY_DRINK_WORDS = ("powder", "dried", "condensed", "evaporated", "concentrate", "milkshake, thick")

# A typical portion for everyday foods, as (name start, amount, label). The
# first match wins, so the more specific names come first. Amounts follow the
# Food Standards Agency's typical portion sizes, rounded.
_PORTIONS: tuple[tuple[str, float, str], ...] = (
    ("bananas", 100, "1 medium banana"),
    ("apples, eating", 110, "1 medium apple"),
    ("pears", 150, "1 medium pear"),
    ("oranges", 160, "1 medium orange"),
    ("satsumas", 70, "1 satsuma"),
    ("clementines", 60, "1 clementine"),
    ("kiwi", 60, "1 kiwi fruit"),
    ("peaches", 110, "1 peach"),
    ("plums", 55, "1 plum"),
    ("grapes", 80, "a handful"),
    ("strawberries", 80, "a handful"),
    ("blueberries", 80, "a handful"),
    ("raspberries", 80, "a handful"),
    ("avocado", 75, "half an avocado"),
    ("tomatoes", 85, "1 medium tomato"),
    ("carrots", 80, "1 portion"),
    ("broccoli", 80, "1 portion"),
    ("peas", 80, "1 portion"),
    ("eggs, chicken, white", 33, "white of 1 egg"),
    ("eggs, chicken, yolk", 17, "yolk of 1 egg"),
    ("eggs, chicken", 50, "1 medium egg"),
    ("bread, pitta", 60, "1 pitta"),
    ("bread, naan", 130, "1 naan"),
    ("bread,", 36, "1 slice"),
    ("butter", 10, "for 1 slice"),
    ("cheese, cheddar", 30, "1 portion"),
    ("yogurt", 125, "1 pot"),
    ("porridge oats", 40, "1 bowl"),
    ("rice, white, boiled", 180, "1 portion"),
    ("rice, brown, boiled", 180, "1 portion"),
    ("pasta, ", 230, "1 portion, cooked"),
    ("potatoes, new", 175, "1 portion"),
    ("chicken, breast", 130, "1 breast"),
    # Drinks, in ml.
    ("milk", 200, "a glass"),
    ("beer", 568, "a pint"),
    ("lager", 568, "a pint"),
    ("cider", 568, "a pint"),
    ("wine", 175, "a medium glass"),
    ("spirits", 25, "a single measure"),
    ("port", 50, "a glass"),
    ("sherry", 50, "a glass"),
    ("cola", 330, "a can"),
    ("lemonade", 330, "a can"),
    ("energy drink", 250, "a can"),
    ("coffee, infusion", 260, "a mug"),
    ("coffee, cappuccino", 260, "a mug"),
    ("tea, ", 260, "a mug"),
)
# Undiluted squash is drunk a little at a time.
_UNDILUTED_PORTION = (50.0, "for 1 glass, diluted")
_DEFAULT_DRINK_PORTION = (250.0, "a glass")


def _is_drink(group: str, name: str) -> bool:
    lowered = name.lower()
    if any(word in lowered for word in _DRY_DRINK_WORDS):
        return False
    if group in _DRINK_GROUPS or group.startswith(_DRINK_GROUP_PREFIXES):
        return True
    # Tea and coffee made up as drinks, among the powders in PAA.
    return group == "PAA" and "infusion" in lowered


def _portion(name: str, is_drink: bool) -> tuple[float, str] | None:
    lowered = name.lower()
    if "dried" in lowered or "powder" in lowered:
        return None
    if is_drink and "undiluted" in lowered:
        return _UNDILUTED_PORTION
    for start, amount, label in _PORTIONS:
        if lowered.startswith(start):
            return amount, label
    return _DEFAULT_DRINK_PORTION if is_drink else None


@dataclass(frozen=True)
class _GenericFood:
    code: str
    name: str
    words: tuple[str, ...]
    # The words before the first comma: "Eggs" in "Eggs, chicken, whole, raw".
    head_words: frozenset[str]
    nutrients: FoodNutrients
    is_drink: bool = False


def _stem(word: str) -> str:
    """A rough plural stem, so "bananas" matches "banana" and "berries" "berry"."""
    if len(word) > 4 and word.endswith("ies"):
        return word[:-3] + "y"
    if len(word) > 4 and word.endswith(("oes", "ches", "shes", "sses")):
        return word[:-2]
    if len(word) > 3 and word.endswith("s") and not word.endswith("ss"):
        return word[:-1]
    return word


def _words(text: str) -> list[str]:
    return [_stem(word) for word in _WORD_PATTERN.findall(text.lower())]


def _float(value: str | None) -> float | None:
    if value is None or not value.strip():
        return None
    try:
        return float(value)
    except ValueError:
        return None


class GenericFoodService:
    _foods: list[_GenericFood] | None = None
    _lock = threading.Lock()

    def __init__(self, data_file: Path | None = None):
        self._data_file = data_file

    def search(
        self, query: str, limit: int = 3, *, close_matches_only: bool = False
    ) -> list[FoodSearchResult]:
        """close_matches_only keeps foods whose name starts with what was
        typed: "Bananas, flesh only" for "banana", not "Banana split"."""
        query_words = set(_words(query))
        if not query_words or limit <= 0:
            return []

        scored: list[tuple[float, int, _GenericFood]] = []
        for food in self._load():
            name_words = set(food.words)
            if not query_words <= name_words:
                continue
            extra = name_words - query_words - _IGNORED_WORDS
            # Fewer unrelated words first. A name that starts with exactly
            # what was typed ("Eggs, ..." for "egg", not "Egg fu yung") wins.
            score = len(extra - _PREFERRED_WORDS) + 0.3 * len(extra & _PREFERRED_WORDS)
            if not food.head_words <= query_words:
                if close_matches_only:
                    continue
                score += 2
            scored.append((score, len(food.name), food))

        scored.sort(key=lambda item: (item[0], item[1]))
        return [self._to_result(food) for _, _, food in scored[:limit]]

    def _load(self) -> list[_GenericFood]:
        if self._data_file is not None:
            return self._read(self._data_file)
        cls = type(self)
        if cls._foods is None:
            with cls._lock:
                if cls._foods is None:
                    cls._foods = self._read(_DATA_FILE)
        return cls._foods

    @staticmethod
    def _read(path: Path) -> list[_GenericFood]:
        if not path.exists():
            return []
        foods: list[_GenericFood] = []
        with path.open(newline="", encoding="utf-8") as handle:
            for row in csv.DictReader(handle):
                code = (row.get("food_code") or "").strip()
                name = " ".join((row.get("name") or "").split())
                calories = _float(row.get("calories"))
                if not code or not name or calories is None:
                    continue
                if any(phrase in name.lower() for phrase in _EXCLUDED_PHRASES):
                    continue
                foods.append(
                    _GenericFood(
                        code=code,
                        name=name[:255],
                        words=tuple(_words(name)),
                        head_words=frozenset(_words(name.split(",")[0])),
                        is_drink=_is_drink((row.get("group") or "").strip().upper(), name),
                        nutrients=FoodNutrients(
                            calories_per_100g=calories,
                            protein_per_100g=_float(row.get("protein")),
                            carbs_per_100g=_float(row.get("carbs")),
                            fat_per_100g=_float(row.get("fat")),
                            fibre_per_100g=_float(row.get("fibre")),
                            sugar_per_100g=_float(row.get("sugar")),
                        ),
                    )
                )
        return foods

    @staticmethod
    def _to_result(food: _GenericFood) -> FoodSearchResult:
        unit = "ml" if food.is_drink else "g"
        portion = _portion(food.name, food.is_drink)
        return FoodSearchResult(
            source="uk_generic",
            source_id=food.code,
            barcode=f"cofid-{food.code}",
            name=food.name,
            serving_size=(
                f"{portion[1]} ({portion[0]:g} {unit})" if portion else None
            ),
            serving_quantity=portion[0] if portion else None,
            serving_unit=unit if portion else None,
            unit=unit,
            nutrients=food.nutrients.model_copy(),
        )
