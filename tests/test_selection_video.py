"""Regression coverage using the current default-size, unscrolled Duo list."""
from pathlib import Path
import subprocess
import unittest

from verify_selection_video import divider_x, list_edge


class SelectionRowTrackingTests(unittest.TestCase):
    def test_tracks_preview_row_and_recovers_list_edge(self):
        fixture = Path(__file__).parent / "fixtures" / "selection-row5.png"
        frame = subprocess.check_output([
            "ffmpeg", "-v", "error", "-i", str(fixture),
            "-f", "rawvideo", "-pix_fmt", "rgb24", "pipe:1",
        ])
        # The screenshot has Avery Brooks selected, with the divider at x=319.
        # The old 53 pt stride sampled unselected Sam Rivera and returned None.
        edge = list_edge(frame, 5)
        self.assertIsNotNone(edge)
        self.assertLessEqual(abs(edge - 319), 2)
        self.assertLessEqual(abs(divider_x(frame, edge) - edge), 2)
        self.assertEqual(list_edge(frame), edge)
        self.assertIsNone(list_edge(frame, 3))
        self.assertIsNone(list_edge(frame, 10))


if __name__ == "__main__":
    unittest.main()
