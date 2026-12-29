"""Verify native feature dependencies and conservative unit-test routing."""

from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "script"))
from ci_native_routes import APP, TESTS, UI_TESTS, TARGET, select_native_tests


class NativeRoutingTests(unittest.TestCase):

    def test_judgment_editor_keeps_storage_and_reassessment_coverage(self):
        """Replaying or correcting a sample depends on both its original judgment and suite state."""
        for source in ("Views/JudgmentCorrectionView.swift", "Models/JudgmentTarget.swift"):
            tests = select_native_tests([APP + source], True, ROOT)
            self.assertIn(TARGET + "/JudgmentCorrectionPersistenceTests", tests)
            self.assertIn(TARGET + "/JudgeExampleEnrollmentTests", tests)
            self.assertIn(TARGET + "/EvaluationReviewWorkflowTests", tests)
            self.assertIn(TARGET + "/EvaluationReassessmentIntegrityTests", tests)
            self.assertIn(TARGET + "/EvaluationDevelopmentWorkflowTests", tests)


    def test_comparison_resources_and_editor_retain_playground_tests(self):
        """Changes to shared recipes, views and stores exercise the native bridge too."""
        for source in ("PromptBench/Recipes/bench-routing.json", "Views/BenchEditor.swift", "Stores/PlaygroundSession.swift",
                       "Views/MacCheckSheet.swift", "Stores/MacCheckSession.swift",
                       "Stores/PromptToolWorkflow.swift", "Views/PromptToolAction.swift",
                       "Stores/PromptTools.swift", "Services/PromptToolRunner.swift", "Services/LivePromptTools.swift",
                       "Services/PromptToolNetwork.swift", "Views/PromptToolsView.swift",
                       "Stores/PromptCheck.swift", "Views/PromptCheckView.swift",
                       "Models/SavedPromptCheck.swift", "Views/RecheckPromptButton.swift",
                       "Stores/WorkspaceTutorial.swift", "Stores/TutorialCatalog.swift", "Views/WorkspaceTutorialView.swift", "Views/RefundWalkthrough.swift",
                       "Views/InputDebuggerView.swift", "Views/DebuggerEditor.swift", "Views/DebuggerResults.swift", "Stores/DebuggerSession.swift"):
            tests = select_native_tests([APP + source], True, ROOT)
            self.assertIn(TARGET + "/PromptCheckTests", tests)
            self.assertIn(TARGET + "/PromptToolsTests", tests)
            self.assertIn(TARGET + "/PromptToolWorkflowTests", tests)
            self.assertIn(TARGET + "/SavedPromptCheckTests", tests)
            self.assertIn(TARGET + "/BenchSessionTests", tests)
            self.assertIn(TARGET + "/DebuggerSessionTests", tests)
            self.assertIn(TARGET + "/TutorialTests", tests)
            self.assertIn(TARGET + "/PlaygroundTests", tests)
            self.assertIn(TARGET + "/PlaygroundJSONTests", tests)
            self.assertIn(TARGET + "/EntryPresentationTests", tests)

    def test_settings_select_their_hosted_contracts(self):
        tests = select_native_tests([APP + "Views/AppSettingsView.swift"], True, ROOT)
        self.assertIn(TARGET + "/MCPDebugLaunchConfigurationTests", tests)
        self.assertIn(TARGET + "/TelemetryTransportTests", tests)
        self.assertNotIn(TARGET + "/RunBaselineSelectionTests", tests)

    def test_disjoint_features_union_their_native_suites(self):
        tests = select_native_tests([
            APP + "Views/MCPSettingsView.swift", APP + "Views/RunAnalysisSection.swift",
        ], True, ROOT)
        self.assertEqual(tests, [TARGET + "/MCPDebugLaunchConfigurationTests", TARGET + "/RunBaselineSelectionTests"])

    def test_ui_only_changes_do_not_run_native_units(self):
        self.assertEqual(select_native_tests([UI_TESTS + "WorkspacePolishUITests.swift"], True, ROOT), [])
        self.assertEqual(select_native_tests([APP + "ContentView.swift"], False, ROOT), [])

    def test_shared_unknown_or_build_changes_keep_full_units(self):
        for path in (APP + "ContentView.swift", APP + "Models/Unknown.swift", "Package.swift", "script/ci_native_cache.py"):
            self.assertEqual(select_native_tests([path], True, ROOT), [TARGET])
        self.assertEqual(select_native_tests(None, True, ROOT), [TARGET])


    def test_all_suites_in_changed_unit_file_are_selected(self):
        with tempfile.TemporaryDirectory() as temporary:
            source = Path(temporary) / (TESTS + "TelemetryTests.swift")
            source.parent.mkdir(parents=True)
            source.write_text("struct ControllerTests {}\nclass TransportTests: XCTestCase {}\n")
            self.assertEqual(select_native_tests([str(source.relative_to(temporary))], True, temporary),
                             [TARGET + "/ControllerTests", TARGET + "/TransportTests"])
            source.write_text("struct ControllerTests {}\nstruct SharedHelper {}\n")
            self.assertEqual(select_native_tests([str(source.relative_to(temporary))], True, temporary), [TARGET])
            source.write_text("struct OtherTests {}\nextension FirstTests { @Test func addedCase() {} }\n")
            self.assertEqual(select_native_tests([str(source.relative_to(temporary))], True, temporary), [TARGET])

    def test_removed_unit_file_falls_back_to_remaining_units(self):
        self.assertEqual(select_native_tests([TESTS + "RemovedTests.swift"], True, ROOT), [TARGET])


if __name__ == "__main__":
    unittest.main()
