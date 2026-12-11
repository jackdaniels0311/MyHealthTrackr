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


@dataclass(frozen=True)
class _GenericFood:
    code: str
    name: str
    words: tuple[str, ...]
    # The words before the first comma: "Eggs" in "Eggs, chicken, whole, raw".
    head_words: frozenset[str]
    nutrients: FoodNutrients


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
        return FoodSearchResult(
            source="uk_generic",
            source_id=food.code,
            barcode=f"cofid-{food.code}",
            name=food.name,
            nutrients=food.nutrients.model_copy(),
        )
