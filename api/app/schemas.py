from __future__ import annotations

from datetime import date, datetime
from typing import Literal

from pydantic import (
    AliasChoices,
    BaseModel,
    ConfigDict,
    EmailStr,
    Field,
    field_validator,
    model_validator,
)


ActivityLevel = Literal[
    "Not Active",
    "Lightly Active",
    "Active",
    "Very Active",
]

GoalType = Literal[
    "Gain Weight",
    "Maintain Weight",
    "Lose Weight",
]

WeeklyGoal = Literal[
    -1.0,
    -0.75,
    -0.5,
    -0.25,
    0.0,
    0.25,
    0.5,
    0.75,
    1.0,
]

FoodSource = Literal["open_food_facts", "user_history", "uk_generic", "my_label"]
ServingUnit = Literal["g", "ml"]


class AuthToken(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    # True only when a Firebase sign-in just created the account.
    is_new_user: bool = False


class RefreshTokenRequest(BaseModel):
    refresh_token: str = Field(min_length=1)


class FirebaseSignInRequest(BaseModel):
    id_token: str = Field(min_length=1, max_length=8192)
    # Display name to use if this sign-in creates the account.
    name: str | None = Field(default=None, max_length=255)


class UserOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    name: str | None
    email: EmailStr
    is_active: bool


class UserUpdate(BaseModel):
    name: str | None = Field(default=None, max_length=255)


# Uploaded profile photos are resized on the phone before upload, so a few
# hundred KB is plenty; anything bigger is rejected rather than stored.
AVATAR_MAX_IMAGE_BYTES = 512 * 1024


class AvatarIn(BaseModel):
    """Set the profile picture to a preset icon or an uploaded photo.

    Send exactly one of ``preset`` or ``image_base64``. The image must be a
    base64 encoded JPEG or PNG of at most ``AVATAR_MAX_IMAGE_BYTES``.
    """

    preset: str | None = Field(default=None, pattern=r"^[a-z0-9_-]{1,32}$")
    image_base64: str | None = Field(
        default=None,
        min_length=1,
        # Base64 adds a third; leave room for padding and line breaks.
        max_length=(AVATAR_MAX_IMAGE_BYTES * 4) // 3 + 1024,
    )

    @model_validator(mode="after")
    def exactly_one_source(self) -> "AvatarIn":
        if (self.preset is None) == (self.image_base64 is None):
            raise ValueError("Send either preset or image_base64.")
        return self


class AvatarOut(BaseModel):
    preset: str | None = None
    image_base64: str | None = None
    updated_at: datetime | None = None


class AppearanceIn(BaseModel):
    """The app's look: ``dark`` or ``light``, and an accent colour id such as
    ``orange``. Accent ids are short lowercase words; the app falls back to
    orange for one it doesn't know."""

    theme_mode: Literal["dark", "light"]
    accent: str = Field(pattern=r"^[a-z0-9_-]{1,32}$")


class AppearanceOut(BaseModel):
    """Both fields are null until the user has saved a look."""

    theme_mode: str | None = None
    accent: str | None = None
    updated_at: datetime | None = None


class UserProfileIn(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    date_of_birth: date | None = None

    gender: str | None = Field(
        default=None,
        max_length=20,
        validation_alias=AliasChoices("gender", "sex"),
    )
    height_cm: float | None = Field(default=None, ge=0, le=300)
    weight_kg: float | None = Field(default=None, ge=0, le=700)

    activity_level: ActivityLevel | None = None
    dietary_preferences: str | None = Field(default=None, max_length=255)
    allergies: str | None = Field(default=None, max_length=255)

    @field_validator("date_of_birth")
    @classmethod
    def validate_date_of_birth(cls, value: date | None) -> date | None:
        if value is None:
            return value

        today = date.today()
        age_years = today.year - value.year - (
            (today.month, today.day) < (value.month, value.day)
        )
        if age_years < 0:
            raise ValueError("Date of birth cannot be in the future.")
        if age_years > 150:
            raise ValueError("Date of birth must be within the last 150 years.")
        return value


class UserProfileOut(UserProfileIn):
    model_config = ConfigDict(from_attributes=True)
    profile_id: int
    user_id: int


class WeightEntryOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    weight_entry_id: int
    user_id: int
    weight_kg: float = Field(ge=0, le=1000)
    recorded_at: datetime
    created_at: datetime


class WeightEntryCreate(BaseModel):
    weight_kg: float = Field(ge=0, le=1000)
    recorded_at: datetime | None = None


class WeightEntryUpdate(BaseModel):
    weight_kg: float = Field(ge=0, le=1000)
    recorded_at: datetime | None = None


class WaterEntryOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    water_entry_id: int
    user_id: int
    amount_ml: int
    log_day: date
    logged_at: datetime
    created_at: datetime


class WaterEntryCreate(BaseModel):
    amount_ml: int = Field(gt=0, le=5000)
    log_day: date
    # Defaults to now. Only used for ordering and display.
    logged_at: datetime | None = None


class WaterEntryUpdate(BaseModel):
    amount_ml: int | None = Field(default=None, gt=0, le=5000)
    log_day: date | None = None
    logged_at: datetime | None = None


class WaterDaySummary(BaseModel):
    log_day: date
    total_ml: int
    # The user's hydration target, if one has been calculated.
    target_ml: int | None = None
    remaining_ml: int | None = None
    entries: list[WaterEntryOut]


class UserGoalBase(BaseModel):
    goal_type: GoalType
    goal_start_weight: float = Field(ge=0, le=1000)
    weekly_goal: WeeklyGoal
    goal_weight: float | None = Field(default=None, ge=0, le=1000)
    goal_date: date | None = None


class UserGoalCreate(UserGoalBase):
    pass


class UserGoalUpdate(BaseModel):
    goal_type: GoalType | None = None
    goal_start_weight: float | None = Field(default=None, ge=0, le=1000)
    weekly_goal: WeeklyGoal | None = None
    goal_weight: float | None = Field(default=None, ge=0, le=1000)
    goal_date: date | None = None


class UserGoalOut(UserGoalBase):
    model_config = ConfigDict(from_attributes=True)

    goal_id: int
    user_id: int
    goal_start_date: datetime
    goal_start_weight: float | None = Field(default=None, ge=0, le=1000)
    weekly_goal: WeeklyGoal | None = None


class NutritionTargetsOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    nutrition_target_id: int
    user_id: int
    profile_id: int
    goal_id: int | None = None
    age_years: int = Field(ge=0, le=150)
    weight_kg: float = Field(ge=0, le=1000)
    height_cm: float = Field(ge=0, le=300)
    activity_level: ActivityLevel
    activity_multiplier: float = Field(ge=1.0, le=3.0)
    goal_type: GoalType
    weekly_goal_kg: float = Field(ge=-2.0, le=2.0)
    bmr_kcal: float = Field(ge=0, le=10000)
    tdee_kcal: float = Field(ge=0, le=20000)
    tdee_correction_kcal: float = Field(default=0, ge=-10000, le=10000)
    calorie_adjustment_kcal: float = Field(ge=-5000, le=5000)
    # Set when the minimum calorie target stopped the full deficit.
    calorie_floor_kcal: float | None = Field(default=None, ge=0, le=5000)
    expected_weekly_change_kg: float | None = Field(default=None, ge=-5.0, le=5.0)
    recommended_calories_kcal: float = Field(ge=0, le=20000)
    recommended_protein_g: float = Field(ge=0, le=2000)
    recommended_carbs_g: float = Field(ge=0, le=2000)
    recommended_fat_g: float = Field(ge=0, le=1000)
    recommended_fibre_g: float = Field(ge=0, le=500)
    recommended_sugar_g_max: float = Field(ge=0, le=1000)
    recommended_water_ml: float = Field(ge=0, le=10000)


class FoodLogBase(BaseModel):
    # Authoritative diary date for grouping meals on the diary page.
    log_date: datetime
    goal_weight: float | None = Field(default=None, ge=0, le=1000)
    goal_date: date | None = None


class FoodLogCreate(FoodLogBase):
    pass


class FoodLogUpdate(BaseModel):
    log_date: datetime | None = None
    goal_weight: float | None = Field(default=None, ge=0, le=1000)
    goal_date: date | None = None


class FoodLogOut(FoodLogBase):
    model_config = ConfigDict(from_attributes=True)

    food_log_id: int
    user_id: int


class MealLogBase(BaseModel):
    food_log_id: int
    meal_type: str = Field(min_length=1, max_length=100)
    # Effective meal date/time inside the selected diary day. The parent
    # FoodLog.log_date is still the canonical day bucket.
    meal_logged_at: datetime | None = None


class MealLogCreate(MealLogBase):
    pass


class MealLogUpdate(BaseModel):
    food_log_id: int | None = None
    meal_type: str | None = Field(default=None, min_length=1, max_length=100)
    meal_logged_at: datetime | None = None


class MealLogOut(MealLogBase):
    model_config = ConfigDict(from_attributes=True)

    meal_log_id: int


class MealItemBase(BaseModel):
    meal_log_id: int
    meal_name: str = Field(min_length=1, max_length=255)
    serving_size: int | None = Field(default=None, ge=0, le=100000)
    # "ml" for drinks; null means grams.
    serving_unit: ServingUnit | None = None
    quantity: float | None = Field(default=None, ge=0, le=100000)
    calories: float | None = Field(default=None, ge=0, le=100000)
    protein: float | None = Field(default=None, ge=0, le=100000)
    carbs: float | None = Field(default=None, ge=0, le=100000)
    fat: float | None = Field(default=None, ge=0, le=100000)
    fibre: float | None = Field(default=None, ge=0, le=100000)
    sugar: float | None = Field(default=None, ge=0, le=100000)
    meal_logged_at: datetime | None = None


class MealItemCreate(MealItemBase):
    pass


class MealItemUpdate(BaseModel):
    meal_log_id: int | None = None
    meal_name: str | None = Field(default=None, min_length=1, max_length=255)
    serving_size: int | None = Field(default=None, ge=0, le=100000)
    serving_unit: ServingUnit | None = None
    quantity: float | None = Field(default=None, ge=0, le=100000)
    calories: float | None = Field(default=None, ge=0, le=100000)
    protein: float | None = Field(default=None, ge=0, le=100000)
    carbs: float | None = Field(default=None, ge=0, le=100000)
    fat: float | None = Field(default=None, ge=0, le=100000)
    fibre: float | None = Field(default=None, ge=0, le=100000)
    sugar: float | None = Field(default=None, ge=0, le=100000)
    meal_logged_at: datetime | None = None


class MealItemOut(MealItemBase):
    model_config = ConfigDict(from_attributes=True)

    meal_item_id: int
    meal_group_id: str | None = Field(default=None, max_length=36)
    meal_group_name: str | None = Field(default=None, max_length=255)


class SavedMealItemBase(BaseModel):
    meal_name: str = Field(min_length=1, max_length=255)
    serving_size: int | None = Field(default=None, ge=0, le=100000)
    quantity: float | None = Field(default=None, ge=0, le=100000)
    calories: float | None = Field(default=None, ge=0, le=100000)
    protein: float | None = Field(default=None, ge=0, le=100000)
    carbs: float | None = Field(default=None, ge=0, le=100000)
    fat: float | None = Field(default=None, ge=0, le=100000)
    fibre: float | None = Field(default=None, ge=0, le=100000)
    sugar: float | None = Field(default=None, ge=0, le=100000)


class SavedMealItemCreate(SavedMealItemBase):
    pass


class SavedMealItemOut(SavedMealItemBase):
    model_config = ConfigDict(from_attributes=True)

    saved_meal_item_id: int


class SavedMealCreate(BaseModel):
    name: str = Field(min_length=1, max_length=255)
    meal_type: str = Field(min_length=1, max_length=100)
    items: list[SavedMealItemCreate] = Field(min_length=1)


class SavedMealUpdate(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=255)
    meal_type: str | None = Field(default=None, min_length=1, max_length=100)
    items: list[SavedMealItemCreate] | None = Field(default=None, min_length=1)


class SavedMealOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    saved_meal_id: int
    user_id: int
    name: str
    meal_type: str | None = None
    created_at: datetime
    updated_at: datetime
    items: list[SavedMealItemOut]


class SavedMealLogRequest(BaseModel):
    meal_type: str = Field(min_length=1, max_length=100)
    log_date: datetime
    items: list[SavedMealItemCreate] | None = Field(default=None, min_length=1)


class SavedMealLogResult(BaseModel):
    food_log_id: int
    meal_log_id: int
    items_created: int = Field(ge=1, le=1000)


class FoodNutrients(BaseModel):
    calories_per_100g: float | None = Field(default=None, ge=0, le=100000)
    protein_per_100g: float | None = Field(default=None, ge=0, le=100000)
    carbs_per_100g: float | None = Field(default=None, ge=0, le=100000)
    fat_per_100g: float | None = Field(default=None, ge=0, le=100000)
    fibre_per_100g: float | None = Field(default=None, ge=0, le=100000)
    sugar_per_100g: float | None = Field(default=None, ge=0, le=100000)
    calories_per_serving: float | None = Field(default=None, ge=0, le=100000)
    protein_per_serving: float | None = Field(default=None, ge=0, le=100000)
    carbs_per_serving: float | None = Field(default=None, ge=0, le=100000)
    fat_per_serving: float | None = Field(default=None, ge=0, le=100000)
    fibre_per_serving: float | None = Field(default=None, ge=0, le=100000)
    sugar_per_serving: float | None = Field(default=None, ge=0, le=100000)


class FoodAllergenInfo(BaseModel):
    """What the food database says about a product's allergens."""

    # Declared allergens and traces, such as "milk" and "sesame seeds".
    declared: list[str] = Field(default_factory=list)
    traces: list[str] = Field(default_factory=list)
    ingredients: str | None = None
    # Only English ingredients can show that something isn't in the food.
    ingredients_in_english: bool = False


class FoodAllergyCheck(BaseModel):
    """A food checked against the allergies in the user's profile.

    Each of the user's allergies is in one list. None of them means "safe":
    the food database can be incomplete or out of date.
    """

    # Declared as an allergen or in the ingredients.
    contains: list[str] = Field(default_factory=list)
    # Guessed from the food's name, such as milk for a cheese sandwich.
    likely: list[str] = Field(default_factory=list)
    # On the label as "may contain", or a related food was declared.
    may_contain: list[str] = Field(default_factory=list)
    # The food has allergen details, and they don't mention these.
    not_listed: list[str] = Field(default_factory=list)
    # Nothing is known about these for this food.
    unknown: list[str] = Field(default_factory=list)
    # False when looking the barcode up can give a better answer, because
    # search results don't include the declared allergens and traces.
    complete: bool = True


class FoodSearchResult(BaseModel):
    source: FoodSource = "open_food_facts"
    source_id: str = Field(min_length=1, max_length=64)
    barcode: str = Field(min_length=1, max_length=64)
    name: str = Field(min_length=1, max_length=255)
    brand: str | None = Field(default=None, max_length=255)
    quantity: str | None = Field(default=None, max_length=100)
    serving_size: str | None = Field(default=None, max_length=100)
    serving_quantity: float | None = Field(default=None, ge=0, le=100000)
    serving_unit: str | None = Field(default=None, max_length=50)
    # What the food is measured in: "ml" for drinks, "g" for everything else.
    unit: ServingUnit | None = None
    # One item of the pack in [unit], such as 330 for a can or for each can
    # of "6 x 330 ml". Used as the portion when the food has no serving size
    # and the pack is a single portion.
    pack_size: float | None = Field(default=None, ge=0, le=100000)
    image_url: str | None = Field(default=None, max_length=2048)
    # 0 for a food starred from search that hasn't been logged yet.
    times_logged: int | None = Field(default=None, ge=0, le=100000)
    last_logged_at: datetime | None = None
    # Only set for foods from the user's own history.
    is_favourite: bool | None = None
    # The meal this history entry was last logged in.
    meal_type: str | None = Field(default=None, max_length=100)
    nutrients: FoodNutrients = Field(default_factory=FoodNutrients)
    # Kept on the server, to work out allergy_check for each user.
    allergen_info: FoodAllergenInfo | None = Field(default=None, exclude=True)
    # Null when signed out, or when the user has no allergies in their profile.
    allergy_check: FoodAllergyCheck | None = None


class FoodLookupResult(FoodSearchResult):
    pass


class LabelScanRequest(BaseModel):
    # A JPEG, PNG or WebP. Its size and type are checked by decode_photo, which
    # gives a clearer message than a validation error. It is never stored.
    image_base64: str = Field(min_length=1)


class LabelNutrients(BaseModel):
    """What a nutrition label says per 100 g or 100 ml."""

    # Pure fat, the most energy-dense food there is, has 900 kcal per 100 g.
    calories_per_100g: float | None = Field(default=None, ge=0, le=950)
    protein_per_100g: float | None = Field(default=None, ge=0, le=100)
    carbs_per_100g: float | None = Field(default=None, ge=0, le=100)
    fat_per_100g: float | None = Field(default=None, ge=0, le=100)
    fibre_per_100g: float | None = Field(default=None, ge=0, le=100)
    sugar_per_100g: float | None = Field(default=None, ge=0, le=100)


class LabelScanResult(LabelNutrients):
    """What was read from a photo of a label, for the user to check. Nothing
    is saved until they send it back as a LabelFoodIn."""

    name: str | None = Field(default=None, max_length=200)
    brand: str | None = Field(default=None, max_length=50)
    unit: ServingUnit = "g"
    serving_size: float | None = Field(default=None, gt=0, le=2000)
    # True when the numbers don't add up, so the app asks for a closer look.
    needs_checking: bool = False


class LabelFoodIn(LabelNutrients):
    """A food the user added from its label, saved against its barcode."""

    # Logged as "name (brand)", which has to fit in 255 characters.
    name: str = Field(min_length=1, max_length=200)
    brand: str | None = Field(default=None, max_length=50)
    unit: ServingUnit = "g"
    # One serving, in unit.
    serving_size: float | None = Field(default=None, gt=0, le=2000)
    calories_per_100g: float = Field(ge=0, le=950)

    @field_validator("name", "brand", mode="before")
    @classmethod
    def _trim(cls, value: object) -> object:
        return value.strip() if isinstance(value, str) else value


class RestaurantChainInfo(BaseModel):
    name: str
    nutrition_url: str


class RestaurantChainMatch(BaseModel):
    # The chain the search names, or null.
    chain: RestaurantChainInfo | None = None


class MealPlanIngredient(BaseModel):
    name: str = Field(min_length=1, max_length=255)
    quantity: float = Field(ge=0, le=100000)
    unit: str = Field(min_length=1, max_length=50)


class MealPlanMeal(BaseModel):
    meal_type: str = Field(min_length=1, max_length=100)
    name: str = Field(min_length=1, max_length=255)
    calories: float = Field(ge=0, le=100000)
    protein: float = Field(ge=0, le=100000)
    carbs: float = Field(ge=0, le=100000)
    fat: float = Field(ge=0, le=100000)
    fibre: float = Field(ge=0, le=100000)
    sugar: float = Field(ge=0, le=100000)
    ingredients: list[MealPlanIngredient] = Field(min_length=1)
    match_reason: str = Field(min_length=1, max_length=500)


class MealPlanTargets(BaseModel):
    calories: float = Field(ge=0, le=20000)
    protein: float = Field(ge=0, le=2000)
    carbs: float = Field(ge=0, le=2000)
    fat: float = Field(ge=0, le=1000)


class MealPlanMealGroup(BaseModel):
    meal_type: str = Field(min_length=1, max_length=100)
    options: list[MealPlanMeal] = Field(min_length=1, max_length=5)


class MealPlanModelResult(BaseModel):
    summary: str = Field(min_length=1, max_length=800)
    meal_groups: list[MealPlanMealGroup] = Field(min_length=1, max_length=6)


class MealPlanGenerateRequest(BaseModel):
    goal_type: GoalType | None = None
    allergies: str | None = Field(default=None, max_length=500)
    dietary_preferences: str | None = Field(default=None, max_length=500)
    diet_plan_type: str | None = Field(default=None, max_length=100)
    meal_types: list[str] = Field(default_factory=list, max_length=6)
    diet_target: str | None = Field(default=None, max_length=100)
    diet_targets: list[str] = Field(default_factory=list, max_length=8)
    disliked_foods: str | None = Field(default=None, max_length=500)
    liked_cuisines: str | None = Field(default=None, max_length=500)
    disliked_cuisines: str | None = Field(default=None, max_length=500)


class MealPlanPreferencesOut(MealPlanGenerateRequest):
    has_saved_preferences: bool = False


class MealPlanOut(BaseModel):
    generated_at: datetime
    goal_type: GoalType
    dietary_preferences: str | None = Field(default=None, max_length=255)
    allergies: str | None = Field(default=None, max_length=255)
    targets: MealPlanTargets
    summary: str = Field(min_length=1, max_length=800)
    estimate_notice: str = Field(min_length=1, max_length=255)
    meal_groups: list[MealPlanMealGroup] = Field(min_length=1, max_length=6)


class RecentFoodLogRequest(BaseModel):
    # Diary date/time to log against. Only its calendar day picks the diary.
    log_date: datetime
    # Defaults to the meal the food was last logged in.
    meal_type: str | None = Field(default=None, min_length=1, max_length=100)
    # Multiplies the remembered portion, e.g. 2 for a double helping.
    servings: float = Field(default=1, gt=0, le=100)


class FavouriteFoodUpdate(BaseModel):
    is_favourite: bool


class FavouriteFoodCreate(BaseModel):
    """A food starred from search before it has been logged, with the
    portion that a one-tap log should use."""

    meal_name: str = Field(min_length=1, max_length=255)
    # The meal the food was starred from. Logging it can pick any meal.
    meal_type: str = Field(min_length=1, max_length=100)
    serving_size: int | None = Field(default=None, gt=0, le=100000)
    serving_unit: ServingUnit | None = None
    quantity: float = Field(default=1, gt=0, le=1000)
    calories: float | None = Field(default=None, ge=0, le=20000)
    protein: float | None = Field(default=None, ge=0, le=2000)
    carbs: float | None = Field(default=None, ge=0, le=2000)
    fat: float | None = Field(default=None, ge=0, le=1000)
    fibre: float | None = Field(default=None, ge=0, le=1000)
    sugar: float | None = Field(default=None, ge=0, le=2000)


class DiaryCopyRequest(BaseModel):
    source_day: date
    target_day: date
    # Copy one meal only. Omit to copy every meal of the day (water excluded).
    meal_type: str | None = Field(default=None, min_length=1, max_length=100)
    # Put a copied meal into a different meal, e.g. last night's dinner as
    # today's lunch. Only allowed together with meal_type.
    target_meal_type: str | None = Field(default=None, min_length=1, max_length=100)


class DiaryCopyResult(BaseModel):
    food_log_id: int
    items_copied: int = Field(ge=1)
    meal_types: list[str]


class QuickAddRequest(BaseModel):
    log_date: datetime
    meal_type: str = Field(min_length=1, max_length=100)
    calories: float = Field(gt=0, le=20000)
    protein: float | None = Field(default=None, ge=0, le=2000)
    carbs: float | None = Field(default=None, ge=0, le=2000)
    fat: float | None = Field(default=None, ge=0, le=1000)
    # Optional label such as "Office cake". Blank means "Quick add".
    name: str | None = Field(default=None, max_length=255)


# Enough for a sentence or two about a meal.
MEAL_DESCRIPTION_MAX_LENGTH = 500


class MealEstimateRequest(BaseModel):
    """A meal to estimate, as words, a photo, or a photo with words that add
    to it ("the latte has oat milk"). The photo is a base64 encoded JPEG, PNG
    or WebP. It is passed to Gemini and never stored."""

    text: str | None = Field(default=None, max_length=MEAL_DESCRIPTION_MAX_LENGTH)
    # Base64 of the largest photo the server takes (4 MB), with some room.
    image_base64: str | None = Field(default=None, max_length=6 * 1024 * 1024)

    @model_validator(mode="after")
    def something_to_estimate(self) -> "MealEstimateRequest":
        self.text = " ".join((self.text or "").split()) or None
        self.image_base64 = (self.image_base64 or "").strip() or None
        if self.text is None and self.image_base64 is None:
            raise ValueError("Send text, image_base64 or both.")
        return self


class EstimatedMealItem(BaseModel):
    """One food in a meal. The nutrition values are for the whole [amount]."""

    name: str = Field(min_length=1, max_length=255)
    # In [unit]: 120 for two eggs of 60 g each.
    amount: int = Field(ge=1, le=10000)
    unit: ServingUnit = "g"
    calories: float = Field(ge=0, le=20000)
    protein: float | None = Field(default=None, ge=0, le=2000)
    carbs: float | None = Field(default=None, ge=0, le=2000)
    fat: float | None = Field(default=None, ge=0, le=1000)
    fibre: float | None = Field(default=None, ge=0, le=1000)
    sugar: float | None = Field(default=None, ge=0, le=2000)


class MealEstimateOut(BaseModel):
    items: list[EstimatedMealItem] = Field(min_length=1)
    estimate_notice: str


class LogEstimatedMealRequest(BaseModel):
    log_date: datetime
    meal_type: str = Field(min_length=1, max_length=100)
    items: list[EstimatedMealItem] = Field(min_length=1, max_length=20)


class LogEstimatedMealResult(BaseModel):
    food_log_id: int
    meal_log_id: int
    items_created: int


class TrendTargets(BaseModel):
    """The user's current daily targets. Targets aren't versioned, so these
    apply to every day in the range."""

    calories_kcal: float | None = None
    protein_g: float | None = None
    carbs_g: float | None = None
    fat_g: float | None = None
    water_ml: int | None = None


class TrendDay(BaseModel):
    log_day: date
    # True when at least one food item was logged on this day.
    food_logged: bool
    calories_kcal: float
    protein_g: float
    carbs_g: float
    fat_g: float
    water_ml: int
    calorie_goal_hit: bool
    protein_goal_hit: bool
    water_goal_hit: bool


class TrendSummary(BaseModel):
    total_days: int
    days_food_logged: int
    days_water_logged: int
    # Averages per logged day, so days with nothing logged don't drag them down.
    average_calories_kcal: float | None = None
    average_protein_g: float | None = None
    average_carbs_g: float | None = None
    average_fat_g: float | None = None
    average_water_ml: float | None = None
    days_calorie_goal_hit: int
    days_protein_goal_hit: int
    days_water_goal_hit: int


class TrendsOut(BaseModel):
    start_day: date
    end_day: date
    # Calories count as on target within this fraction either side of the target.
    calorie_tolerance: float
    targets: TrendTargets
    summary: TrendSummary
    # One entry for every day in the range, oldest first, including empty days.
    days: list[TrendDay]


class StreakOut(BaseModel):
    # Days in a row with something logged, ending today (or yesterday when
    # nothing is logged yet today).
    current_days: int
    longest_days: int
    logged_today: bool
    last_logged_day: date | None


class AchievementOut(BaseModel):
    key: str
    # streaks, logging, goals or weight
    category: str
    title: str
    description: str
    # Progress towards ``target`` in ``unit``, capped at the target.
    progress: float
    target: float
    unit: str
    earned: bool
    earned_on: date | None
    # Earned but not yet celebrated in the app.
    is_new: bool
    # False when the badge can't be worked towards yet, such as a weight
    # badge without a weight goal.
    available: bool


class AchievementsOut(BaseModel):
    earned_count: int
    total_count: int
    # Up to three earned badges for the profile: the ones the user picked,
    # in their order, or the most recently earned while none are picked.
    featured_keys: list[str]
    # True when featured_keys is the user's own pick.
    featured_chosen: bool
    achievements: list[AchievementOut]


class FeaturedAchievementsIn(BaseModel):
    # Earned badge keys, in display order. Empty goes back to the most recent.
    keys: list[str] = Field(default_factory=list, max_length=3)


class GoalAdjustmentOut(BaseModel):
    """One weekly smart-goals check."""

    model_config = ConfigDict(from_attributes=True)

    goal_adjustment_id: int
    created_at: datetime
    outcome: Literal["adjusted", "on_track", "reset"]
    window_start: date
    window_end: date
    logged_days: int
    weigh_in_days: int
    average_intake_kcal: float
    weekly_weight_change_kg: float
    planned_weekly_change_kg: float
    measured_tdee_kcal: float
    formula_tdee_kcal: float
    previous_correction_kcal: float
    correction_kcal: float
    previous_calories_kcal: float
    new_calories_kcal: float


class SmartGoalsOut(BaseModel):
    """Whether smart goals are on, what they need, and what they've changed."""

    enabled: bool
    state: Literal["off", "needs_profile", "collecting", "active"]
    correction_kcal: float
    last_checked_at: datetime | None = None
    next_check_at: datetime | None = None
    weigh_in_days: int = 0
    weigh_in_days_needed: int = 0
    tracking_days: int = 0
    tracking_days_needed: int = 0
    logged_days: int = 0
    logged_days_needed: int = 0
    history: list[GoalAdjustmentOut] = Field(default_factory=list)


class SmartGoalsUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    enabled: bool
