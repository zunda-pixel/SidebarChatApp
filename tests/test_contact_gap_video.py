import unittest
from verify_contact_gap_video import bubble_bottom


class ContactGapVideoTests(unittest.TestCase):
    def test_latest_bubble_bottom_ignores_sparse_compression_noise(self):
        frame = bytearray([255] * (30 * 8 * 3))
        for x in range(5, 25):
            frame[(3 * 30 + x) * 3:(3 * 30 + x) * 3 + 3] = bytes((0, 136, 255))
        frame[(7 * 30 + 10) * 3:(7 * 30 + 10) * 3 + 3] = bytes((0, 136, 255))
        self.assertEqual(bubble_bottom(frame, 30, 8), 3)

    def test_missing_bubble_is_inconclusive(self):
        with self.assertRaises(ValueError):
            bubble_bottom(bytes([255] * 30 * 8 * 3), 30, 8)
