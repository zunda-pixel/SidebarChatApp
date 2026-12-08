import unittest
import ui_snapshots


class UITestDiscoveryTests(unittest.TestCase):
    def test_discovers_xctest_and_parameterized_swift_testing(self):
        suites = ui_snapshots.test_classes()
        self.assertIn('testLandscapePanesReachTheBottomEdge', suites['InnerDisplayUITests'])
        self.assertEqual(suites['AnimationIntegrationTests'], [
            'testLandscapeRecordedAnimations(_:)', 'testLandscapeHingePreservesConversation(_:)'])

    def test_landscape_swift_testing_suite_is_not_run_in_portrait(self):
        jobs = ui_snapshots.make_jobs(['portrait', 'landscape'], ['light'], None)
        matches = [job for job in jobs if job[2] == 'AnimationIntegrationTests']
        self.assertEqual(matches, [('light', 'landscape', 'AnimationIntegrationTests', [])])

    def test_parameterized_method_filter_uses_swift_testing_selector(self):
        jobs = ui_snapshots.make_jobs(['landscape'], ['light'],
                                     'AnimationIntegrationTests/testLandscapeRecordedAnimations')
        self.assertEqual(jobs[0][2], 'AnimationIntegrationTests/testLandscapeRecordedAnimations(_:)')
