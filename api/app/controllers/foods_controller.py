from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.orm import Session

from ..core.api_docs import EXTERNAL_FOOD_RESPONSES
from ..core.auth import get_current_user, get_optional_user
from ..database.session import get_db
from ..models import User
from ..schemas import (
    FoodLookupResult,
    FoodSearchResult,
    RestaurantChainInfo,
    RestaurantChainMatch,
)
from ..services.food_allergies import add_allergy_checks
from ..services.generic_foods import GenericFoodService
from ..services.nutrition_labels import find_label_food, label_food_out
from ..services.open_food_facts import OpenFoodFactsError, OpenFoodFactsService
from ..services.restaurant_chains import chain_in_query, filter_chain_products
from ..services.user_food_history import UserFoodHistoryService

router = APIRouter(tags=["Foods"], responses=EXTERNAL_FOOD_RESPONSES)
_food_history_service = UserFoodHistoryService()
# Generic UK foods shown above branded products; a few is enough, since
# "banana" doesn't need ten kinds of banana.
_GENERIC_RESULTS_LIMIT = 3
_SEARCH_UNAVAILABLE = (
    "Food search isn't available right now. Try again in a minute, "
    "or scan the barcode instead."
)


@router.get("/foods/barcode/{barcode}", response_model=FoodLookupResult)
def lookup_food_by_barcode(
    barcode: str,
    db: Session = Depends(get_db),
    current_user: User | None = Depends(get_optional_user),
):
    """Signed-in users get the food they added from its label first, if any, and
    allergy_check for the allergies in their profile."""
    normalized_barcode = normalize_barcode(barcode)
    if current_user is not None:
        saved = find_label_food(db, user_id=current_user.id, barcode=normalized_barcode)
        if saved is not None:
            product = label_food_out(saved)
            add_allergy_checks(db, current_user.id, [product], looked_up=True)
            return product

    try:
        product = OpenFoodFactsService().lookup_product(normalized_barcode)
    except LookupError as exc:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=str(exc)) from exc
    except OpenFoodFactsError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=str(exc),
        ) from exc

    if current_user is not None:
        add_allergy_checks(db, current_user.id, [product], looked_up=True)
    return product


@router.get("/foods/search", response_model=list[FoodSearchResult])
def search_foods(
    q: str = Query(min_length=2, max_length=120),
    page_size: int = Query(default=10, ge=1, le=20),
):
    query = q.strip()
    if len(query) < 2:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Search terms must be at least 2 characters long.",
        )

    return _search_all_sources(query, page_size, [])


@router.get("/foods/restaurant-chain", response_model=RestaurantChainMatch)
def find_restaurant_chain(q: str = Query(default="", max_length=120)):
    """The UK chain a search names ("kfc zinger" -> KFC), with a link to its
    nutrition information, so the app can offer it next to the results."""
    chain = chain_in_query(q)
    if chain is None:
        return RestaurantChainMatch()
    return RestaurantChainMatch(
        chain=RestaurantChainInfo(name=chain.name, nutrition_url=chain.nutrition_url)
    )


@router.get("/users/me/foods/search", response_model=list[FoodSearchResult])
def search_my_foods(
    q: str = Query(default="", max_length=120),
    meal_type: str | None = Query(default=None, min_length=1, max_length=100),
    page_size: int = Query(default=10, ge=1, le=20),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    results = _search_for_user(db, current_user.id, q.strip(), meal_type, page_size)
    return add_allergy_checks(db, current_user.id, results)


def _search_for_user(
    db: Session,
    user_id: int,
    query: str,
    meal_type: str | None,
    page_size: int,
) -> list[FoodSearchResult]:
    if not query:
        # Nothing typed yet: favourites, then recent foods.
        return _food_history_service.quick_foods_for_user(
            db,
            user_id=user_id,
            limit=page_size,
            meal_type=meal_type,
        )

    history_results = _food_history_service.search_for_user(
        db,
        user_id=user_id,
        query=query,
        limit=page_size,
        meal_type=meal_type,
    )

    if len(history_results) >= page_size or len(query) < 2:
        return history_results[:page_size]

    return _search_all_sources(query, page_size, history_results)


def _search_all_sources(
    query: str,
    page_size: int,
    first_results: list[FoodSearchResult],
) -> list[FoodSearchResult]:
    """first_results (the user's own foods), then UK generic foods that match
    closely, then Open Food Facts products, then looser generic matches,
    without repeating a name."""
    combined_results = list(first_results)
    seen_names = {
        _food_history_service.normalize_name(result.name) for result in combined_results
    }

    def add(results: list[FoodSearchResult]) -> None:
        for result in results:
            if len(combined_results) >= page_size:
                return
            normalized_name = _food_history_service.normalize_name(result.name)
            if normalized_name in seen_names:
                continue
            combined_results.append(result)
            seen_names.add(normalized_name)

    generic_foods = GenericFoodService()
    add(generic_foods.search(query, limit=_GENERIC_RESULTS_LIMIT, close_matches_only=True))
    if len(combined_results) >= page_size:
        return combined_results

    try:
        products = OpenFoodFactsService().search_products(query, page_size=page_size)
    except OpenFoodFactsError as exc:
        add(generic_foods.search(query, limit=_GENERIC_RESULTS_LIMIT))
        if combined_results:
            # The user's own foods and generic foods still help while Open
            # Food Facts is down.
            return combined_results
        # Say so instead of returning [], which looked like "no such food".
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=_SEARCH_UNAVAILABLE,
        ) from exc

    chain = chain_in_query(query)
    if chain is not None:
        # "kfc zinger": KFC's own products, not Walkers KFC crisps.
        products = filter_chain_products(products, chain)
    add(products)

    # "Banana split" for "banana": useful, but after the bananas.
    add(generic_foods.search(query, limit=_GENERIC_RESULTS_LIMIT))
    return combined_results


def normalize_barcode(value: str) -> str:
    normalized = "".join(character for character in value if character.isdigit())
    if len(normalized) < 8 or len(normalized) > 32:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Barcode must contain between 8 and 32 digits.",
        )

    return normalized
