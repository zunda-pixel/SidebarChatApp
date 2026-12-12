import re
import unittest
from pathlib import Path
import ui_snapshots


def recorded_animation_scenarios(source):
    """Read only the literal arguments attached to the recorded animation test."""
    match = re.search(
        r'^[ \t]*@Test\s*\(\s*arguments\s*:\s*\[([^\]]*)\]\s*,?\s*\)'
        r'\s*func\s+testLandscapeRecordedAnimations\s*\(',
        source, re.MULTILINE)
    if not match:
        return set()
    return set(re.findall(r'(?:^|,)\s*"([^"]+)"\s*(?=,|$)', match.group(1)))


class UITestDiscoveryTests(unittest.TestCase):
    def test_discovers_class_and_parameterized_swift_testing_suites(self):
        suites = ui_snapshots.test_classes()
        self.assertIn('testLandscapePanesReachTheBottomEdge()', suites['InnerDisplayUITests'])
        self.assertEqual(suites['PortraitContactInspectorUITests'], [
            'testPortraitLeadingTitleClearsBack()',
            'testPortraitContactTilesBesideConversation()'])
        self.assertEqual(suites['ComposerMaterialUITests'], [
            'testComposerMatchesMessagesMaterial()'])
        self.assertEqual(suites['VerticalToolbarUITests'], [
            'testLandscapeConversationSizeControlsUseVerticalToolbar()'])
        self.assertEqual(suites['AnimationIntegrationTests'], [
            'testLandscapeRecordedAnimations(_:)', 'testLandscapeSelectMotionDuringDeselect()',
            'testLandscapeOldestMessageDuringResize()', 'testLandscapeMessageDisplayLifetimes()',
            'testLandscapeMeasurementSeparation()', 'testLandscapeHingePreservesConversation(_:)'])

    def test_keeps_the_original_native_animation_scenarios(self):
        source = (ui_snapshots.ROOT / 'SidebarChatAppUITests/AnimationIntegrationTests.swift').read_text()
        required = {'open-conversation', 'switch-during-open', 'contact-title',
                    'contact-title-expanded', 'reselect-during-close'}
        self.assertEqual(required - recorded_animation_scenarios(source), set())

    def test_recorded_scenarios_allow_wrapped_attributes(self):
        for attribute in ('@Test(arguments: ["one", "two"])', '''
            @Test(
                arguments: [
                    "one",
                    "two",
                ]
            )
        '''):
            with self.subTest(attribute=attribute):
                source = attribute + '\n    func testLandscapeRecordedAnimations(_ scenario: String) {}'
                self.assertEqual(recorded_animation_scenarios(source), {'one', 'two'})

    def test_missing_scenarios_cannot_be_supplied_by_other_tests_or_comments(self):
        source = '''
            @Test(arguments: ["wrong-method"])
            func testLandscapeRecordedAnimationsBackup(_ scenario: String) {}
            // @Test(arguments: ["commented-out"])
            func testLandscapeRecordedAnimations(_ disabled: String) {}
            @Test(arguments: ["present", /* "missing" */])
            func testLandscapeRecordedAnimations(_ scenario: String) {}
        '''
        self.assertEqual(recorded_animation_scenarios(source), {'present'})

    def test_landscape_swift_testing_suite_is_not_run_in_portrait(self):
        jobs = ui_snapshots.make_jobs(['portrait', 'landscape'], ['light'], None)
        matches = [job for job in jobs if job[2] == 'AnimationIntegrationTests']
        self.assertEqual(matches, [('light', 'landscape', 'AnimationIntegrationTests', [ui_snapshots.HINGE_TEST])])
        self.assertIn(('light', 'landscape', 'AnimationIntegrationTests/' + ui_snapshots.HINGE_TEST, []), jobs)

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


class MeasurementEnvironmentTests(unittest.TestCase):
    def test_timing_captures_get_an_exclusive_stage(self):
        planned = ui_snapshots.make_jobs(['portrait', 'landscape'], ['light', 'dark'], None)
        ((ordinary, ordinary_devices), (captures, capture_devices)) = ui_snapshots.job_stages(
            planned, ['first', 'second', 'third'])
        self.assertEqual(len(ordinary) + len(captures), len(planned))
        self.assertEqual(ordinary_devices, ['first', 'second', 'third'])
        self.assertEqual(capture_devices, ['first'])
        self.assertEqual([job[2] for job in captures], ['AnimationIntegrationTests'] * 2)
        self.assertIn(('light', 'landscape', 'AnimationIntegrationTests/' + ui_snapshots.HINGE_TEST, []), ordinary)
        self.assertFalse(any(ui_snapshots.is_animation_capture(job[2]) for job in ordinary))

    def test_capture_disables_injected_checkers_and_preserves_other_libraries(self):
        import plistlib
        import tempfile
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "products" / "App.xctestrun"
            source.parent.mkdir()
            source.write_bytes(plistlib.dumps({ui_snapshots.TARGET: {
                "UITargetAppPath": "__TESTROOT__/App.app",
                "SystemAttachmentLifetime": "deleteOnSuccess",
                "UserAttachmentLifetime": "keepAlways",
                "RuntimeDiagnosticsPolicy": {
                    "XCTMainThreadCheckerDetectionPolicy": {"detectionEnabled": True, "severity": 2},
                    "XCTOtherRuntimeIssuesDetectionPolicy": {"detectionEnabled": True, "severity": 1},
                },
                "UITargetAppMainThreadCheckerEnabled": True,
                "UITargetAppPerformanceAntipatternCheckerEnabled": True,
                "EnvironmentVariables": {"DYLD_INSERT_LIBRARIES": "/usr/lib/libRPAC.dylib:/tmp/libKeep.dylib"},
                "TestingEnvironmentVariables": {"DYLD_INSERT_LIBRARIES": "/usr/lib/libMainThreadChecker.dylib"},
            }}))
            original = source.read_bytes()
            output = root / "results"
            output.mkdir()
            prepared = ui_snapshots.test_run_for_suite(source, "AnimationIntegrationTests", output)
            target = plistlib.loads(prepared.read_bytes())[ui_snapshots.TARGET]
            self.assertEqual(target["SystemAttachmentLifetime"], "keepNever")
            self.assertEqual(target["UserAttachmentLifetime"], "keepAlways")
            self.assertFalse(target["UITargetAppMainThreadCheckerEnabled"])
            self.assertFalse(target["UITargetAppPerformanceAntipatternCheckerEnabled"])
            policy = target["RuntimeDiagnosticsPolicy"]
            self.assertFalse(policy["XCTMainThreadCheckerDetectionPolicy"]["detectionEnabled"])
            self.assertEqual(policy["XCTMainThreadCheckerDetectionPolicy"]["severity"], 2)
            self.assertEqual(policy["XCTOtherRuntimeIssuesDetectionPolicy"], {"detectionEnabled": True, "severity": 1})
            self.assertFalse(policy["XCTThreadPerformanceCheckerRuntimeIssueDetectionPolicy"]["detectionEnabled"])
            self.assertEqual(target["EnvironmentVariables"]["DYLD_INSERT_LIBRARIES"], "/tmp/libKeep.dylib")
            self.assertNotIn("DYLD_INSERT_LIBRARIES", target["TestingEnvironmentVariables"])
            self.assertEqual(target["UITargetAppPath"], str(source.parent.resolve() / "App.app"))
            self.assertEqual(source.read_bytes(), original)

    def test_hinge_and_screen_jobs_keep_the_original_runtime_diagnostics(self):
        source = Path("unused.xctestrun")
        for suite in ["AppScreenSnapshotTests", "AnimationIntegrationTests/testLandscapeHingePreservesConversation(_:)"]:
            with self.subTest(suite=suite):
                self.assertEqual(ui_snapshots.test_run_for_suite(source, suite, Path("unused")), source)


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
