"""Divider detection on strips cropped from the reported reproduction and a scrolled list."""
from pathlib import Path
import subprocess
import unittest

from verify import verify_conversation_divider_pixels


class ConversationDividerTests(unittest.TestCase):
    def pixels(self, name):
        path = Path(__file__).parent / "fixtures" / name
        return subprocess.check_output([
            "ffmpeg", "-v", "error", "-i", str(path), "-frames:v", "1",
            "-f", "rawvideo", "-pix_fmt", "gray", "pipe:1",
        ])

    def test_visible_divider_beside_scrollbar(self):
        verify_conversation_divider_pixels(31, self.pixels("divider-with-scrollbar.png"), 15)

    def test_missing_divider_after_contact(self):
        with self.assertRaisesRegex(RuntimeError, "continuous conversation divider"):
            verify_conversation_divider_pixels(31, self.pixels("divider-missing-contact.png"), 15)


if __name__ == "__main__":
    unittest.main()
