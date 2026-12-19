"""Regression coverage using the current default-size, unscrolled Duo list."""
from pathlib import Path
import contextlib
import io
import subprocess
import unittest
from unittest.mock import patch

from verify_selection_video import WIDTH, divider_x, list_edge, sidebar_width, verify


class SelectionRowTrackingTests(unittest.TestCase):
    def frame(self, name):
        fixture = Path(__file__).parent / "fixtures" / name
        return subprocess.check_output([
            "ffmpeg", "-v", "error", "-i", str(fixture),
            "-f", "rawvideo", "-pix_fmt", "rgb24", "pipe:1",
        ])

    def test_tracks_preview_row_and_recovers_list_edge(self):
        frame = self.frame("selection-row5.png")
        # The screenshot has Avery Brooks selected, with the divider at x=319.
        # The old 53 pt stride sampled unselected Sam Rivera and returned None.
        edge = list_edge(frame, 5)
        self.assertIsNotNone(edge)
        self.assertLessEqual(abs(edge - 319), 2)
        self.assertLessEqual(abs(divider_x(frame, edge) - edge), 2)
        self.assertEqual(list_edge(frame), edge)
        self.assertIsNone(list_edge(frame, 3))
        self.assertIsNone(list_edge(frame, 10))

    def test_sidebar_width_excludes_moving_row_avatars(self):
        # Captured 7.367 s into the interrupted row-3 selection recording.
        # The avatar reaches x=252; the sidebar itself ends at x=177.
        frame = self.frame("selection-interrupted.png")
        self.assertEqual(sidebar_width(frame), 178)
        self.assertEqual(sidebar_width(self.frame("selection-row5.png")), 0)

    def test_reversal_tracks_the_incoming_detail_separately_from_the_list(self):
        recording = [self.frame("selection-reversing.png"), self.frame("selection-row3.png")]
        with patch("verify_selection_video.frames", return_value=iter(recording)), contextlib.redirect_stdout(io.StringIO()):
            verify("captured-reversal", row=3, interrupted=True)
        # The ordinary open must still keep the title and message with the list edge.
        with patch("verify_selection_video.frames", return_value=iter(recording)):
            with self.assertRaisesRegex(ValueError, "title changes spacing"):
                verify("captured-reversal", row=3)

    def test_native_reversal_tracks_the_pane_while_it_coasts_then_reverses(self):
        recording = [self.frame("selection-native-" + name + ".png")
                     for name in ("coasting", "turning", "incoming", "settled")]
        with patch("verify_selection_video.frames", return_value=iter(recording)), contextlib.redirect_stdout(io.StringIO()):
            verify("native-reversal", row=2, interrupted=True)

    def test_native_reversal_rejects_a_clipped_name_and_independent_title_motion(self):
        original = self.frame("selection-native-incoming.png")
        final = self.frame("selection-native-settled.png")
        # Native title at x=434…542. Remove the trailing name while keeping its avatar.
        clipped = bytearray(original)
        for y in range(33, 46):
            start, end = (y * WIDTH + 515) * 3, (y * WIDTH + 555) * 3
            clipped[start:end] = b"\xff" * (end - start)
        # Move the title alone 12 px, leaving the received message stationary.
        shifted = bytearray(original)
        for y in range(19, 58):
            start, end = (y * WIDTH + 425) * 3, (y * WIDTH + 565) * 3
            shifted[start:end] = b"\xff" * 36 + original[start:end - 36]
        for name, frame, error in [("clipped", clipped, "title is clipped"),
                                   ("shifted", shifted, "message shifts relative")]:
            with self.subTest(name=name), patch("verify_selection_video.frames", return_value=iter([bytes(frame), final])):
                with self.assertRaisesRegex(ValueError, error):
                    verify(name, row=2, interrupted=True)

    def test_reversal_still_rejects_vertical_message_motion(self):
        original = self.frame("selection-reversing.png")
        shifted = bytearray(original)
        for y in range(84, 104):
            start, end = (y * WIDTH + 435) * 3, (y * WIDTH + 693) * 3
            shifted[start:end] = (
                original[start + 8 * WIDTH * 3:end + 8 * WIDTH * 3]
                if y + 8 < 104 else b"\xff" * (end - start)
            )
        recording = [bytes(shifted), self.frame("selection-row3.png")]
        with patch("verify_selection_video.frames", return_value=iter(recording)):
            with self.assertRaisesRegex(ValueError, "message moves vertically"):
                verify("shifted-reversal", row=3, interrupted=True)


if __name__ == "__main__":
    unittest.main()
