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
        avatar, bubble = geometry(self.frame())
        self.assertEqual(avatar, 376)
        self.assertLessEqual(abs(bubble - 370), 1)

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
