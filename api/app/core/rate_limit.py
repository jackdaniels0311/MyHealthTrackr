"""In-memory rate limiting for the endpoints that are worth abusing.

Firebase sign-in (the exchange of a Firebase ID token for API tokens) and token
refresh are limited per client address. Passwords themselves are checked by
Firebase, which has its own brute-force protection. Meal plan generation, meal
estimates and label scans are limited per user because every call spends Gemini
API quota.

The counters live in this process's memory, which suits the single uvicorn
process the Docker stack runs. They reset when the API restarts, and they would
need a shared store (such as Redis) if the API ever ran as several processes.

Limits are "<count>/<seconds>" strings and can be changed with environment
variables. Set RATE_LIMIT_ENABLED=false to turn limiting off.
"""

from __future__ import annotations

import math
import os
import threading
import time
from collections import deque
from dataclasses import dataclass
from typing import Callable

from fastapi import Depends, HTTPException, Request, status

from ..dependencies import enforce_user_scope
from ..models import User
from .auth import get_current_user


@dataclass(frozen=True)
class RateLimit:
    count: int
    seconds: float

    @classmethod
    def parse(cls, value: str) -> "RateLimit":
        try:
            count_text, seconds_text = value.strip().split("/", 1)
            limit = cls(count=int(count_text), seconds=float(seconds_text))
        except ValueError as exc:
            raise ValueError(
                f"Rate limit {value!r} must look like '<count>/<seconds>', e.g. '10/60'."
            ) from exc
        if limit.count < 1 or limit.seconds <= 0:
            raise ValueError(f"Rate limit {value!r} must allow at least 1 request.")
        return limit


def _limit_from_env(name: str, default: str) -> RateLimit:
    return RateLimit.parse(os.environ.get(name, default))


class RateLimiter:
    """Sliding-window counter keyed by an arbitrary string."""

    def __init__(self, clock: Callable[[], float] = time.monotonic):
        self._clock = clock
        self._hits: dict[str, deque[float]] = {}
        self._lock = threading.Lock()
        self.enabled = os.environ.get("RATE_LIMIT_ENABLED", "true").strip().lower() not in {
            "0",
            "false",
            "no",
            "off",
        }

    def hit(self, key: str, limit: RateLimit) -> None:
        """Record one request for key, or raise 429 if the limit is used up."""
        if not self.enabled:
            return

        now = self._clock()
        with self._lock:
            hits = self._hits.setdefault(key, deque())
            while hits and hits[0] <= now - limit.seconds:
                hits.popleft()
            if len(hits) >= limit.count:
                retry_after = max(1, math.ceil(hits[0] + limit.seconds - now))
                raise HTTPException(
                    status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                    detail=(
                        "Too many attempts. Please wait "
                        f"{_describe_seconds(retry_after)} and try again."
                    ),
                    headers={"Retry-After": str(retry_after)},
                )
            hits.append(now)

    def reset(self) -> None:
        with self._lock:
            self._hits.clear()


def _describe_seconds(seconds: int) -> str:
    if seconds < 60:
        return f"{seconds} second{'s' if seconds != 1 else ''}"
    minutes = math.ceil(seconds / 60)
    return f"{minutes} minute{'s' if minutes != 1 else ''}"


limiter = RateLimiter()

FIREBASE_SIGN_IN_PER_CLIENT = _limit_from_env("RATE_LIMIT_FIREBASE_SIGN_IN_PER_CLIENT", "10/60")
REFRESH_PER_CLIENT = _limit_from_env("RATE_LIMIT_REFRESH_PER_CLIENT", "30/60")
MEAL_PLAN_SHORT = _limit_from_env("RATE_LIMIT_MEAL_PLAN_SHORT", "5/600")
MEAL_PLAN_DAILY = _limit_from_env("RATE_LIMIT_MEAL_PLAN_DAILY", "30/86400")
LABEL_SCAN_SHORT = _limit_from_env("RATE_LIMIT_LABEL_SCAN_SHORT", "10/600")
LABEL_SCAN_DAILY = _limit_from_env("RATE_LIMIT_LABEL_SCAN_DAILY", "40/86400")
MEAL_ESTIMATE_SHORT = _limit_from_env("RATE_LIMIT_MEAL_ESTIMATE_SHORT", "10/600")
MEAL_ESTIMATE_DAILY = _limit_from_env("RATE_LIMIT_MEAL_ESTIMATE_DAILY", "40/86400")


def _client_address(request: Request) -> str:
    # uvicorn runs with --proxy-headers, so behind Caddy this is the real
    # client address taken from X-Forwarded-For.
    return request.client.host if request.client else "unknown"


def limit_firebase_sign_in(request: Request) -> None:
    limiter.hit(f"firebase-sign-in:client:{_client_address(request)}", FIREBASE_SIGN_IN_PER_CLIENT)


def limit_token_refresh(request: Request) -> None:
    limiter.hit(f"refresh:client:{_client_address(request)}", REFRESH_PER_CLIENT)


def limit_meal_plan_generation(
    user_id: int,
    current_user: User = Depends(get_current_user),
) -> None:
    # Check the path's user first so requests for someone else's plan are
    # refused without using up the caller's allowance.
    enforce_user_scope(user_id, current_user)
    limiter.hit(f"meal-plan:user:{current_user.id}:short", MEAL_PLAN_SHORT)
    limiter.hit(f"meal-plan:user:{current_user.id}:daily", MEAL_PLAN_DAILY)


def limit_label_scan(user: User) -> None:
    limiter.hit(f"label-scan:user:{user.id}:short", LABEL_SCAN_SHORT)
    limiter.hit(f"label-scan:user:{user.id}:daily", LABEL_SCAN_DAILY)


def limit_meal_estimate(
    user_id: int,
    current_user: User = Depends(get_current_user),
) -> None:
    enforce_user_scope(user_id, current_user)
    limiter.hit(f"meal-estimate:user:{current_user.id}:short", MEAL_ESTIMATE_SHORT)
    limiter.hit(f"meal-estimate:user:{current_user.id}:daily", MEAL_ESTIMATE_DAILY)
