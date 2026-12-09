import unittest
from pathlib import Path
import ui_snapshots


class UITestDiscoveryTests(unittest.TestCase):
    def test_discovers_class_and_parameterized_swift_testing_suites(self):
        suites = ui_snapshots.test_classes()
        self.assertIn('testLandscapePanesReachTheBottomEdge()', suites['InnerDisplayUITests'])
        self.assertEqual(suites['PortraitContactInspectorUITests'], [
            'testPortraitContactTilesBesideConversation()'])
        self.assertEqual(suites['ComposerMaterialUITests'], [
            'testComposerMatchesMessagesMaterial()'])
        self.assertEqual(suites['VerticalToolbarUITests'], [
            'testLandscapeConversationSizeControlsUseVerticalToolbar()'])
        self.assertEqual(suites['AnimationIntegrationTests'], [
            'testLandscapeRecordedAnimations(_:)', 'testLandscapeSelectMotionDuringDeselect()',
            'testLandscapeOldestMessageDuringResize()', 'testLandscapeMessageDisplayLifetimes()',
            'testLandscapeHingePreservesConversation(_:)'])

    def test_landscape_swift_testing_suite_is_not_run_in_portrait(self):
        jobs = ui_snapshots.make_jobs(['portrait', 'landscape'], ['light'], None)
        matches = [job for job in jobs if job[2] == 'AnimationIntegrationTests']
        self.assertEqual(matches, [('light', 'landscape', 'AnimationIntegrationTests', [])])

    def test_parameterized_method_filter_uses_swift_testing_selector(self):
        jobs = ui_snapshots.make_jobs(['landscape'], ['light'],
                                     'AnimationIntegrationTests/testLandscapeRecordedAnimations')
        self.assertEqual(jobs[0][2], 'AnimationIntegrationTests/testLandscapeRecordedAnimations(_:)')

    def test_unparameterized_class_method_filter_uses_swift_testing_selector(self):
        jobs = ui_snapshots.make_jobs(['landscape'], ['light'],
                                     'InnerDisplayUITests/testLandscapePanesReachTheBottomEdge')
        self.assertEqual(jobs[0][2], 'InnerDisplayUITests/testLandscapePanesReachTheBottomEdge()')

    def test_all_ui_suites_share_device_ownership(self):
        for source in (ui_snapshots.ROOT / ui_snapshots.TARGET).glob('*.swift'):
            text = source.read_text()
            if '@Suite(' in text:
                self.assertIn('UITestDeviceTrait()', text, source.name)

    def test_ui_test_sources_do_not_reintroduce_xctest(self):
        for source in (ui_snapshots.ROOT / ui_snapshots.TARGET).glob('*.swift'):
            self.assertNotRegex(source.read_text(),
                                r'\b(?:XCTestCase|XCTestExpectation|XCTAssert\w*|XCTSkip\w*|XCTAttachment|XCTWaiter)\b|import XCTest',
                                source.name)


class BuildResultTests(unittest.TestCase):
    def test_rejects_zero_exit_with_compiler_error_and_keeps_log(self):
        import subprocess
        import tempfile
        from ui_snapshots import require_clean_build
        text = "** TEST BUILD SUCCEEDED **\nerror: command exited zero without output\n"
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "build.log"
            with self.assertRaisesRegex(SystemExit, "Build did not succeed cleanly"):
                require_clean_build(subprocess.CompletedProcess([], 0, text, ""), path)
            self.assertEqual(path.read_text(), text)

    def test_requires_success_banner_and_zero_exit(self):
        import subprocess
        import tempfile
        from ui_snapshots import require_clean_build
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "build.log"
            for code, text in [(0, ""), (65, "** TEST BUILD SUCCEEDED **")]:
                with self.subTest(code=code), self.assertRaises(SystemExit):
                    require_clean_build(subprocess.CompletedProcess([], code, text, ""), path)
            require_clean_build(subprocess.CompletedProcess([], 0, "** TEST BUILD SUCCEEDED **", ""), path)


if __name__ == "__main__":
    unittest.main()
