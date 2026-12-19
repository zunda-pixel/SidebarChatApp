import json
from pathlib import Path
import subprocess
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch

import run
from video_sync import marker_window, merge_alignments, sync_recording


class RotatingVideoSyncTests(unittest.TestCase):
    def trace(self):
        return {
            "environment": {"windowSize": {"width": 669, "height": 951}},
            "syncMarkers": [
                {"name": "start", "frame": {"x": 0, "y": 629, "width": 40, "height": 40}},
                {"name": "end", "frame": {"x": 0, "y": 911, "width": 40, "height": 40}},
            ],
            "events": [{"name": "production-open"}],
            "frames": [{"actual": "geometry"}],
        }

    def record(self, offset):
        return {"offset": offset, "errorBound": 0.03, "matchedEdges": 2,
                "videoFrameCount": 100, "videoMedianFrameInterval": 1 / 60, "videoPath": "video.mp4"}

    def test_each_marker_uses_its_window_without_changing_measured_geometry(self):
        windows = []

        def cli(command, **kwargs):
            path = Path(command[command.index("--trace") + 1])
            projection = json.loads(path.read_text())
            windows.append(projection["environment"]["windowSize"])
            self.assertEqual(len(projection["syncMarkers"]), 1)
            projection["videoSync"] = self.record(-10 if len(windows) == 1 else -10.06)
            path.write_text(json.dumps(projection))
            return subprocess.CompletedProcess(command, 0, stdout="aligned", stderr="")

        original = self.trace()
        with tempfile.TemporaryDirectory() as folder:
            trace_path = Path(folder) / "trace.json"
            trace_path.write_text(json.dumps(original))
            with patch("video_sync.subprocess.run", side_effect=cli):
                result = sync_recording("cli", trace_path, "video.mp4")
            self.assertEqual(result.returncode, 0)
            actual = json.loads(trace_path.read_text())
            for key in original:
                self.assertEqual(actual[key], original[key])
            self.assertEqual(windows, [{"width": 951, "height": 669}, {"width": 669, "height": 951}])
            self.assertEqual(actual["videoSync"]["matchedEdges"], 4)
            self.assertAlmostEqual(actual["videoSync"]["offset"], -10.03)
            self.assertAlmostEqual(actual["videoSync"]["errorBound"], 0.06)
            self.assertEqual(len(json.loads((Path(folder) / "sync-markers.json").read_text())), 2)

    def test_missing_marker_leaves_trace_unchanged(self):
        original = json.dumps(self.trace())
        calls = 0

        def cli(command, **kwargs):
            nonlocal calls
            calls += 1
            if calls == 2:
                return subprocess.CompletedProcess(command, 2, stdout="", stderr="no marker")
            path = Path(command[command.index("--trace") + 1])
            projection = json.loads(path.read_text())
            projection["videoSync"] = self.record(-10)
            path.write_text(json.dumps(projection))
            return subprocess.CompletedProcess(command, 0, stdout="aligned", stderr="")

        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "trace.json"
            path.write_text(original)
            with patch("video_sync.subprocess.run", side_effect=cli):
                result = sync_recording("cli", path, "video.mp4")
            self.assertEqual(result.returncode, 2)
            self.assertIn("end", result.stderr)
            self.assertEqual(path.read_text(), original)

    def test_rejects_unrelated_window_and_recording(self):
        marker = self.trace()["syncMarkers"][0]
        with self.assertRaisesRegex(ValueError, "either window orientation"):
            marker_window(marker, {"width": 100, "height": 200})
        with self.assertRaisesRegex(ValueError, "same recording"):
            merge_alignments([self.record(0), {**self.record(0), "videoFrameCount": 200}])

    def test_recorded_run_is_inconclusive_when_sync_fails(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)

            def launch(*args, **kwargs):
                data = root / "tmp" / "AnimationTesting"
                data.mkdir(parents=True)
                (data / "open-conversation.json").write_text("{}")
                (data / "open-conversation.suite.json").write_text("{}")
                (data / "open-conversation.ready").write_text(kwargs["env"]["SIMCTL_CHILD_ANIMATION_TESTING_RUN_ID"])

            args = SimpleNamespace(physical=False, device="sim", defect=None, performance=False, cadence_only=False,
                                   time_scale=1, record=True, xctrace=False, timeout=1, rotate_back=False, cli="cli")
            recorder = Mock()
            with patch.object(run, "container", return_value=root), \
                 patch.object(run.time, "sleep"), \
                 patch.object(run.subprocess, "Popen", return_value=recorder), \
                 patch.object(run.subprocess, "run", side_effect=launch), \
                 patch.object(run, "sync_recording", return_value=subprocess.CompletedProcess([], 2, stdout="", stderr="no marker")), \
                 patch.object(run, "evaluate_run", return_value={"status": "pass", "exit": 0}):
                result = run.run_once(args, "open-conversation", 1, root / "out")
            self.assertEqual(result["status"], "inconclusive")
            self.assertEqual(result["exit"], 2)
            recorder.send_signal.assert_called_once()


if __name__ == "__main__":
    unittest.main()
