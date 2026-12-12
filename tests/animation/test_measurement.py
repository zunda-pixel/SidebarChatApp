import copy
import json
from pathlib import Path
import tempfile
import unittest
from measurement import callback_suite, validate_pair, merge_results, combine_report, selection_latency_ms


class MeasurementTests(unittest.TestCase):
    def test_selection_latency_excludes_previous_frame_and_markers(self):
        trace = dict(events=[dict(name='scenario.step', time=.4)],
                     frames=[dict(time=.38), dict(time=.41, label='marker'), dict(time=.48)])
        self.assertAlmostEqual(selection_latency_ms(trace), 80)
        trace['frames'].pop()
        self.assertIsNone(selection_latency_ms(trace))

    def fixture(self):
        geometry = dict(runKind='functional', scenario=dict(id='open', steps=[dict(action='select')],
                        parameters=dict(measurementMode='geometry', defect='none', timeScale='1.0')),
                        environment=dict(appBundleID='fixture', appVersion='1', appBuild='1', buildConfiguration='Debug',
                        osVersion='27.3', deviceModel='fixture', isSimulator=True, windowSize=dict(width=951, height=669),
                        displayScale=3, appearance='light', contentSizeCategory='L', slowAnimations=dict(state='disabled')),
                        sampling=dict(geometrySource='presentation'), frames=[dict(time=.4, observations=[dict(id='message.0')])])
        suite = dict(id='open', checks=[dict(id='cadence', type='callbackGaps', maximumInterval=.05,
                                           minimumFrames=3, includesPrecedingInterval=False, required=True),
                                      dict(id='geometry', type='continuity', allowance=1, required=True)])
        cadence = copy.deepcopy(geometry)
        cadence['runKind'] = 'performance'
        cadence['scenario']['parameters']['measurementMode'] = 'cadence'
        cadence['sampling']['geometrySource'] = 'none'
        cadence['frames'] = [dict(time=.4, observations=[])]
        return geometry, cadence, suite

    def test_same_inputs_and_exact_criteria_without_rewriting_traces(self):
        geometry, cadence, suite = self.fixture()
        original = copy.deepcopy((geometry, cadence, suite))
        validate_pair(geometry, cadence, suite, callback_suite(suite))
        self.assertEqual((geometry, cadence, suite), original)
        relaxed = callback_suite(suite)
        relaxed['checks'][0]['minimumFrames'] = 1
        with self.assertRaises(ValueError): validate_pair(geometry, cadence, suite, relaxed)

    def test_other_environment_and_geometry_work_are_rejected(self):
        geometry, cadence, suite = self.fixture()
        cadence['environment']['appearance'] = 'dark'
        with self.assertRaises(ValueError): validate_pair(geometry, cadence, suite, callback_suite(suite))
        geometry, cadence, suite = self.fixture()
        cadence['frames'][0]['observations'] = [dict(id='message.0')]
        with self.assertRaises(ValueError): validate_pair(geometry, cadence, suite, callback_suite(suite))

    def test_cadence_pass_never_erases_geometry_failure(self):
        _, _, suite = self.fixture()
        original = dict(results=[dict(id='cadence', status='inconclusive', required=True),
                                 dict(id='geometry', status='fail', required=True, findings=['44 pt jump'])])
        measured = dict(results=[dict(id='cadence', status='pass', required=True)])
        combined, code = merge_results(original, measured, callback_suite(suite))
        self.assertEqual(code, 1)
        self.assertEqual(combined['results'][1], original['results'][1])
        self.assertEqual(original['results'][0]['status'], 'inconclusive')
        with self.assertRaises(ValueError): merge_results(original, dict(results=[]), callback_suite(suite))

    def test_missing_cadence_is_unsuccessful_and_keeps_original_report(self):
        geometry, _, suite = self.fixture()
        original = dict(results=[dict(id='cadence', status='pass', required=True, summary='raw'),
                                 dict(id='geometry', status='fail', required=True, summary='44 pt jump', findings=['44 pt jump'])])
        with tempfile.TemporaryDirectory() as directory:
            out = Path(directory)
            for name, value in [('trace', geometry), ('suite', suite), ('report', original)]:
                (out / (name + '.json')).write_text(json.dumps(value))
            (out / 'report.txt').write_text('original')
            combined, code = combine_report(out, original, out / 'cadence', 'No completed cadence capture')
            self.assertEqual(code, 1)
            self.assertEqual(combined['results'][0]['status'], 'inconclusive')
            self.assertEqual(combined['results'][1], original['results'][1])
            self.assertEqual(json.loads((out / 'geometry-report.json').read_text()), original)
