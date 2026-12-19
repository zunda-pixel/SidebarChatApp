import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from types import SimpleNamespace
import run


class PublicationTests(unittest.TestCase):
    def test_rotation_lead_is_forwarded_and_incomplete_request_is_not_executed(self):
        scenario = 'rotate-during-open'
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            folder = root / 'tmp' / 'AnimationTesting'
            args = SimpleNamespace(
                device='fixture', physical=False, xctrace=False, timeout=20, time_scale=1,
                rotation_latency=1.05, defect=None, performance=False, cadence_only=False,
                record=False, rotate_back=False,
            )
            for request in ('rotate', 'rotate portrait'):
                with self.subTest(request=request):
                    rotations = []

                    def execute(command, **kwargs):
                        if 'launch' in command:
                            env = kwargs['env']
                            self.assertEqual(env['SIMCTL_CHILD_ANIMATION_TESTING_ROTATION_LATENCY'], '1.05')
                            folder.mkdir(parents=True)
                            (folder / 'host-request').write_text(request)
                        elif command[:3] == ['sim-use', 'ios', 'rotate']:
                            rotations.append(command[3])

                    with patch.object(run, 'container', return_value=root), \
                            patch.object(run.subprocess, 'run', side_effect=execute), \
                            patch.object(run.time, 'sleep'), \
                            patch.object(run, 'results_ready', side_effect=[False, True, False]):
                        result = run.run_once(args, scenario, 1, root / 'out')
                    self.assertEqual(result['status'], 'inconclusive')
                    self.assertEqual(rotations, ['portrait', 'landscape-left'] if 'portrait' in request else [])

    def test_raw_trace_is_not_completion_and_stale_run_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            marker = folder / 'scenario.ready'
            (folder / 'trace.json').write_text('saved raw trace')
            suite = folder / 'suite.json'
            suite.write_text('initial unresolved suite')
            self.assertFalse(run.results_ready(marker, 'current-run'))
            marker.write_text('previous-run')
            self.assertFalse(run.results_ready(marker, 'current-run'))
            suite.write_text('completed suite, with original limits')
            marker.write_text('current-run')
            self.assertTrue(run.results_ready(marker, 'current-run'))
            self.assertEqual(suite.read_text(), 'completed suite, with original limits')

    def test_device_does_not_copy_trace_until_matching_publication(self):
        with tempfile.TemporaryDirectory() as directory:
            out = Path(directory)
            calls = []
            marker_reads = 0

            def device_copy(args, source, destination):
                nonlocal marker_reads
                calls.append(source)
                if source.endswith('.ready'):
                    marker_reads += 1
                    destination.write_text('old-run' if marker_reads == 1 else 'current-run')
                else:
                    self.assertGreaterEqual(marker_reads, 2)
                    destination.write_text('{}')
                return True

            args = SimpleNamespace(device='fixture', xctrace=False, timeout=20)
            environment = dict(SIMCTL_CHILD_ANIMATION_TESTING_RUN_ID='current-run')
            with patch.object(run, 'device_copy', side_effect=device_copy), patch.object(run.subprocess, 'run'), patch.object(run.time, 'sleep'):
                self.assertTrue(run.run_on_device(args, 'scenario', 1, out, environment))
            self.assertEqual(calls, ['tmp/AnimationTesting/scenario.ready', 'tmp/AnimationTesting/scenario.ready',
                                     'tmp/AnimationTesting/scenario.json', 'tmp/AnimationTesting/scenario.suite.json'])
