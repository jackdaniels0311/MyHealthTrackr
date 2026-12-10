import support  # noqa: F401  (must come before app imports)

import base64
import unittest

from app.models import User, UserAvatar
from app.schemas import AVATAR_MAX_IMAGE_BYTES
from support import ApiTestCase

# The smallest valid-looking headers are enough: the API only checks the type.
JPEG = b"\xff\xd8\xff\xe0" + b"\x00" * 64
PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 64


def b64(data: bytes) -> str:
    return base64.b64encode(data).decode("ascii")


class AvatarTests(ApiTestCase):
    def test_no_avatar_returns_empty_fields(self):
        response = self.client.get("/users/me/avatar")
        self.assertStatus(response, 200)
        self.assertEqual(
            response.json(),
            {"preset": None, "image_base64": None, "updated_at": None},
        )

    def test_set_preset(self):
        response = self.client.put("/users/me/avatar", json={"preset": "runner"})
        self.assertStatus(response, 200)
        body = response.json()
        self.assertEqual(body["preset"], "runner")
        self.assertIsNone(body["image_base64"])
        self.assertIsNotNone(body["updated_at"])
        self.assertEqual(self.client.get("/users/me/avatar").json()["preset"], "runner")

    def test_upload_jpeg_and_png(self):
        for data in (JPEG, PNG):
            response = self.client.put("/users/me/avatar", json={"image_base64": b64(data)})
            self.assertStatus(response, 200)
            self.assertEqual(base64.b64decode(response.json()["image_base64"]), data)

    def test_photo_replaces_preset_and_preset_replaces_photo(self):
        self.client.put("/users/me/avatar", json={"preset": "runner"})
        body = self.client.put("/users/me/avatar", json={"image_base64": b64(JPEG)}).json()
        self.assertIsNone(body["preset"])

        body = self.client.put("/users/me/avatar", json={"preset": "leaf"}).json()
        self.assertEqual(body["preset"], "leaf")
        self.assertIsNone(body["image_base64"])
        with self.db() as db:
            self.assertIsNone(db.get(UserAvatar, 1).image)

    def test_rejects_bad_requests(self):
        cases = [
            {},
            {"preset": "runner", "image_base64": b64(JPEG)},
            {"preset": "Not Valid!"},
            {"image_base64": b64(b"GIF89a" + b"\x00" * 10)},
            {"image_base64": "not base64 at all ***"},
        ]
        for payload in cases:
            with self.subTest(payload=payload):
                self.assertStatus(self.client.put("/users/me/avatar", json=payload), 422)

    def test_rejects_oversized_image(self):
        big = JPEG + b"\x00" * AVATAR_MAX_IMAGE_BYTES
        response = self.client.put("/users/me/avatar", json={"image_base64": b64(big)})
        self.assertIn(response.status_code, (413, 422))

    def test_delete_clears_avatar(self):
        self.client.put("/users/me/avatar", json={"preset": "runner"})
        self.assertStatus(self.client.delete("/users/me/avatar"), 204)
        self.assertIsNone(self.client.get("/users/me/avatar").json()["preset"])
        # Deleting again is fine.
        self.assertStatus(self.client.delete("/users/me/avatar"), 204)

    def test_avatar_is_per_user(self):
        self.client.put("/users/me/avatar", json={"preset": "runner"})
        self.login_as(2)
        self.assertIsNone(self.client.get("/users/me/avatar").json()["preset"])

    def test_deleting_user_removes_avatar(self):
        self.client.put("/users/me/avatar", json={"image_base64": b64(JPEG)})
        self.assertStatus(self.client.delete("/users/1"), 204)
        with self.db() as db:
            self.assertIsNone(db.get(User, 1))
            self.assertIsNone(db.get(UserAvatar, 1))

    def test_needs_sign_in(self):
        self.logout()
        self.assertStatus(self.client.get("/users/me/avatar"), 401)


if __name__ == "__main__":
    unittest.main()
