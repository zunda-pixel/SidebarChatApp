"""Divider detection on strips cropped from the reported reproduction and a scrolled list."""
from pathlib import Path
import subprocess
import unittest

from verify import verify_conversation_divider_pixels, verify_divider_handle_pixels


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



def frame(width=120, height=200, edge=60, grip=True, background=255, line=198, grip_value=230):
    """A settled divider at `edge`, optionally with a 6 pt grip 44 pt tall at the vertical center."""
    pixels = bytearray([background]) * (width * height)
    for y in range(height):
        pixels[y * width + edge] = line
        if grip and abs(y - height // 2) < 22:
            for x in range(edge - 3, edge + 3):
                pixels[y * width + x] = grip_value
    return width, bytes(pixels)


class DividerHandleTests(unittest.TestCase):
    def test_grip_on_divider(self):
        width, pixels = frame()
        verify_divider_handle_pixels(width, pixels, 60, shown=True)

    def test_grip_in_dark_appearance(self):
        width, pixels = frame(background=0, line=56, grip_value=26)
        verify_divider_handle_pixels(width, pixels, 60, shown=True)

    def test_opaque_grip(self):
        width, pixels = frame(grip_value=199)
        with self.assertRaisesRegex(RuntimeError, "translucent divider grip"):
            verify_divider_handle_pixels(width, pixels, 60, shown=True)

    def test_line_alone_is_not_a_grip(self):
        width, pixels = frame(grip=False)
        verify_divider_handle_pixels(width, pixels, 60, shown=False)
        with self.assertRaisesRegex(RuntimeError, "divider grip centered"):
            verify_divider_handle_pixels(width, pixels, 60, shown=True)

    def test_grip_left_behind_after_expansion(self):
        width, pixels = frame()
        with self.assertRaisesRegex(RuntimeError, "no divider grip"):
            verify_divider_handle_pixels(width, pixels, 60, shown=False)


if __name__ == "__main__":
    unittest.main()
