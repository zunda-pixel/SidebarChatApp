import unittest

from verify_search_video import failures


class SearchVideoTests(unittest.TestCase):
    def test_accepts_fast_motion_and_repeated_recording_frames(self):
        self.assertEqual(failures([34, 72, 102, 137, 159, 194, 231, 242, 270, 270, 311, 324]), [])
        self.assertEqual(failures([368, 354, 341, 300, 300, 200, 165, 149, 119]), [])

    def test_rejects_a_frame_without_the_field(self):
        found = failures([594, 600, None, 606, 610])
        self.assertEqual(len(found), 1)
        self.assertIn("frame 2", found[0])
        self.assertIn("not drawn", found[0])

    def test_rejects_a_one_frame_jump_that_returns(self):
        found = failures([367, 367, 368, 326, 368, 368])
        self.assertEqual(len(found), 1)
        self.assertIn("frame 3", found[0])
        self.assertIn("-42 pt", found[0])

    def test_accepts_a_small_wobble(self):
        self.assertEqual(failures([680, 700, 682, 698, 684]), [])


if __name__ == "__main__":
    unittest.main()
