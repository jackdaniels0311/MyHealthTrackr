import json
import os
import re
import socket
import threading
import time
from collections import OrderedDict
from dataclasses import dataclass
from typing import Any
from urllib import error, parse, request

from ..schemas import (
    FoodAllergenInfo,
    FoodLookupResult,
    FoodNutrients,
    FoodSearchResult,
)
from .food_units import measure_unit, pack_size, parse_amount

_OPEN_FOOD_FACTS_API_BASE = "https://world.openfoodfacts.org"
# Search-a-licious, the full-text search Open Food Facts recommends for new
# apps. The legacy /cgi/search.pl now often answers anonymous requests with a
# login page or a 503.
_OPEN_FOOD_FACTS_SEARCH_BASE = "https://search.openfoodfacts.org"
_DEFAULT_COUNTRY_TAG = "en:united-kingdom"
_PRODUCT_FIELDS = ",".join(
    [
        "code",
        "product_name",
        "product_name_en",
        "generic_name",
        "generic_name_en",
        "brands",
        "quantity",
        "serving_size",
        "serving_quantity",
        "serving_quantity_unit",
        "product_quantity",
        "product_quantity_unit",
        "categories_tags",
        "food_groups_tags",
        "pnns_groups_1",
        "image_front_small_url",
        "image_small_url",
        "nutriments",
        "lang",
        "allergens_tags",
        "traces_tags",
        "ingredients_text",
        "ingredients_text_en",
    ]
)


class OpenFoodFactsError(Exception):
    """Raised when Open Food Facts could not be queried successfully."""


class _TtlCache:
    """A small thread-safe LRU cache whose entries expire after ttl seconds.

    Open Food Facts allows 10 searches a minute per IP and every user shares
    the API server's IP, so repeated searches are served from here.
    """

    def __init__(self, max_entries: int):
        self._max_entries = max_entries
        self._entries: OrderedDict[Any, tuple[float, Any]] = OrderedDict()
        self._lock = threading.Lock()

    def get(self, key: Any) -> Any | None:
        with self._lock:
            entry = self._entries.get(key)
            if entry is None:
                return None
            expires_at, value = entry
            if expires_at < time.monotonic():
                del self._entries[key]
                return None
            self._entries.move_to_end(key)
            return value

    def set(self, key: Any, value: Any, ttl_seconds: float) -> None:
        if ttl_seconds <= 0:
            return
        with self._lock:
            self._entries[key] = (time.monotonic() + ttl_seconds, value)
            self._entries.move_to_end(key)
            while len(self._entries) > self._max_entries:
                self._entries.popitem(last=False)

    def clear(self) -> None:
        with self._lock:
            self._entries.clear()


_search_cache = _TtlCache(max_entries=500)
_product_cache = _TtlCache(max_entries=2000)


@dataclass(frozen=True)
class OpenFoodFactsConfig:
    api_base_url: str = os.getenv("OPEN_FOOD_FACTS_API_BASE_URL", _OPEN_FOOD_FACTS_API_BASE)
    search_base_url: str = os.getenv(
        "OPEN_FOOD_FACTS_SEARCH_BASE_URL", _OPEN_FOOD_FACTS_SEARCH_BASE
    )
    # Only products sold in this country are searched. Empty searches everywhere.
    country_tag: str = os.getenv("OPEN_FOOD_FACTS_COUNTRY", _DEFAULT_COUNTRY_TAG)
    search_cache_seconds: float = float(
        os.getenv("OPEN_FOOD_FACTS_SEARCH_CACHE_SECONDS", str(6 * 60 * 60))
    )
    product_cache_seconds: float = float(
        os.getenv("OPEN_FOOD_FACTS_PRODUCT_CACHE_SECONDS", str(24 * 60 * 60))
    )
    user_agent: str = os.getenv(
        "OPEN_FOOD_FACTS_USER_AGENT",
        "MyHealthTrackr/0.1 (openfoodfacts-integration)",
    )
    timeout_seconds: float = float(os.getenv("OPEN_FOOD_FACTS_TIMEOUT_SECONDS", "8"))
    max_retries: int = int(os.getenv("OPEN_FOOD_FACTS_MAX_RETRIES", "2"))
    retry_delay_seconds: float = float(os.getenv("OPEN_FOOD_FACTS_RETRY_DELAY_SECONDS", "0.35"))


class OpenFoodFactsService:
    def __init__(self, config: OpenFoodFactsConfig | None = None):
        self._config = config or OpenFoodFactsConfig()

    def lookup_product(self, barcode: str) -> FoodLookupResult:
        cached = _product_cache.get(barcode)
        if cached is not None:
            return cached.model_copy(deep=True)

        payload = self._fetch_json(
            f"/api/v2/product/{barcode}.json",
            {"fields": _PRODUCT_FIELDS},
        )

        status = payload.get("status")
        product = payload.get("product")
        if status != 1 or not isinstance(product, dict):
            raise LookupError("No Open Food Facts product was found for that barcode.")

        result = FoodLookupResult.model_validate(self._normalize_product(product, barcode))
        _product_cache.set(barcode, result, self._config.product_cache_seconds)
        return result.model_copy(deep=True)

    def search_products(self, query: str, page_size: int = 10) -> list[FoodSearchResult]:
        cache_key = (" ".join(query.lower().split()), page_size, self._config.country_tag)
        cached = _search_cache.get(cache_key)
        if cached is not None:
            return [result.model_copy(deep=True) for result in cached]

        # Ask for more than we show: entries without calories or with
        # implausible values, and duplicates, are dropped below.
        fetch_size = min(max(page_size * 3, 20), 50)
        try:
            products = self._search_a_licious(query, fetch_size)
        except OpenFoodFactsError as primary_error:
            try:
                products = self._legacy_search(query, fetch_size)
            except OpenFoodFactsError:
                raise primary_error

        results = self._rank_results(self._normalize_products(products))[:page_size]
        _search_cache.set(cache_key, results, self._config.search_cache_seconds)
        return [result.model_copy(deep=True) for result in results]

    def _search_a_licious(self, query: str, page_size: int) -> list[Any]:
        terms = _search_terms(query)
        if not terms:
            return []

        lucene_query = terms
        if self._config.country_tag:
            lucene_query = f'{terms} countries:"{self._config.country_tag}"'

        payload = self._fetch_json(
            "/search",
            {
                "q": lucene_query,
                "langs": "en",
                "page_size": page_size,
                "fields": _PRODUCT_FIELDS,
            },
            base_url=self._config.search_base_url,
        )
        if payload.get("errors"):
            raise OpenFoodFactsError("Open Food Facts search rejected the query.")

        hits = payload.get("hits")
        return hits if isinstance(hits, list) else []

    def _legacy_search(self, query: str, page_size: int) -> list[Any]:
        params: dict[str, Any] = {
            "search_terms": query,
            "search_simple": 1,
            "action": "process",
            "json": 1,
            "page_size": page_size,
            "fields": _PRODUCT_FIELDS,
        }
        if self._config.country_tag:
            params.update(
                {
                    "tagtype_0": "countries",
                    "tag_contains_0": "contains",
                    "tag_0": self._config.country_tag,
                }
            )
        payload = self._fetch_json("/cgi/search.pl", params)
        products = payload.get("products")
        return products if isinstance(products, list) else []

    def _rank_results(self, results: list[FoodSearchResult]) -> list[FoodSearchResult]:
        """Drops unusable entries and duplicates, then nudges complete ones up.

        The upstream relevance order is kept as the main signal: each missing
        macro or serving size costs a result about two places.
        """
        seen: set[tuple[str, str, int]] = set()
        scored: list[tuple[float, FoodSearchResult]] = []
        for position, result in enumerate(results):
            nutrients = result.nutrients
            if not _has_plausible_calories(nutrients):
                continue

            key = (
                _normalize_text(result.name),
                _normalize_text(result.brand or ""),
                round(nutrients.calories_per_100g or 0),
            )
            if key in seen:
                continue
            seen.add(key)

            completeness = sum(
                value is not None
                for value in (
                    nutrients.protein_per_100g,
                    nutrients.carbs_per_100g,
                    nutrients.fat_per_100g,
                    result.serving_quantity,
                )
            )
            scored.append((position - 2 * completeness, result))

        scored.sort(key=lambda item: item[0])
        return [result for _, result in scored]

    def _fetch_json(
        self,
        path: str,
        query: dict[str, Any] | None = None,
        base_url: str | None = None,
    ) -> dict[str, Any]:
        url = self._build_url(path, query, base_url)
        attempts = self._config.max_retries + 1
        body: str | None = None

        for attempt in range(attempts):
            req = request.Request(
                url,
                headers={
                    "Accept": "application/json",
                    "User-Agent": self._config.user_agent,
                },
                method="GET",
            )

            try:
                with request.urlopen(req, timeout=self._config.timeout_seconds) as response:
                    body = response.read().decode("utf-8")
                break
            except error.HTTPError as exc:
                if exc.code == 400 and base_url is not None:
                    raise OpenFoodFactsError(
                        "Open Food Facts search rejected the query."
                    ) from exc
                if exc.code == 404:
                    raise LookupError("No Open Food Facts product was found.") from exc
                if self._should_retry_http_error(exc.code, attempt, attempts):
                    self._sleep_before_retry(attempt)
                    continue
                raise OpenFoodFactsError(
                    f"Open Food Facts returned an HTTP {exc.code} response."
                ) from exc
            except (error.URLError, TimeoutError, socket.timeout) as exc:
                if attempt < attempts - 1:
                    self._sleep_before_retry(attempt)
                    continue
                raise OpenFoodFactsError("Open Food Facts could not be reached.") from exc

        if body is None:
            raise OpenFoodFactsError("Open Food Facts could not be reached.")

        try:
            payload = json.loads(body)
        except json.JSONDecodeError as exc:
            # e.g. the "please sign in" page the legacy search now serves.
            raise OpenFoodFactsError("Open Food Facts returned invalid JSON.") from exc

        if not isinstance(payload, dict):
            raise OpenFoodFactsError("Open Food Facts returned an unexpected response shape.")

        return payload

    def _should_retry_http_error(self, status_code: int, attempt: int, attempts: int) -> bool:
        return status_code >= 500 and attempt < attempts - 1

    def _sleep_before_retry(self, attempt: int) -> None:
        delay = self._config.retry_delay_seconds * (attempt + 1)
        time.sleep(delay)

    def _build_url(
        self,
        path: str,
        query: dict[str, Any] | None = None,
        base_url: str | None = None,
    ) -> str:
        normalized_base = (base_url or self._config.api_base_url).rstrip("/")
        normalized_path = path if path.startswith("/") else f"/{path}"
        if not query:
            return f"{normalized_base}{normalized_path}"

        query_string = parse.urlencode(
            {key: value for key, value in query.items() if value is not None}
        )
        return f"{normalized_base}{normalized_path}?{query_string}"

    def _normalize_product(self, product: dict[str, Any], barcode: str) -> dict[str, Any]:
        nutriments = product.get("nutriments")
        nutriments_map = nutriments if isinstance(nutriments, dict) else {}

        image_url = self._read_str(product.get("image_front_small_url")) or self._read_str(
            product.get("image_small_url")
        )
        unit = measure_unit(product)
        pack = pack_size(product, unit)
        serving = self._serving_quantity(product, unit)
        # Many drinks give "100 ml" as the serving only because the label
        # is per 100 ml. A single can or bottle is the real portion.
        if unit == "ml" and serving == 100 and pack is not None and 100 < pack <= 750:
            serving = pack

        return {
            "source": "open_food_facts",
            "source_id": barcode,
            "barcode": barcode,
            "name": self._read_product_name(product) or "Unknown product",
            "brand": self._read_brands(product.get("brands")),
            "quantity": self._read_str(product.get("quantity")),
            "serving_size": self._read_str(product.get("serving_size")),
            "serving_quantity": serving,
            "serving_unit": unit,
            "unit": unit,
            "pack_size": pack,
            "image_url": image_url,
            "allergen_info": self._read_allergen_info(product),
            "nutrients": FoodNutrients(
                calories_per_100g=self._read_float(
                    nutriments_map.get("energy-kcal_100g")
                    or nutriments_map.get("energy-kcal_value")
                ),
                protein_per_100g=self._read_float(nutriments_map.get("proteins_100g")),
                carbs_per_100g=self._read_float(
                    nutriments_map.get("carbohydrates_100g")
                ),
                fat_per_100g=self._read_float(nutriments_map.get("fat_100g")),
                fibre_per_100g=self._read_float(nutriments_map.get("fiber_100g")),
                sugar_per_100g=self._read_float(nutriments_map.get("sugars_100g")),
                calories_per_serving=self._read_float(
                    nutriments_map.get("energy-kcal_serving")
                ),
                protein_per_serving=self._read_float(
                    nutriments_map.get("proteins_serving")
                ),
                carbs_per_serving=self._read_float(
                    nutriments_map.get("carbohydrates_serving")
                ),
                fat_per_serving=self._read_float(nutriments_map.get("fat_serving")),
                fibre_per_serving=self._read_float(nutriments_map.get("fiber_serving")),
                sugar_per_serving=self._read_float(nutriments_map.get("sugars_serving")),
            ),
        }

    def _normalize_products(self, products: list[Any]) -> list[FoodSearchResult]:
        results: list[FoodSearchResult] = []
        for product in products:
            if not isinstance(product, dict):
                continue

            barcode = self._read_str(product.get("code"))
            name = self._read_product_name(product)
            if not barcode or not name:
                continue

            try:
                results.append(
                    FoodSearchResult.model_validate(
                        self._normalize_product(product, barcode)
                    )
                )
            except ValueError:
                # One malformed entry shouldn't sink the whole search.
                continue

        return results

    def _serving_quantity(self, product: dict[str, Any], unit: str) -> float | None:
        """One serving in [unit], from the numeric field or else the label
        text, such as 330 for "1 can (330 ml)". Implausible values, such as 0
        for "1 portion", are dropped so the app falls back to a default."""
        # A drink labelled "250 g" means 250 ml: Open Food Facts often
        # fills in g as the unit, and counts 1 ml as 1 g anyway.
        value = self._read_float(product.get("serving_quantity"))
        own_unit = self._read_str(product.get("serving_quantity_unit"))
        if value is not None and own_unit is not None:
            parsed = parse_amount(f"{value} {own_unit}")
            value = parsed[0] if parsed else None
        if value is None or value <= 0:
            parsed = parse_amount(self._read_str(product.get("serving_size")))
            value = parsed[0] if parsed else None
        if value is None or value < 1 or value > 2000:
            return None
        return round(value, 1)

    def _read_allergen_info(self, product: dict[str, Any]) -> FoodAllergenInfo:
        english = self._read_ingredients(product.get("ingredients_text_en"))
        main = self._read_ingredients(product.get("ingredients_text"))
        if english is None and self._read_str(product.get("lang")) == "en":
            english = main
        return FoodAllergenInfo(
            declared=_read_tags(product.get("allergens_tags")),
            traces=_read_tags(product.get("traces_tags")),
            ingredients=english or main,
            ingredients_in_english=english is not None,
        )

    def _read_ingredients(self, value: Any) -> str | None:
        if isinstance(value, dict):
            # Search can return a text per language.
            value = value.get("en") or value.get("main")
        return self._read_str(value) if isinstance(value, str) else None

    def _read_brands(self, value: Any) -> str | None:
        if isinstance(value, list):
            # Search-a-licious returns tags such as "xx:heinz".
            names = []
            for item in value:
                text = self._read_str(item)
                if not text:
                    continue
                if len(text) > 3 and text[2] == ":":
                    text = text[3:]
                if text not in names:
                    names.append(text)
            return ", ".join(names)[:255] or None
        text = self._read_str(value)
        return text[:255] if text else None

    def _read_product_name(self, product: dict[str, Any]) -> str | None:
        name = (
            self._read_str(product.get("product_name_en"))
            or self._read_str(product.get("product_name"))
            or self._read_str(product.get("generic_name_en"))
            or self._read_str(product.get("generic_name"))
        )
        return name[:255] if name else None

    def _read_str(self, value: Any) -> str | None:
        if value is None:
            return None

        text = str(value).strip()
        return text or None

    def _read_float(self, value: Any) -> float | None:
        if value is None or value == "":
            return None

        if isinstance(value, (int, float)):
            return float(value)

        text = str(value).strip().replace(",", ".")
        try:
            return float(text)
        except ValueError:
            return None


def _read_tags(value: Any) -> list[str]:
    """Plain names from tags such as "en:sesame-seeds"."""
    if isinstance(value, str):
        value = value.split(",")
    if not isinstance(value, list):
        return []
    names = [
        str(tag).strip().split(":", 1)[-1].replace("-", " ").strip()
        for tag in value
        if tag is not None
    ]
    return [name for name in names if name]


_SEARCH_TERM_PATTERN = re.compile(r"[^\w\s'.]+", re.UNICODE)
_LUCENE_OPERATORS = {"and", "or", "not", "to"}


def _search_terms(query: str) -> str:
    """Turns what the user typed into plain words Search-a-licious accepts.

    Quotes, brackets, colons and the like are query syntax there and make it
    answer 400, so they become spaces.
    """
    cleaned = _SEARCH_TERM_PATTERN.sub(" ", query)
    words = []
    for word in cleaned.split():
        word = word.strip(".")
        if not word:
            continue
        # Upper-case AND/OR/NOT are operators; lower case keeps them as words.
        if word.lower() in _LUCENE_OPERATORS:
            word = word.lower()
        words.append(word)
    return " ".join(words)


def _normalize_text(value: str) -> str:
    return " ".join(re.sub(r"[^\w\s]", "", value.lower()).split())


def _has_plausible_calories(nutrients: FoodNutrients) -> bool:
    calories = nutrients.calories_per_100g
    if calories is None or calories < 0 or calories > 900:
        return False

    macros = (nutrients.protein_per_100g, nutrients.carbs_per_100g, nutrients.fat_per_100g)
    if any(value is None for value in macros):
        return True

    protein, carbs, fat = macros
    estimate = 4 * protein + 4 * carbs + 9 * fat
    if estimate < 25:
        # Drinks (alcohol has no macro), vegetables and the like: too little
        # to judge by.
        return True
    # Fibre, alcohol and polyols explain modest gaps. kJ typed as kcal (about
    # 4.2 times too high) or calories with half the label missing don't.
    return 0.6 * estimate - 10 <= calories <= 2.5 * estimate + 25
