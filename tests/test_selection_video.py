"""Regression coverage using the current default-size, unscrolled Duo list."""
from pathlib import Path
import subprocess
import unittest

from verify_selection_video import divider_x, list_edge, sidebar_width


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


if __name__ == "__main__":
    unittest.main()
