"""Tests for the shared Gemini client. Gemini is never called."""

import support  # noqa: F401  (must come before app imports)

import base64
import io
import json
import unittest
from unittest import mock
from urllib import error

from app.services import gemini_client
from app.services.gemini_client import (
    GeminiClient,
    GeminiConfig,
    GeminiConfigError,
    GeminiError,
    InvalidPhotoError,
    PhotoTooLargeError,
    decode_photo,
    image_part,
    text_part,
)

JPEG = b"\xff\xd8\xff\xe0 photo"


def _answer(text):
    return {"candidates": [{"content": {"parts": [{"text": text}]}}]}


class DecodePhotoTests(unittest.TestCase):
    def test_recognises_each_photo_type(self):
        for data, mime_type in (
            (JPEG, "image/jpeg"),
            (b"\x89PNG\r\n\x1a\n rest", "image/png"),
            (b"RIFF\x00\x00\x00\x00WEBP rest", "image/webp"),
        ):
            with self.subTest(mime_type=mime_type):
                photo = decode_photo(base64.b64encode(data).decode())
                self.assertEqual((photo.data, photo.mime_type), (data, mime_type))

    def test_refuses_anything_else(self):
        for text in ("", "not base64!", base64.b64encode(b"%PDF-1.7").decode()):
            with self.subTest(text=text), self.assertRaises(InvalidPhotoError):
                decode_photo(text)

    def test_refuses_a_photo_over_the_limit(self):
        with mock.patch.object(gemini_client, "MAX_PHOTO_BASE64_LENGTH", 8):
            with self.assertRaises(PhotoTooLargeError):
                decode_photo(base64.b64encode(JPEG).decode())


class GeminiClientTests(unittest.TestCase):
    def setUp(self):
        self.client = GeminiClient(GeminiConfig(api_key="test-key", model="test-model"))

    def test_sends_the_parts_and_reads_the_json_answer(self):
        with mock.patch.object(
            self.client, "_post_generate_content", return_value=_answer('{"a": 1}')
        ) as post:
            result = self.client.generate_json(
                [text_part("Read this"), image_part(JPEG, "image/jpeg")],
                response_schema={"type": "OBJECT"},
            )
        self.assertEqual(result, {"a": 1})
        payload = post.call_args.args[0]
        text, image = payload["contents"][0]["parts"]
        self.assertEqual(text, {"text": "Read this"})
        self.assertEqual(base64.b64decode(image["inline_data"]["data"]), JPEG)
        self.assertEqual(payload["generationConfig"]["responseSchema"], {"type": "OBJECT"})

    def test_unusable_answers_raise(self):
        for response in ({}, {"candidates": []}, _answer("sorry"), _answer("[1]"), _answer("")):
            with self.subTest(response=response):
                with mock.patch.object(
                    self.client, "_post_generate_content", return_value=response
                ), self.assertRaises(GeminiError):
                    self.client.generate_json([text_part("x")])

    def test_quota_errors_are_flagged_and_hide_googles_message(self):
        for code, is_quota in ((429, True), (500, False)):
            failure = error.HTTPError(
                "https://x", code, "no", {}, io.BytesIO(json.dumps({"error": "secret"}).encode())
            )
            with self.subTest(code=code), mock.patch.object(
                gemini_client.request, "urlopen", side_effect=failure
            ), self.assertRaises(GeminiError) as caught:
                self.client.generate_json([text_part("x")])
            self.assertEqual(caught.exception.is_quota_exceeded, is_quota)
            self.assertNotIn("secret", str(caught.exception))

    def test_needs_an_api_key(self):
        with self.assertRaises(GeminiConfigError):
            GeminiClient(GeminiConfig(api_key=" ")).generate_json([text_part("x")])


if __name__ == "__main__":
    unittest.main()
