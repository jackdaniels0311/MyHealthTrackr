from __future__ import annotations

from dataclasses import dataclass
from datetime import date
import math

from sqlalchemy import select
from sqlalchemy.orm import Session

from ..models import GoalAdjustment, UserGoal, UserNutritionTarget, UserProfile

_ACTIVITY_MULTIPLIERS = {
    "Not Active": 1.2,
    "Lightly Active": 1.375,
    "Active": 1.55,
    "Very Active": 1.725,
}

_GOAL_WEEKLY_DEFAULTS = {
    "Lose Weight": -0.25,
    "Maintain Weight": 0.0,
    "Gain Weight": 0.25,
}

_WATER_ACTIVITY_BONUSES_ML = {
    "Not Active": 0.0,
    "Lightly Active": 250.0,
    "Active": 500.0,
    "Very Active": 750.0,
}

# Protein per kg of body weight. More when dieting, to hold on to muscle.
_PROTEIN_G_PER_KG = {
    "Lose Weight": 1.6,
    "Maintain Weight": 1.2,
    "Gain Weight": 1.4,
}
# Protein is worked out from the weight at a BMI of 25 at most, so a heavy
# user isn't told to eat protein for weight that is mostly fat.
_PROTEIN_REFERENCE_MAX_BMI = 25.0
# Keeps protein from crowding out carbs on a very low calorie target.
_PROTEIN_MAX_SHARE = 0.35
_FAT_SHARES = {
    "Lose Weight": 0.25,
    "Maintain Weight": 0.30,
    "Gain Weight": 0.25,
}

# UK guidelines: 30 g of fibre a day (SACN), and the 90 g reference intake for
# total sugars that food labels use (WHO's 10% limit is for free sugars only,
# which labels don't show).
_FIBRE_TARGET_G = 30.0
_SUGAR_MAX_G = 90.0

_CALORIES_PER_KG_PER_WEEK = 7700 / 7


@dataclass(frozen=True)
class NutritionTargetCalculation:
    user_id: int
    profile_id: int
    goal_id: int | None
    age_years: int
    weight_kg: float
    height_cm: float
    activity_level: str
    activity_multiplier: float
    goal_type: str
    weekly_goal_kg: float
    bmr_kcal: float
    tdee_kcal: float
    tdee_correction_kcal: float
    calorie_adjustment_kcal: float
    # The minimum that was applied, or None when the target is above it.
    calorie_floor_kcal: float | None
    # The weekly weight change the target should give, which is less than
    # ``weekly_goal_kg`` when the minimum stops the full deficit.
    expected_weekly_change_kg: float
    recommended_calories_kcal: float
    recommended_protein_g: float
    recommended_carbs_g: float
    recommended_fat_g: float
    recommended_fibre_g: float
    recommended_sugar_g_max: float
    recommended_water_ml: float


@dataclass(frozen=True)
class NutritionTargetBackfillSummary:
    total_profiles_seen: int
    targets_synced: int
    targets_cleared: int


class NutritionTargetCalculator:
    def calculate_for_user(
        self,
        db: Session,
        user_id: int,
        *,
        tdee_correction_kcal: float | None = None,
    ) -> NutritionTargetCalculation:
        """Works out the user's targets.

        Smart goals' latest TDEE correction is applied when the user has them
        on; pass ``tdee_correction_kcal`` to use a different one (0 for the
        plain formula).
        """
        profile = db.execute(
            select(UserProfile).where(UserProfile.user_id == user_id)
        ).scalar_one_or_none()
        if profile is None:
            raise ValueError("A health profile is required before nutrition targets can be calculated.")

        self._validate_profile(profile)

        goal = db.execute(
            select(UserGoal)
            .where(UserGoal.user_id == user_id)
            .order_by(UserGoal.goal_start_date.desc(), UserGoal.goal_id.desc())
        ).scalars().first()

        age_years = calculate_age(profile.date_of_birth)
        weight_kg = float(profile.weight_kg)
        height_cm = float(profile.height_cm)
        activity_level = str(profile.activity_level)
        activity_multiplier = _ACTIVITY_MULTIPLIERS[activity_level]

        bmr_kcal = _calculate_bmr(
            weight_kg=weight_kg,
            height_cm=height_cm,
            age_years=age_years,
            gender=profile.gender,
        )
        tdee_kcal = bmr_kcal * activity_multiplier
        if tdee_correction_kcal is None:
            tdee_correction_kcal = current_tdee_correction(db, profile)

        goal_type = goal.goal_type if goal is not None else "Maintain Weight"
        weekly_goal_kg = (
            float(goal.weekly_goal)
            if goal is not None and goal.weekly_goal is not None
            else _GOAL_WEEKLY_DEFAULTS[goal_type]
        )
        calorie_adjustment_kcal = weekly_goal_kg * _CALORIES_PER_KG_PER_WEEK
        maintenance_kcal = tdee_kcal + tdee_correction_kcal
        planned_calories_kcal = maintenance_kcal + calorie_adjustment_kcal
        floor_kcal = _calorie_floor(profile.gender)
        floor_applied = planned_calories_kcal < floor_kcal
        recommended_calories_kcal = _round_to_nearest(
            max(planned_calories_kcal, floor_kcal),
            increment=10.0,
        )
        expected_weekly_change_kg = (
            (max(planned_calories_kcal, floor_kcal) - maintenance_kcal)
            / _CALORIES_PER_KG_PER_WEEK
        )

        recommended_protein_g, recommended_fat_g, recommended_carbs_g = _calculate_macros(
            calories_kcal=recommended_calories_kcal,
            weight_kg=weight_kg,
            height_cm=height_cm,
            goal_type=goal_type,
        )
        recommended_fibre_g = _FIBRE_TARGET_G
        recommended_sugar_g_max = _SUGAR_MAX_G
        recommended_water_ml = _calculate_recommended_water_ml(
            weight_kg=weight_kg,
            activity_level=activity_level,
        )

        return NutritionTargetCalculation(
            user_id=user_id,
            profile_id=profile.profile_id,
            goal_id=goal.goal_id if goal is not None else None,
            age_years=age_years,
            weight_kg=round(weight_kg, 1),
            height_cm=round(height_cm, 1),
            activity_level=activity_level,
            activity_multiplier=round(activity_multiplier, 3),
            goal_type=goal_type,
            weekly_goal_kg=round(weekly_goal_kg, 2),
            bmr_kcal=round(bmr_kcal, 1),
            tdee_kcal=round(tdee_kcal, 1),
            tdee_correction_kcal=round(tdee_correction_kcal, 1),
            calorie_adjustment_kcal=round(calorie_adjustment_kcal, 1),
            calorie_floor_kcal=floor_kcal if floor_applied else None,
            expected_weekly_change_kg=round(expected_weekly_change_kg, 2),
            recommended_calories_kcal=recommended_calories_kcal,
            recommended_protein_g=recommended_protein_g,
            recommended_carbs_g=recommended_carbs_g,
            recommended_fat_g=recommended_fat_g,
            recommended_fibre_g=round(recommended_fibre_g, 1),
            recommended_sugar_g_max=round(recommended_sugar_g_max, 1),
            recommended_water_ml=round(recommended_water_ml, 1),
        )

    def get_stored_for_user(self, db: Session, user_id: int) -> UserNutritionTarget | None:
        return db.execute(
            select(UserNutritionTarget).where(UserNutritionTarget.user_id == user_id)
        ).scalar_one_or_none()

    def sync_for_user(self, db: Session, user_id: int) -> UserNutritionTarget:
        calculation = self.calculate_for_user(db, user_id)
        nutrition_target = self.get_stored_for_user(db, user_id)

        if nutrition_target is None:
            # Store one current recommendation row per user and overwrite it
            # whenever their profile or active goal changes.
            nutrition_target = UserNutritionTarget(user_id=user_id)
            db.add(nutrition_target)

        nutrition_target.profile_id = calculation.profile_id
        nutrition_target.goal_id = calculation.goal_id
        nutrition_target.age_years = calculation.age_years
        nutrition_target.weight_kg = calculation.weight_kg
        nutrition_target.height_cm = calculation.height_cm
        nutrition_target.activity_level = calculation.activity_level
        nutrition_target.activity_multiplier = calculation.activity_multiplier
        nutrition_target.goal_type = calculation.goal_type
        nutrition_target.weekly_goal_kg = calculation.weekly_goal_kg
        nutrition_target.bmr_kcal = calculation.bmr_kcal
        nutrition_target.tdee_kcal = calculation.tdee_kcal
        nutrition_target.tdee_correction_kcal = calculation.tdee_correction_kcal
        nutrition_target.calorie_adjustment_kcal = calculation.calorie_adjustment_kcal
        nutrition_target.calorie_floor_kcal = calculation.calorie_floor_kcal
        nutrition_target.expected_weekly_change_kg = calculation.expected_weekly_change_kg
        nutrition_target.recommended_calories_kcal = (
            calculation.recommended_calories_kcal
        )
        nutrition_target.recommended_protein_g = calculation.recommended_protein_g
        nutrition_target.recommended_carbs_g = calculation.recommended_carbs_g
        nutrition_target.recommended_fat_g = calculation.recommended_fat_g
        nutrition_target.recommended_fibre_g = calculation.recommended_fibre_g
        nutrition_target.recommended_sugar_g_max = calculation.recommended_sugar_g_max
        nutrition_target.recommended_water_ml = calculation.recommended_water_ml

        db.flush()
        return nutrition_target

    def sync_or_clear_for_user(self, db: Session, user_id: int) -> UserNutritionTarget | None:
        try:
            return self.sync_for_user(db, user_id)
        except ValueError:
            # If the profile is no longer complete enough to calculate targets,
            # remove the stale derived row rather than serving outdated numbers.
            nutrition_target = self.get_stored_for_user(db, user_id)
            if nutrition_target is not None:
                db.delete(nutrition_target)
                db.flush()
            return None

    def sync_all_users(self, db: Session) -> NutritionTargetBackfillSummary:
        user_ids = db.execute(
            select(UserProfile.user_id)
            .distinct()
            .order_by(UserProfile.user_id)
        ).scalars().all()

        synced = 0
        cleared = 0
        for user_id in user_ids:
            nutrition_target = self.sync_or_clear_for_user(db, user_id)
            if nutrition_target is None:
                cleared += 1
            else:
                synced += 1

        return NutritionTargetBackfillSummary(
            total_profiles_seen=len(user_ids),
            targets_synced=synced,
            targets_cleared=cleared,
        )

    def _validate_profile(self, profile: UserProfile) -> None:
        missing_fields = []
        if profile.date_of_birth is None:
            missing_fields.append("date_of_birth")
        if profile.height_cm is None:
            missing_fields.append("height_cm")
        if profile.weight_kg is None:
            missing_fields.append("weight_kg")
        if profile.activity_level is None:
            missing_fields.append("activity_level")

        if missing_fields:
            fields = ", ".join(missing_fields)
            raise ValueError(
                "Nutrition targets require a complete health profile. Missing: "
                f"{fields}."
            )


def current_tdee_correction(db: Session, profile: UserProfile) -> float:
    """Smart goals' latest correction, or 0 when they're off or haven't run."""
    if profile.adaptive_goals_enabled is False:
        return 0.0
    latest = db.execute(
        select(GoalAdjustment.correction_kcal)
        .where(GoalAdjustment.user_id == profile.user_id)
        .order_by(GoalAdjustment.created_at.desc(), GoalAdjustment.goal_adjustment_id.desc())
        .limit(1)
    ).scalar_one_or_none()
    return float(latest) if latest is not None else 0.0


def calculate_age(date_of_birth: date) -> int:
    today = date.today()
    return today.year - date_of_birth.year - (
        (today.month, today.day) < (date_of_birth.month, date_of_birth.day)
    )


def _calculate_bmr(
    *,
    weight_kg: float,
    height_cm: float,
    age_years: int,
    gender: str | None,
) -> float:
    normalized_gender = (gender or "").strip().lower()
    gender_offset = 0.0
    if normalized_gender == "male":
        gender_offset = 5.0
    elif normalized_gender == "female":
        gender_offset = -161.0

    return (10 * weight_kg) + (6.25 * height_cm) - (5 * age_years) + gender_offset


def _calorie_floor(gender: str | None) -> float:
    normalized_gender = (gender or "").strip().lower()
    if normalized_gender == "male":
        return 1500.0
    if normalized_gender == "female":
        return 1200.0
    return 1350.0


def _apply_calorie_floor(calories: float, *, gender: str | None) -> float:
    return max(calories, _calorie_floor(gender))


def _calculate_macros(
    *,
    calories_kcal: float,
    weight_kg: float,
    height_cm: float,
    goal_type: str,
) -> tuple[float, float, float]:
    """Protein from body weight, fat as a share, and carbs make up the rest.

    Returns whole grams of (protein, fat, carbs).
    """
    height_m = height_cm / 100
    reference_weight_kg = weight_kg
    if height_m > 0:
        reference_weight_kg = min(weight_kg, _PROTEIN_REFERENCE_MAX_BMI * height_m * height_m)
    protein_kcal = min(
        reference_weight_kg * _PROTEIN_G_PER_KG[goal_type] * 4,
        calories_kcal * _PROTEIN_MAX_SHARE,
    )
    fat_kcal = calories_kcal * _FAT_SHARES[goal_type]
    carbs_kcal = max(0.0, calories_kcal - protein_kcal - fat_kcal)
    return (
        float(round(protein_kcal / 4)),
        float(round(fat_kcal / 9)),
        float(round(carbs_kcal / 4)),
    )


def _calculate_recommended_water_ml(
    *,
    weight_kg: float,
    activity_level: str,
) -> float:
    baseline_ml = weight_kg * 35.0
    activity_bonus_ml = _WATER_ACTIVITY_BONUSES_ML.get(activity_level, 0.0)
    return _round_to_nearest(baseline_ml + activity_bonus_ml, increment=50.0)


def _round_to_nearest(value: float, *, increment: float) -> float:
    if increment <= 0:
        return value
    return math.floor((value + (increment / 2)) / increment) * increment


# Kept for older callers and tests.
_calculate_age = calculate_age
