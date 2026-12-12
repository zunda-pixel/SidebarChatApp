import json
from pathlib import Path
import subprocess
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import run


class EvaluationTests(unittest.TestCase):
    def test_only_first_portrait_sample_can_establish_rotation_during_open(self):
        def portrait(time):
            return dict(time=time, name='state', kind='state', input={'orientation': 'portrait'})

        opening = [dict(time=1.6, name='transition.open', kind='begin'),
                   dict(time=2.0, name='transition.open', kind='end')]
        self.assertTrue(run.rotation_overlapped_open(opening + [portrait(1.8)]))
        self.assertFalse(run.rotation_overlapped_open(opening + [portrait(1.9), portrait(1.3)]))
        self.assertFalse(run.rotation_overlapped_open(opening + [portrait(2.1)]))
        self.assertFalse(run.rotation_overlapped_open(opening))

    def test_stale_report_cannot_turn_missing_evaluation_into_pass(self):
        with tempfile.TemporaryDirectory() as directory:
            out = Path(directory)
            (out / 'report.json').write_text(json.dumps(dict(results=[])))
            (out / 'report.txt').write_text('old pass')
            with patch.object(run.subprocess, 'run', return_value=subprocess.CompletedProcess([], 0, stdout='', stderr='')):
                result = run.evaluate_run(SimpleNamespace(cli='fixture'), 1, out, [])
            self.assertEqual(result['status'], 'inconclusive')
            self.assertEqual(result['exit'], 2)
            self.assertIn('fresh report', result['error'])
            self.assertFalse((out / 'report.json').exists())

    def test_slow_capture_requires_measured_slow_animations(self):
        with tempfile.TemporaryDirectory() as directory:
            out = Path(directory)
            (out / 'trace.json').write_text(json.dumps(dict(environment=dict(slowAnimations=dict(state='disabled')))))
            with patch.object(run.subprocess, 'run') as evaluate:
                result = run.evaluate_run(SimpleNamespace(expect_slow_animations='enabled'), 1, out, [])
            self.assertEqual(result['status'], 'inconclusive')
            self.assertIn('captured disabled', result['error'])
            evaluate.assert_not_called()
