"""Replay the hosted viewport and check that the test reveals the field before typing."""
from pathlib import Path

source = Path("FoundationEvals/FoundationEvalsUITests/FoundationEvalsRunLifecycleUITests.swift").read_text()
before_edit = source.split('let endpoint = app.textFields["Custom provider endpoint"]', 1)[1].split(
    "replaceText(in: endpoint", 1)[0]
top, bottom = 322 + 12, min(322 + 656, 226 + 752) - 12
for y, expected in [(975, False), (top - 1, False), (top, True), (bottom - 26, True), (bottom - 25, False)]:
    assert (top <= y and y + 26 <= bottom) == expected
assert "contains(endpoint.frame)" in before_edit
assert "scrollIntoView(endpoint)" in before_edit.split("contains(endpoint.frame)")[0], "clipped endpoint was not revealed"
assert "scrollIntoView(name)" in source.split('let name = app.textFields["Suite name"]', 1)[1].split("name.click()", 1)[0]
