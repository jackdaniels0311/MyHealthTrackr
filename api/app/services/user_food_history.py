from __future__ import annotations

from datetime import datetime, timezone
from decimal import Decimal

from sqlalchemy import and_, case, func, select
from sqlalchemy.orm import Session

from ..models import FoodLog, MealItem, MealLog, UserFoodItem
from ..schemas import FoodNutrients, FoodSearchResult


# Names that are logged as diary entries but are not real foods, so they are
# kept out of the personal food history (and out of the recent foods list).
EXCLUDED_HISTORY_NAMES = frozenset({"water", "quick add"})


class UserFoodHistoryService:
    def sync_history_entry(
        self,
        db: Session,
        *,
        user_id: int,
        normalized_name: str,
        meal_type: str,
    ) -> None:
        normalized_name = self.normalize_name(normalized_name)
        normalized_meal_type = self.normalize_meal_type(meal_type)
        if (
            not normalized_name
            or normalized_name in EXCLUDED_HISTORY_NAMES
            or not normalized_meal_type
        ):
            return

        history_item = db.scalar(
            select(UserFoodItem).where(
                UserFoodItem.user_id == user_id,
                UserFoodItem.normalized_name == normalized_name,
                UserFoodItem.meal_type == normalized_meal_type,
            )
        )

        count_statement = (
            select(func.count(MealItem.meal_item_id))
            .select_from(MealItem)
            .join(MealLog, MealItem.meal_log_id == MealLog.meal_log_id)
            .join(FoodLog, MealLog.food_log_id == FoodLog.food_log_id)
            .where(
                FoodLog.user_id == user_id,
                MealLog.meal_type == normalized_meal_type,
                func.lower(func.trim(MealItem.meal_name)) == normalized_name,
            )
        )
        matching_count = db.scalar(count_statement) or 0

        if matching_count == 0:
            # A favourite stays listed (with its last portion) even when every
            # diary entry it came from has been deleted.
            if history_item is not None and not history_item.is_favourite:
                db.delete(history_item)
            return

        latest_item = db.execute(
            select(MealItem)
            .join(MealLog, MealItem.meal_log_id == MealLog.meal_log_id)
            .join(FoodLog, MealLog.food_log_id == FoodLog.food_log_id)
            .where(
                FoodLog.user_id == user_id,
                MealLog.meal_type == normalized_meal_type,
                func.lower(func.trim(MealItem.meal_name)) == normalized_name,
            )
            .order_by(MealItem.meal_logged_at.desc().nullslast(), MealItem.meal_item_id.desc())
            .limit(1)
        ).scalar_one()

        if history_item is None:
            history_item = UserFoodItem(
                user_id=user_id,
                normalized_name=normalized_name,
                meal_type=normalized_meal_type,
                is_favourite=self._is_favourite_name(
                    db, user_id=user_id, normalized_name=normalized_name
                ),
            )
            db.add(history_item)

        history_item.meal_name = latest_item.meal_name.strip()
        history_item.meal_type = normalized_meal_type
        history_item.serving_size = latest_item.serving_size
        history_item.serving_unit = latest_item.serving_unit
        history_item.quantity = latest_item.quantity
        history_item.calories = latest_item.calories
        history_item.protein = latest_item.protein
        history_item.carbs = latest_item.carbs
        history_item.fat = latest_item.fat
        history_item.fibre = latest_item.fibre
        history_item.sugar = latest_item.sugar
        history_item.times_logged = matching_count
        history_item.last_logged_at = (
            latest_item.meal_logged_at
            or latest_item.meal_log.meal_logged_at
            or latest_item.meal_log.food_log.log_date
            or datetime.now(timezone.utc)
        )

    def sync_history_entries(
        self,
        db: Session,
        *,
        user_id: int,
        names: set[str],
        meal_type: str | None,
    ) -> None:
        normalized_meal_type = self.normalize_meal_type(meal_type)
        if not normalized_meal_type:
            return

        for name in names:
            normalized_name = self.normalize_name(name)
            if not normalized_name or normalized_name in EXCLUDED_HISTORY_NAMES:
                continue
            self.sync_history_entry(
                db,
                user_id=user_id,
                normalized_name=normalized_name,
                meal_type=normalized_meal_type,
            )

    def quick_foods_for_user(
        self,
        db: Session,
        *,
        user_id: int,
        limit: int,
        meal_type: str | None = None,
    ) -> list[FoodSearchResult]:
        """The list shown before the user types anything.

        Favourites come first, from any meal (one entry per food, preferring
        the one logged in [meal_type]). Then the most recent foods for
        [meal_type], topped up with recent foods from other meals when that
        meal has few of its own.
        """
        normalized_meal_type = self.normalize_meal_type(meal_type)
        items = db.execute(
            select(UserFoodItem)
            .where(UserFoodItem.user_id == user_id)
            .order_by(
                UserFoodItem.last_logged_at.desc(),
                UserFoodItem.user_food_item_id.desc(),
            )
        ).scalars().all()

        def prefer_this_meal(item: UserFoodItem) -> int:
            return 0 if item.meal_type == normalized_meal_type else 1

        favourites: dict[str, UserFoodItem] = {}
        for item in sorted(
            (item for item in items if item.is_favourite), key=prefer_this_meal
        ):
            favourites.setdefault(item.normalized_name, item)
        ordered_favourites = sorted(
            favourites.values(),
            key=lambda item: (item.meal_name.lower(), item.user_food_item_id),
        )

        seen = set(favourites)
        recents: list[UserFoodItem] = []
        # This meal's own foods first, then other meals' to fill the list.
        for item in sorted(items, key=prefer_this_meal):
            if item.normalized_name in seen:
                continue
            seen.add(item.normalized_name)
            recents.append(item)

        results = [*ordered_favourites, *recents][:limit]
        return [self.to_search_result(item) for item in results]

    def favourites_for_user(
        self, db: Session, *, user_id: int
    ) -> list[FoodSearchResult]:
        """Every starred food, once each (its most recent meal), by name."""
        items = db.execute(
            select(UserFoodItem)
            .where(
                UserFoodItem.user_id == user_id,
                UserFoodItem.is_favourite.is_(True),
            )
            .order_by(
                UserFoodItem.last_logged_at.desc(),
                UserFoodItem.user_food_item_id.desc(),
            )
        ).scalars().all()
        favourites: dict[str, UserFoodItem] = {}
        for item in items:
            favourites.setdefault(item.normalized_name, item)
        ordered = sorted(
            favourites.values(),
            key=lambda item: (item.meal_name.lower(), item.user_food_item_id),
        )
        return [self.to_search_result(item) for item in ordered]

    def add_favourite(
        self,
        db: Session,
        *,
        user_id: int,
        meal_name: str,
        meal_type: str,
        serving_size: int | None,
        quantity: float,
        nutrients: dict[str, float | None],
        serving_unit: str | None = None,
    ) -> UserFoodItem | None:
        """Star a food from search. If the user has logged it before, that
        history entry is starred; otherwise a new one is kept with the given
        portion so it can be logged in one tap."""
        display_name = " ".join(meal_name.split())
        normalized_name = self.normalize_name(display_name)
        normalized_meal_type = self.normalize_meal_type(meal_type)
        if (
            not normalized_name
            or normalized_name in EXCLUDED_HISTORY_NAMES
            or not normalized_meal_type
        ):
            return None

        existing = db.execute(
            select(UserFoodItem).where(
                UserFoodItem.user_id == user_id,
                UserFoodItem.normalized_name == normalized_name,
            )
        ).scalars().all()
        if existing:
            for item in existing:
                item.is_favourite = True
            db.flush()
            return next(
                (item for item in existing if item.meal_type == normalized_meal_type),
                existing[0],
            )

        item = UserFoodItem(
            user_id=user_id,
            meal_name=display_name,
            normalized_name=normalized_name,
            meal_type=normalized_meal_type,
            serving_size=serving_size,
            serving_unit=_stored_unit(serving_unit),
            quantity=quantity,
            times_logged=0,
            is_favourite=True,
            last_logged_at=datetime.now(timezone.utc),
            **nutrients,
        )
        db.add(item)
        db.flush()
        return item

    def set_favourite(
        self,
        db: Session,
        *,
        user_id: int,
        user_food_item_id: int,
        is_favourite: bool,
    ) -> UserFoodItem | None:
        """Star or unstar a food. Applies to every meal row with its name."""
        history_item = db.scalar(
            select(UserFoodItem).where(
                UserFoodItem.user_id == user_id,
                UserFoodItem.user_food_item_id == user_food_item_id,
            )
        )
        if history_item is None:
            return None

        same_name_items = db.execute(
            select(UserFoodItem).where(
                UserFoodItem.user_id == user_id,
                UserFoodItem.normalized_name == history_item.normalized_name,
            )
        ).scalars().all()
        for item in same_name_items:
            item.is_favourite = is_favourite
        db.flush()

        if not is_favourite:
            # Unstarring a food whose diary entries are all gone removes it.
            for item in same_name_items:
                self.sync_history_entry(
                    db,
                    user_id=user_id,
                    normalized_name=item.normalized_name,
                    meal_type=item.meal_type,
                )
            db.flush()
        return history_item

    def search_for_user(
        self,
        db: Session,
        *,
        user_id: int,
        query: str,
        limit: int,
        meal_type: str | None = None,
    ) -> list[FoodSearchResult]:
        normalized_query = self.normalize_name(query)
        normalized_meal_type = self.normalize_meal_type(meal_type)
        statement = select(UserFoodItem).where(UserFoodItem.user_id == user_id)

        if normalized_meal_type:
            statement = statement.where(UserFoodItem.meal_type == normalized_meal_type)

        if normalized_query:
            search_tokens = [token for token in normalized_query.split(" ") if token]
            if search_tokens:
                statement = statement.where(
                    and_(
                        *(
                            UserFoodItem.normalized_name.contains(search_token)
                            for search_token in search_tokens
                        )
                    )
                )

        exact_match_rank = case(
            (UserFoodItem.normalized_name == normalized_query, 0),
            else_=1,
        )
        prefix_match_rank = case(
            (UserFoodItem.normalized_name.startswith(normalized_query), 0),
            else_=1,
        )

        statement = statement.order_by(
            exact_match_rank,
            prefix_match_rank,
            UserFoodItem.last_logged_at.desc(),
            UserFoodItem.user_food_item_id.desc(),
        ).limit(limit)

        history_items = db.execute(statement).scalars().all()
        return [self.to_search_result(item) for item in history_items]

    def to_search_result(self, item: UserFoodItem) -> FoodSearchResult:
        serving_size = item.serving_size
        quantity = self._as_float(item.quantity) or 1.0
        unit = "ml" if item.serving_unit == "ml" else "g"

        return FoodSearchResult(
            source="user_history",
            source_id=str(item.user_food_item_id),
            barcode=f"history-{item.user_food_item_id}",
            name=item.meal_name,
            serving_size=f"{serving_size}{unit}" if serving_size is not None else None,
            serving_quantity=quantity,
            serving_unit=unit if serving_size is not None else None,
            unit=unit,
            times_logged=item.times_logged,
            last_logged_at=item.last_logged_at,
            is_favourite=bool(item.is_favourite),
            meal_type=item.meal_type,
            nutrients=FoodNutrients(
                calories_per_100g=self._per_100g(item.calories, serving_size, quantity),
                protein_per_100g=self._per_100g(item.protein, serving_size, quantity),
                carbs_per_100g=self._per_100g(item.carbs, serving_size, quantity),
                fat_per_100g=self._per_100g(item.fat, serving_size, quantity),
                fibre_per_100g=self._per_100g(item.fibre, serving_size, quantity),
                sugar_per_100g=self._per_100g(item.sugar, serving_size, quantity),
                calories_per_serving=self._as_float(item.calories),
                protein_per_serving=self._as_float(item.protein),
                carbs_per_serving=self._as_float(item.carbs),
                fat_per_serving=self._as_float(item.fat),
                fibre_per_serving=self._as_float(item.fibre),
                sugar_per_serving=self._as_float(item.sugar),
            ),
        )

    @staticmethod
    def _is_favourite_name(
        db: Session, *, user_id: int, normalized_name: str
    ) -> bool:
        return (
            db.scalar(
                select(func.count(UserFoodItem.user_food_item_id)).where(
                    UserFoodItem.user_id == user_id,
                    UserFoodItem.normalized_name == normalized_name,
                    UserFoodItem.is_favourite.is_(True),
                )
            )
            or 0
        ) > 0

    @staticmethod
    def normalize_name(value: str | None) -> str:
        if value is None:
            return ""
        return " ".join(value.strip().lower().split())

    @staticmethod
    def normalize_meal_type(value: str | None) -> str:
        if value is None:
            return ""
        return " ".join(value.strip().split())

    @staticmethod
    def _as_float(value: Decimal | float | int | None) -> float | None:
        if value is None:
            return None
        return float(value)

    def _per_100g(
        self,
        total_value: Decimal | float | int | None,
        serving_size: int | None,
        quantity: float,
    ) -> float | None:
        if total_value is None or serving_size is None or serving_size <= 0 or quantity <= 0:
            return None

        total_grams = serving_size * quantity
        if total_grams <= 0:
            return None

        return self._as_float(total_value) * 100 / total_grams


def _stored_unit(unit: str | None) -> str | None:
    """Grams are the default, so only ml is stored."""
    return "ml" if unit == "ml" else None
