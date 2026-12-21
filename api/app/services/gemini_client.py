"""Calls to Google Gemini that answer with JSON, with or without a photo.

Shared by the features that read photos. Each feature brings its own prompt,
endpoint and rate limit. Photos are passed straight on to Gemini and are never
stored or logged here.
"""

from __future__ import annotations

import base64
import binascii
import json
import os
import socket
from dataclasses import dataclass
from typing import Any
from urllib import error, request

_GEMINI_API_BASE = "https://generativelanguage.googleapis.com/v1beta"
_DEFAULT_MODEL = "gemini-2.5-flash"

# The app shrinks photos to well under this before sending them.
MAX_PHOTO_BYTES = 4 * 1024 * 1024
# The longest base64 text that can hold a photo of that size.
MAX_PHOTO_BASE64_LENGTH = (MAX_PHOTO_BYTES + 2) // 3 * 4


class GeminiConfigError(Exception):
    """Raised when the server has no Gemini API key."""


class GeminiError(Exception):
    """Raised when Gemini could not give a usable answer.

    ``status_code`` is the HTTP status Gemini answered with, if it answered
    with an error. The message is for logs, not for showing to the user.
    """

    def __init__(self, message: str, *, status_code: int | None = None):
        super().__init__(message)
        self.status_code = status_code

    @property
    def is_quota_exceeded(self) -> bool:
        return self.status_code == 429


class InvalidPhotoError(ValueError):
    """Raised when an uploaded photo can't be used. The message is for the user."""


class PhotoTooLargeError(InvalidPhotoError):
    """Raised when an uploaded photo is over ``MAX_PHOTO_BYTES``."""


@dataclass(frozen=True)
class Photo:
    data: bytes
    mime_type: str


def decode_photo(base64_text: str) -> Photo:
    """The photo in ``base64_text``, checked to be a JPEG, PNG or WebP."""
    if len(base64_text) > MAX_PHOTO_BASE64_LENGTH:
        raise PhotoTooLargeError("That photo is too large. Try a smaller one.")
    try:
        data = base64.b64decode(base64_text, validate=True)
    except (binascii.Error, ValueError) as exc:
        raise InvalidPhotoError("That photo couldn't be read. Try another one.") from exc
    mime_type = _photo_mime_type(data)
    if mime_type is None:
        raise InvalidPhotoError("The photo must be a JPEG, PNG or WebP.")
    return Photo(data=data, mime_type=mime_type)


def _photo_mime_type(data: bytes) -> str | None:
    if data.startswith(b"\xff\xd8\xff"):
        return "image/jpeg"
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp"
    return None


def text_part(text: str) -> dict[str, Any]:
    return {"text": text}


def image_part(data: bytes, mime_type: str) -> dict[str, Any]:
    return {
        "inline_data": {
            "mime_type": mime_type,
            "data": base64.b64encode(data).decode("ascii"),
        }
    }


@dataclass(frozen=True)
class GeminiConfig:
    api_key: str | None = os.getenv("GEMINI_API_KEY")
    model: str = os.getenv("GEMINI_MODEL", _DEFAULT_MODEL)
    api_base_url: str = os.getenv("GEMINI_API_BASE_URL", _GEMINI_API_BASE)
    timeout_seconds: float = float(os.getenv("GEMINI_TIMEOUT_SECONDS", "45"))


class GeminiClient:
    def __init__(self, config: GeminiConfig | None = None):
        self._config = config or GeminiConfig()

    def generate_json(
        self,
        parts: list[dict[str, Any]],
        *,
        response_schema: dict[str, Any] | None = None,
        temperature: float = 0.1,
    ) -> dict[str, Any]:
        """Gemini's answer to ``parts``, which must be one JSON object."""
        generation_config: dict[str, Any] = {
            "temperature": temperature,
            "responseMimeType": "application/json",
        }
        if response_schema is not None:
            generation_config["responseSchema"] = response_schema
        response = self._post_generate_content(
            {"contents": [{"parts": parts}], "generationConfig": generation_config}
        )

        try:
            answer_parts = response["candidates"][0]["content"]["parts"]
            text = "".join(
                part["text"] for part in answer_parts if "text" in part and not part.get("thought")
            )
        except (KeyError, IndexError, TypeError) as exc:
            raise GeminiError("Gemini did not return an answer.") from exc
        try:
            answer = json.loads(text)
        except json.JSONDecodeError as exc:
            raise GeminiError("Gemini returned an answer that was not JSON.") from exc
        if not isinstance(answer, dict):
            raise GeminiError("Gemini returned an unexpected answer shape.")
        return answer

    def _post_generate_content(self, payload: dict[str, Any]) -> dict[str, Any]:
        """The HTTP call on its own, so tests can replace it."""
        api_key = (self._config.api_key or "").strip()
        if not api_key:
            raise GeminiConfigError("Gemini is not configured. Set GEMINI_API_KEY.")

        req = request.Request(
            f"{self._config.api_base_url.rstrip('/')}/models/"
            f"{self._config.model}:generateContent",
            data=json.dumps(payload).encode("utf-8"),
            headers={
                "Accept": "application/json",
                "Content-Type": "application/json",
                "x-goog-api-key": api_key,
            },
            method="POST",
        )
        try:
            with request.urlopen(req, timeout=self._config.timeout_seconds) as response:
                decoded = json.loads(response.read().decode("utf-8"))
        except error.HTTPError as exc:
            raise GeminiError(
                f"Gemini returned an HTTP {exc.code} response.", status_code=exc.code
            ) from exc
        except (error.URLError, TimeoutError, socket.timeout) as exc:
            raise GeminiError("Gemini could not be reached.") from exc
        except ValueError as exc:
            raise GeminiError("Gemini returned invalid JSON.") from exc
        if not isinstance(decoded, dict):
            raise GeminiError("Gemini returned an unexpected response shape.")
        return decoded
