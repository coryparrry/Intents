"""Check the external job disclosure across row actions, the initial picker and the editor."""
from pathlib import Path

views = Path("FoundationEvals/FoundationEvals/Views")
production = (views / "ProductionWorkspaceSheets.swift").read_text().split("struct ProductionPromptAction:", 1)[1]
action, dataset = production.split("struct DatasetPromptTools:", 1)
button, sheet = (views / "PromptToolAction.swift").read_text().split("struct PromptToolSheet:", 1)
picker = (views / "PromptToolsView.swift").read_text()
checks = {
    "plain rows": "if let notice = context.notice {" in action,
    "result action": "PromptToolAction(.prompts(rows), inputNotice: context.notice)" in action,
    "dataset action": "PromptToolSheet(flow: $0, inputNotice: context.notice)" in dataset,
    "sheet": "PromptToolSheet(flow: flow, features: features, inputNotice: inputNotice)" in button,
    "picker": "inputNotice: inputNotice" in sheet and "Text(inputNotice)" in picker,
    "editor": "Text(inputNotice)" in sheet,
}
missing = [name for name, wired in checks.items() if not wired]
print(f"{len(missing)} missing of {len(checks)}", missing)
assert not missing
