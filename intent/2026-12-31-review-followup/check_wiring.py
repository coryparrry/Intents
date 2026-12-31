"""Replay the reviewed Mac entry points alongside the behavioral native tests."""
from pathlib import Path
views=Path('FoundationEvals/FoundationEvals/Views')
checks={
'PlaygroundView': '.playground(session.draft, through:',
'ConversationConfigurationEditor': '.setupTurn(',
'PromptToolsView': 'check.applyPicker(',
'RunDetailView': 'model: modelConfiguration',
'ConversationTraceSection': 'earlier:',
'SiriStudio/SiriStudioInspector':'earlier:',
'SuiteRunControls':'labelStyle(.iconOnly)\n                .disabled(runners.isBusy(for: store))',
'JudgeEvidenceSection':'withinFieldLimits',
'FeatureControlsView':'afterToolInstructions.trimmingCharacters',
'PromptImprovementSetupView':'documentEvidence',
'JudgmentCorrectionView':'target.toolSource',
'ProductionResultDetailView':'ToolPrompt.production',
'ProductionWorkspaceView':'DatasetPromptTools(model: model, dataset: data, suite:',
'ProductionWorkspaceSheets':'ToolPrompt.production',
'CaseImportView':'model: store.draftSuite.modelConfiguration',
'Components/PromptQuickActionsSection':'previewSource(preview)',
'DebuggerResults':'Selected input tools',
'SuiteExperimentsView':'experiment.suiteRevision',
'../../FoundationEvalsUITests/FoundationEvalsRunLifecycleUITests':'delivery.waitForExistence',
}
miss=[file for file,text in checks.items() if text not in (views/(file+'.swift')).read_text()]
print(len(miss), 'missing of',len(checks),miss)
assert not miss
