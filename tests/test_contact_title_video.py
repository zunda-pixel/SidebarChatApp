"""Ignore recording fringes while still rejecting an independently moving title."""
import contextlib
import io
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch

from verify_contact_title_video import geometry, verify
from verify_contact_video import WIDTH


class ContactTitleVideoTests(unittest.TestCase):
    def frame(self):
        return subprocess.check_output([
            "ffmpeg", "-v", "error", "-i",
            str(Path(__file__).parent / "fixtures/contact-title-compression.png"),
            "-f", "rawvideo", "-pix_fmt", "rgb24", "pipe:1",
        ])

    def test_measures_the_bubble_instead_of_its_compression_fringe(self):
        # The recording has a pale 22 pt fringe before the solid bubble background.
        avatar, bubble, _ = geometry(self.frame())
        self.assertEqual(avatar, 376)
        self.assertLessEqual(abs(bubble - 370), 1)

    def test_ignores_isolated_pixels_and_divider_beside_small_text(self):
        frame = bytearray(self.frame())

        def paint(x, y, count, color):
            start = (y * WIDTH + x) * 3
            frame[start:start + count * 3] = bytes(color) * count

        for y in range(36, 60):
            paint(865, y, 1, (38, 99, 110))
        frame[90 * WIDTH * 3:] = b"\xff" * (len(frame) - 90 * WIDTH * 3)
        grey = (232, 232, 234)
        for y in range(120, 150):
            paint(350, y, 1, grey)
            paint(370, y, 100, grey)
        paint(390, 124, 60, (0, 0, 0))
        self.assertEqual(geometry(frame), (376, 370, 34))

    def test_rejects_transient_avatar_stretch(self):
        original = self.frame()
        stretched = bytearray(original)
        for y in range(36, 60):
            start = (y * WIDTH + 408) * 3
            stretched[start:start + 15 * 3] = original[start:start + 3] * 15
        recording = [original] * 15 + [bytes(stretched)] + [original] * 15
        with patch("verify_contact_title_video.frames", return_value=iter(recording)):
            with self.assertRaisesRegex(ValueError, "Title avatar width changed"):
                verify("stretched-avatar", 6)

    def test_still_rejects_title_motion_relative_to_the_bubble(self):
        original = self.frame()
        shifted = bytearray(original)
        for y in range(20, 80):
            start, end = (y * WIDTH + 350) * 3, (y * WIDTH + 600) * 3
            shifted[start + 12 * 3:end + 12 * 3] = original[start:end]
        recording = [original] * 20 + [bytes(shifted)] * 10
        with patch("verify_contact_title_video.frames", return_value=iter(recording)), contextlib.redirect_stdout(io.StringIO()):
            with self.assertRaisesRegex(ValueError, "Title drifted 12 pt"):
                verify("shifted-title", 6)


if __name__ == "__main__":
    unittest.main()
