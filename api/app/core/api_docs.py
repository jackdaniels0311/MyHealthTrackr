from fastapi.routing import APIRoute

API_TITLE = "MyHealthTrackr API"
API_VERSION = "0.1.0"
API_DESCRIPTION = """
Backend API for MyHealthTrackr, covering authentication, user profiles,
nutrition goals, food search, diary logging, saved meals, meal recommendations,
weight history, and water intake.
"""

OPENAPI_TAGS = [
    {
        "name": "System",
        "description": "Operational endpoints for API status and health checks.",
    },
    {
        "name": "Auth",
        "description": "Authentication endpoints for issuing and refreshing bearer tokens.",
    },
    {
        "name": "Users",
        "description": "User account creation and account profile management.",
    },
    {
        "name": "Health Profiles",
        "description": "Health profile data used for personalised nutrition recommendations.",
    },
    {
        "name": "User Goals",
        "description": "Weight and nutrition goal records for a user.",
    },
    {
        "name": "Nutrition Targets",
        "description": "Calculated calorie, macro, and hydration targets.",
    },
    {
        "name": "Foods",
        "description": "Food search, barcode lookup, and personal food history search.",
    },
    {
        "name": "Food Logs",
        "description": "Daily food log containers.",
    },
    {
        "name": "Meal Logs",
        "description": "Meal-level log entries within daily food logs.",
    },
    {
        "name": "Meal Items",
        "description": "Individual foods logged within meal logs.",
    },
    {
        "name": "Saved Meals",
        "description": "Reusable saved meals and saved-meal logging workflows.",
    },
    {
        "name": "Quick Logging",
        "description": "One-tap re-logging of recent foods, copying meals between days, and quick-add calories.",
    },
    {
        "name": "Meal Plans",
        "description": "Meal recommendation preferences and generated meal plan options.",
    },
    {
        "name": "Meal Estimates",
        "description": "Foods and nutrition estimated from a sentence or a photo of a meal, and logging them once checked.",
    },
    {
        "name": "Weight Entries",
        "description": "Weight history entries and profile weight synchronisation.",
    },
    {
        "name": "Water Entries",
        "description": "Water intake logged per diary day, with progress against the hydration target.",
    },
    {
        "name": "Trends",
        "description": "Daily nutrition and water totals over a date range, with targets and goal days.",
    },
    {
        "name": "Streaks",
        "description": "How many days in a row the user has logged food, water or a weigh-in.",
    },
    {
        "name": "Achievements",
        "description": "Badges for logging streaks, logging habits, daily targets and weight goals.",
    },
    {
        "name": "Smart Goals",
        "description": "Weekly calorie target adjustments from the user's real weight trend and logged intake.",
    },
]

AUTH_RESPONSES = {
    401: {"description": "Authentication failed or the supplied token is invalid."},
    403: {"description": "The authenticated user is not allowed to access this resource."},
    422: {"description": "The request payload or parameters failed validation."},
}

AUTHENTICATED_RESPONSES = {
    **AUTH_RESPONSES,
    404: {"description": "The requested resource was not found."},
}

FIREBASE_SIGN_IN_RESPONSES = {
    400: {"description": "The sign-in account has no email address."},
    409: {"description": "The email belongs to an account that can't be linked yet."},
    503: {"description": "Firebase sign-in is not configured on the server."},
}

CONFLICT_RESPONSES = {
    **AUTHENTICATED_RESPONSES,
    409: {"description": "The request conflicts with existing data."},
}

EXTERNAL_FOOD_RESPONSES = {
    404: {"description": "The food product was not found."},
    422: {"description": "The request parameters failed validation."},
    502: {"description": "The upstream food data provider returned an error."},
    503: {"description": "Food search is temporarily unavailable."},
}

MEAL_PLAN_RESPONSES = {
    **AUTHENTICATED_RESPONSES,
    400: {"description": "The profile or goal data is incomplete for meal planning."},
    502: {"description": "The meal plan provider returned an error."},
    503: {"description": "The meal plan provider is not configured."},
}

MEAL_ESTIMATE_RESPONSES = {
    **AUTHENTICATED_RESPONSES,
    400: {"description": "The meal type is not one of the diary's meals."},
    413: {"description": "The photo is too large."},
    422: {"description": "The request or photo is invalid, or no food was found in it."},
    502: {"description": "The estimate provider returned an error."},
    503: {"description": "Meal estimates are not available right now."},
}

RATE_LIMITED_RESPONSES = {
    429: {
        "description": (
            "Too many requests. The Retry-After header says how many seconds to wait."
        )
    },
}


def generate_operation_id(route: APIRoute) -> str:
    return route.name
