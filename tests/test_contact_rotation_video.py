"""Captured rotation frames must distinguish the contact from outgoing blue bubbles."""
from pathlib import Path
import subprocess
import unittest

from verify_contact_rotation_video import largest_avatar


class ContactRotationVideoTests(unittest.TestCase):
    def frame(self, name):
        path = Path(__file__).parent / 'fixtures' / 'contact_rotation' / name
        return subprocess.check_output([
            'ffmpeg', '-v', 'error', '-i', str(path), '-pix_fmt', 'rgb24', '-f', 'rawvideo', 'pipe:1'
        ])

    def test_large_contact_avatar_is_visible_in_landscape(self):
        self.assertGreaterEqual(largest_avatar(self.frame('contact.png'), 224, 318), 180)

    def test_native_rotation_keeps_a_visible_contact_detectable(self):
        self.assertGreaterEqual(largest_avatar(self.frame('rotating-contact.png'), 224, 318), 180)

    def test_recording_color_shift_does_not_hide_the_contact(self):
        for name in ('color-shift-contact.png', 'color-shift-rotating-contact.png'):
            with self.subTest(frame=name):
                self.assertGreaterEqual(largest_avatar(self.frame(name), 224, 318), 180)

    def test_conversation_bubbles_cannot_hide_a_missing_contact(self):
        self.assertLess(largest_avatar(self.frame('missing-contact.png'), 224, 318), 180)


if __name__ == '__main__':
    unittest.main()
