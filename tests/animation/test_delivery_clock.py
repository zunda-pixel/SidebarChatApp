import copy
import unittest
from delivery_clock import timing_inputs, merge_results, VERSION


class DeliveryClockTests(unittest.TestCase):
    def fixture(self):
        trace = dict(scenario=dict(parameters=dict(sampleDeliveryClock=VERSION)), events=[
            dict(name="sample.delivery", kind="instant", time=t, input=dict(index=str(i))) for i, t in enumerate([0.53, 0.55, 0.57])
        ], frames=[dict(index=i, time=t, observations=[dict(id="message.0")]) for i, t in enumerate([0.39, 0.51, 0.55])])
        suite = dict(id="opening", checks=[dict(id="cadence", type="callbackGaps", maximumInterval=.05,
                                               minimumFrames=3, includesPrecedingInterval=False, required=True),
                                          dict(id="geometry", type="continuity", allowance=1, required=True)])
        return trace, suite

    def test_exact_samples_and_limits_leave_geometry_untouched(self):
        trace, suite = self.fixture()
        original = copy.deepcopy((trace, suite))
        timing, callbacks = timing_inputs(trace, suite)
        self.assertEqual((trace, suite), original)
        self.assertEqual(len(timing['frames']), len(trace['frames']))
        self.assertEqual([f['time'] for f in timing['frames']], [.53, .55, .57])
        self.assertEqual(callbacks['checks'], [suite['checks'][0]])
        self.assertTrue(all(not f['observations'] for f in timing['frames']))

    def test_missing_and_mismatched_samples_fail_closed(self):
        trace, suite = self.fixture()
        trace['events'].pop()
        with self.assertRaises(ValueError): timing_inputs(trace, suite)
        trace, suite = self.fixture()
        trace['events'][0]['input']['index'] = '2'
        with self.assertRaises(ValueError): timing_inputs(trace, suite)

    def test_callback_pass_never_erases_geometry_failure(self):
        _, suite = self.fixture()
        raw = dict(results=[dict(id='cadence', status='inconclusive', required=True),
                            dict(id='geometry', status='fail', required=True, findings=['44 pt jump'])])
        callbacks = dict(results=[dict(id='cadence', status='pass', required=True)])
        combined, code = merge_results(raw, callbacks, dict(checks=[suite['checks'][0]]))
        self.assertEqual(code, 1)
        self.assertEqual(combined['results'][1], raw['results'][1])
        self.assertEqual(raw['results'][0]['status'], 'inconclusive')
        with self.assertRaises(ValueError): merge_results(raw, dict(results=[]), dict(checks=[suite['checks'][0]]))

    def test_real_stall_retains_failure(self):
        _, suite = self.fixture()
        report, code = merge_results(dict(results=[dict(id='cadence', status='pass', required=True)]),
                                    dict(results=[dict(id='cadence', status='fail', required=True)]),
                                    dict(checks=[suite['checks'][0]]))
        self.assertEqual(code, 1)
        self.assertEqual(report['results'][0]['status'], 'fail')
