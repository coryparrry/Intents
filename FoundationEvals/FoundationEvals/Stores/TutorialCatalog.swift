import Foundation

/// A checkpoint describes what the learner can verify. Advancing never implies a successful evaluation.
struct TutorialStep: Equatable {
    let action: String
    let detail: String
    let check: String
    let target: TutorialTarget?

    /// Keep each action and its visible consequence together, including in the read-ahead view.
    init(_ action: String, _ detail: String, _ check: String, target: TutorialTarget? = nil) {
        self.action = action
        self.detail = detail
        self.check = check
        self.target = target
    }
}

/// Stable IDs are the only lesson metadata saved across launches.
struct TutorialGuide: Identifiable, Equatable {
    let id: String
    let tool: TutorialTool
    let title: String
    let prerequisite: String
    let steps: [TutorialStep]

    /// A lesson always has an opening action, an exercise and a checkpoint.
    init(_ id: String, _ tool: TutorialTool, _ title: String, _ prerequisite: String,
         _ first: TutorialStep, _ second: TutorialStep, _ last: TutorialStep, _ more: TutorialStep...) {
        self.id = id
        self.tool = tool
        self.title = title
        self.prerequisite = prerequisite
        steps = [first, second, last] + more
    }

    /// Search actual control names, even when a person only knows part of a menu path.
    func matches(_ query: String) -> Bool {
        let content = ([title, tool.rawValue, prerequisite] + steps.flatMap { [$0.action, $0.detail, $0.check] })
            .joined(separator: " ")
        return query.split(whereSeparator: \.isWhitespace).allSatisfy { content.localizedStandardContains(String($0)) }
    }

    static let starter = EvaluationStarterPack.firstCheck.makeSuite().cases[0]

    static let firstTest = TutorialGuide("first-test", .prompt, "Turn a prompt into a repeatable test",
        "Start with one answer you know. You can save a test even if the model is unavailable.",
        .init("Write a question", "Type a question in Ask the model, or click Try a prompt below to fill it in for you.",
              "Sample: “\(starter.prompt)” The answer is \(starter.expected). Click Next when the box has a question.", target: .prompt),
        .init("Try it once", "Select On device, turn off Compare and click Run prompt. Read the reply under Response.",
              "For the sample, look for just \(starter.expected). If you can’t run it here, click Next to save the test anyway.", target: .runPrompt),
        .init("Save the answer you trust", "Click Turn into a test. Name the suite, enter \(starter.expected) for the sample in Verified answer, then click Create test.",
              "For your own prompt, enter the answer you know is correct. A blank answer collects replies without scoring.", target: .saveTest),
        .init("Run the saved case", "In the new suite, check Cases for the prompt and expected answer. Choose This Mac beside Run in the toolbar, then Run.",
              "Look for a new entry under Runs. If Run is disabled, hover over it to see what needs fixing."),
        .init("Read the verdict", "Open the new run → Report. Compare the reply with the expected answer. For the sample, “\(starter.expected).” fails Exact text because of the period.",
              "If it failed, choose Edit case and clarify the prompt. Run again and compare the two saved reports."))

    static let all = [firstTest] + playground + workspace + setup + results + reviews + batches + integration

    private static let playground: [Self] = [
        .init("conversation", .prompt, "Test a follow-up question", "Use a fresh Single prompt or keep an existing conversation.",
              .init("Supply a fact", "Type “My parcel number is 742.” Choose Add turn.", "The message moves to Earlier prompt. The empty box is for your follow-up.", target: .turn),
              .init("Ask for it back", "Type “Which parcel number did I give you?” Choose Run prompt.", "Check for 742. Each run regenerates the earlier replies.", target: .runPrompt),
              .init("Keep the conversation", "Choose Turn into a test and Create test. In Cases, expand More options → Conversation setup to check the turns.", "Only the final prompt is scored. Use Add Turn or Move Up to repair missing or misplaced context.", target: .saveTest)),
        .init("models", .prompt, "Compare two models on the same input", "Have two available model choices. Use non-sensitive text.",
              .init("Pick two models", "Enter one prompt, enable Compare and choose a different model under Compare with.", "If cloud status is unavailable, refresh it or use a local option."),
              .init("Run both", "Choose Run both. Review any cloud transfer before sending. The models run in sequence.", "Waiting on the second response is normal. Stop interrupts the run.", target: .runPrompt),
              .init("Decide which to keep", "Compare both answers against the same requirement. Choose Turn into a test and select the model to save.", "Check the chosen model in the new suite’s Setup. Playground replies stay out of run history.", target: .saveTest)),
        .init("json", .prompt, "Generate Swift types from JSON", "Bring one small example object or use the sample receipt.",
              .init("Supply a shape", "Open Settings → Structured output → Start from JSON. Paste your object or choose Use sample receipt.", "Give arrays a representative item. A null value alone cannot tell Intents its type.", target: .settings),
              .init("Check the fields", "Review optional fields and number types. Choose Copy @Generable for just the type or Use fields for a model request.", "The schema keeps field names. Provide the actual data separately in your prompt."),
              .init("Try the generated code", "Enter a matching request and run it. Open View Swift → Copy Swift to bring the function into Xcode.", "Check the function and embedded prompt before use. Add image and tool handling separately.", target: .swift)),
        .init("attachments", .prompt, "Try an image or a lookup tool", "Use one non-sensitive image or a delivery lookup with a fixed answer.",
              .init("Choose an input", "Select Add image and ask for a visible detail. For a text-only lookup instead, use Settings → Local tool → Add delivery lookup.", "Check the attachment name or read the saved tool response before running."),
              .init("Ask a specific question", "For the lookup, ask for the delivery status of an order. Choose Run prompt with a compatible model.", "Expand any tool call under the reply. Compare its arguments and output with the fixture.", target: .runPrompt),
              .init("Check the evidence", "Compare the reply with the image or tool output. If the tool was skipped, name the lookup explicitly in Instructions and try again.", "A fixture returns the value you configured. It never checks a live delivery service.")),
        .init("compare", .compare, "Find out which prompt works better", "Use your own examples or Recipes → Triage support tickets.",
              .init("Change one thing", "Choose Edit prompts if viewing results. Keep A as the original. In B, ask for just a queue name. Include {{input}} once per template.", "Choose Preview. Both versions should receive the same ticket.", target: .preview),
              .init("Define a fair check", "Choose Exact and enter verified labels such as Billing. Use Review if you need to read the answers yourself. Check Repeat and the request count.", "Choose Run with the displayed count. Each example runs against both versions."),
              .init("Inspect regressions", "In Replies, look for an A pass that B failed. Compare both replies before accepting a higher total.", "Errors and unfinished requests leave gaps. Repeat the comparison if the winner changes between trials."),
              .init("Reuse a version", "Choose Use in project → Create suite from A or B. Save recipe as JSON keeps both. Export Swift test needs Exact or Contains.", "Results export the displayed run. Switch to Edit prompts to export unrun edits.")),
        .init("debug", .debug, "Find the smallest input change that breaks a reply", "Start with an input and a known answer that should survive small edits.",
              .init("Set a control", "Choose Start → My prompt. Enter instructions, Original input and Expected answer. Use Start → Two inputs if you already have a failing pair.", "Only replace a draft after saving anything you need. Both inputs must have the same correct answer.", target: .startDebug),
              .init("Choose meaningful edits", "Use Input edits to vary formatting or add text. Inspect Preview. Add example supplies a separate check with its own verified answer.", "Remove edits that change the meaning. Keep the separate example out of the search."),
              .init("Find a failure", "Review the maximum request count and choose Find a failure. Select a result tile and compare repeated replies.", "If the control fails, fix the original instructions or expected answer before blaming an edit."),
              .init("Test the repair", "Inspect the smallest miss and any candidate instruction. Check the separate examples before using Use results → Open in Compare prompts.", "A candidate without passing separate checks still needs verification. No failure found only covers the edits tried.")),
        .init("replay", .debug, "Share a failure or turn it into a Swift test", "Use a completed investigation or Start → Recorded refund example.",
              .init("Inspect the pair", "Choose Show results if editing. Confirm the original passes and the reduced edit fails. Read both attempts.", "If the inputs changed since the run, exports still describe the earlier results."),
              .init("Choose what to share", "Open Use results. Save original and smallest miss keeps a JSON pair. Save interactive replay includes replies and errors.", "Review inputs and outputs for private data. Open the JSON again with Start → Open reproduction JSON."),
              .init("Keep a regression test", "Under Test the original in Xcode, export a summary-only test or one with a full replay. Add it to your test target and link IntentsTesting.", "Run the test in Xcode. A full replay can attach private details on failure. Use the standalone repair export to test a proposed fix.")),
        .init("macs", .debug, "Reproduce a miss on another Mac", "Use the recorded refund example or an eligible reduced failure.",
              .init("Check this machine", "Choose Compare Macs from the recording or Use results. Select Check this Mac.", "The control needs to pass. Both edited replies must match the original wrong answer to reproduce that miss."),
              .init("Make the same check elsewhere", "Choose Save Check.swift. Review the prompts before sharing. On the other Mac with Apple Intelligence, run swift Check.swift > result.json.", "Use the script from this investigation so the check IDs match."),
              .init("Compare verdicts", "Choose Import result and select result.json. Compare the Control and Edited columns alongside the system versions.", "Use Save my result before a new search. If import fails, confirm both Macs used this exact check.")),
        .init("discover", .discover, "Bring a Swift prompt into Playground", "Have a local .xcodeproj or Swift source folder.",
              .init("Scan your source", "Select “Choose project or folder”, or drop the project here. Open All matches and filter by prompt or instruction.", "Search by file or symbol. If a wrapper hides a call, inspect the Swift file with Show in Finder.", target: .discover),
              .init("Reconstruct one request", "Choose Preview beside a match. Fill in sample interpolation values or paste the runtime text for a computed expression.", "Check that generated names and values look like the request your app sends."),
              .init("Try it safely", "Choose Open in Playground. Check any replacement warning before accepting. Review the draft, then Run prompt.", "The source file is unchanged. After editing it in Xcode, choose Scan again to refresh the match."))
    ]

    private static let workspace: [Self] = [
        .init("projects", .overview, "Keep experiments separate by project", "Save any Playground work before changing projects.",
              .init("Choose a workspace", "Open Project at the top of the sidebar. Choose New project and name it for the app or feature under test.", "Check the project name before adding suites. Switching projects clears unsaved Playground work."),
              .init("Make a safe copy", "In a project with a suite, open its sidebar context menu and choose Duplicate suite before experimenting.", "Open the copy and check its name. Runs belong to their own suite."),
              .init("Recover archived work", "Open Project → Manage projects → Archived projects and suites. Select Restore project or Restore suite for the item you need.", "Open the restored item in the active list and check its history. Deleted runs cannot be restored here.")),
        .init("overview", .overview, "Find suites that need attention", "Use a project with saved runs.",
              .init("Narrow the list", "Search Overview for a suite by name, then filter for suites needing attention.", "Clear both filters if the list is empty. Project totals still cover all active suites."),
              .init("Read the trend", "Hover over a scored point in the chart. Check its suite, date and pass rate.", "A change in the suite definition can make a previous result stale."),
              .init("Update the evidence", "Open the suite, check the destination and run it. Return to Overview and choose Refresh.", "Compare the latest status with the saved report. Missing scores need investigation even at 100%.")),
        .init("cases", .overview, "Build a suite from scratch", "A suite groups cases that share instructions, a model and scoring.",
              .init("Create a home for the checks", "Choose New Suite in Overview. Name it, select Blank suite and choose Create suite.", "A blank suite starts empty. Choose a starter instead if you want editable cases.", target: .newSuite),
              .init("Define the rule", "In Setup → Instructions enter “Return only the destination city.” In Scoring choose Exact text and one repetition.", "Every case uses the same instruction. Put changing details in the case prompts.", target: .instructions),
              .init("Add two cases", "Open Cases → Add Case. Name it Madrid, enter “Ship to Madrid” and set Expected response to Madrid. Duplicate from Case actions and change both city values to Rome.", "Confirm both rows and check the save status. Run on This Mac and inspect both responses.")),
        .init("reset", .suite, "Understand reset and history controls", "Use a disposable suite. Stop at Cancel to practise without losing data.",
              .init("Identify the scope", "Check the project and suite names. Export any runs you need first. Open the ellipsis in the suite toolbar.", "Reset Current Suite keeps runs. Clear This Suite’s Runs and Traces keeps the suite definition."),
              .init("Inspect the warning", "Choose a reset option to read the confirmation. Start from Scratch would clear both the definition and history. Choose Cancel for this exercise.", "These operations cannot be undone. Confirm only when intentionally removing the named data."),
              .init("Check the outcome", "After cancelling, inspect Cases and Runs. To hide a suite and keep its history, use Archive suite in its sidebar context menu.", "Use Manage projects to restore archived work. Deleting a single run also deletes its trace.")),
        .init("document-archive", .suite, "Move a document suite with its sources", "Use a suite with only document cases. Exports contain retained source text.",
              .init("Review the contents", "Open Cases and inspect the retained passages, questions, references and case criteria before sharing.", "If the suite mixes manual and document cases, document-only export is unavailable."),
              .init("Save the archive", "Use Export document suite and source beside Add Case. Save it in a private location.", "Model and judge bindings stay out of the archive. Removed source passages cannot be recovered from it."),
              .init("Restore and verify", "Use New Suite → From document → Import saved document suite. Check each restored draft against its retained context.", "Review the on-device defaults and repeat source review before creating the new suite.")),
        .init("import", .suite, "Import test cases from CSV or JSON Lines", "Use a UTF-8 file with one prompt per row. Check the selected suite first.",
              .init("Choose a file", "In Cases, select the import arrow beside Add Case. Choose the file and confirm its format. For CSV, try columns named Name, Prompt and Expected.", "If rows look merged, check the delimiter and quotes. Each JSON Lines line must be a separate object.", target: .importCases),
              .init("Map the answers", "Map Prompt and, when available, Name and Expected. Read the preview before importing.", "Verify that inputs and expected answers appear in different columns. Resolve warnings first."),
              .init("Check the count", "Use Import Cases with the displayed count. If rows would be omitted, choose a blank suite or use Batch runs for larger data.", "Inspect the first and last cases. Reimporting the whole file after a partial import can duplicate rows.")),
        .init("document", .overview, "Build reviewed questions from a document", "Requires the on-device model and a configured semantic judge. Use a document approved for that judge.",
              .init("Select the source", "Choose New Suite → From document. Choose a text PDF, Markdown or plain text file. Set the page or block range before import.", "Inspect passages for missing scans, tables and exceptions. Narrow the range if the source is too large.", target: .newSuite),
              .init("Generate drafts", "Select passages and the judge. Check the endpoint and charges before allowing the complete extracted document and drafts to be sent. Choose Generate drafts.", "Save and close preserves progress. Reduce the source range if it cannot fit."),
              .init("Check one answer", "Compare the question, reference, requirements and quotes against the full source. Fix omissions and choose Check and accept draft.", "Quote found only proves the text exists. Discard questions the source cannot answer."),
              .init("Create the suite", "Review the accepted count and represented passages. Name the suite and choose Create suite with the displayed count.", "Inspect each case’s retained context before Run. Reopen From document to import a saved document suite.")),
        .init("rewrite", .suite, "Revise a case prompt with quick actions", "Start with an existing case and the on-device model. Keep a copy of wording you may want to reuse.",
              .init("Choose one change", "In Cases, select the prompt and expand More options. Choose Rewrite or Grammar. Look in the additional actions for Shorten or Change tone.", "For a specific change, enter your own editing request and submit it. The original stays in the editor while you review."),
              .init("Check the suggestion", "Compare Suggested revision with the original. Look for missing constraints, names, units or output formatting.", "Choose Discard if the meaning changed. Keep applies the revision to the current case."),
              .init("Verify the new prompt", "Check that the edit saved. Run the suite again with the same scoring rule and inspect the case result.", "If the old requirement no longer holds, restore it in the prompt and retest.")),
        .init("turns", .suite, "Set up a multi-turn test", "Use a suite with at least one case.",
              .init("Set the history", "In Cases select a case, then expand More options → Conversation setup. Choose Add Turn and enter a setup prompt such as “Remember seat 14B.”", "Use Move Up or Move Down to put setup turns in the order the model should see."),
              .init("Write the scored turn", "Use the case prompt for “Return just my seat number.” Set the expected response to 14B for Exact text.", "Review Stored history before scored prompt. Dropping earlier turns can remove the fact you need."),
              .init("Inspect the sequence", "Run the suite and inspect the conversation in the saved response. Compare setup replies with the final answer.", "If context is missing, check the history policy and context limit before changing the prompt."))
    ]

    private static let setup: [Self] = [
        .init("score", .suite, "Choose what counts as a pass", "Open the suite you want to score. Changes apply to every case.",
              .init("Choose a rule", "In Setup → Scoring use Exact text for a whole answer or Contains text for one required phrase. Use Collect only to read responses without a text grade.", "In Cases, fill Expected response or Required text. Contains ignores case and accents.", target: .scoring),
              .init("Score open answers", "For free text, choose AI rubric and write one observable requirement per line. Add a verified Reference answer in Cases when useful.", "Try “Names the cancellation deadline.” Each requirement must score at least 3 out of 4."),
              .init("Check consistency", "Set Repetitions to two and run a small suite. Compare both replies and the score explanations.", "If correct variants fail, revisit the rule. Keep the original report to compare after the change.")),
        .init("provider", .suite, "Choose a model and check readiness", "Know whether the inputs can leave your Mac.",
              .init("Choose where requests go", "In Setup → Model select On device for a local run. For Private Cloud Compute, choose Refresh cloud status before sending anything.", "For a local availability warning check Apple Intelligence. Cloud runs need an eligible build, network and quota.", target: .model),
              .init("Limit the response", "Under Generation set the response limit. Use greedy sampling or an available seed to reduce variation.", "If a sentence ends abruptly, raise the response limit and check the input ceiling."),
              .init("Check compatibility", "Review Advanced model options for use case, guardrails, reasoning, schema guidance and tool calling. Check Run Details in the destination menu.", "If readiness flags an unsupported option, disable it or select a compatible model before Run.")),
        .init("local", .suite, "Run a local HTTP or Core AI model", "Have a trusted local service or a compatible model folder.",
              .init("Configure one provider", "In Setup → Model select Custom local HTTP. Enter the service endpoint using 127.0.0.1 and set capabilities, context size and timeout.", "Leave the tokenizer endpoint empty unless it may also receive the full request.", target: .model),
              .init("Or load a folder", "For a file-based model, choose Core AI model instead. Select the folder containing metadata, the model and tokenizer. Choose Load Model.", "Read the reported capabilities. Recheck the folder contents if loading fails."),
              .init("Prove the connection", "Start with one short, non-sensitive text case and one repetition. Select This Mac and Run.", "Check the provider in the saved report before adding tools or structured output.")),
        .init("references", .suite, "Answer questions from files or images", "Use a small document or image safe for every case and selected provider.",
              .init("Attach evidence", "In Setup → Instructions → Reference files choose Add Files or drop a file. Wait for processing.", "Check the filename. Every case in this suite gets the shared references.", target: .instructions),
              .init("Control delivery", "Open Setup → Model → Context and tool limits. Include short text directly or use lookup for longer material. For image text, check OCR tool in Advanced model options.", "Lookup needs a tool call budget. Image token estimates can be incomplete."),
              .init("Verify the source", "Ask a case for one fact only the attachment supplies. Run and inspect the response and tool evidence.", "If the fact is missing, check the extracted text and input ceiling. Shorten the reference or inspect the lookup call.")),
        .init("tools", .suite, "Test tool calls with a predictable reply", "Use a model with tool support and a non-production suite.",
              .init("Start with a fixture", "Open Setup → Advanced → Tools and choose Add Sample. Read lookupOrder’s arguments and fixed JSON reply.", "Choose Add Tool for your own schema. A Local HTTP bridge can execute real service actions, so start with a saved reply.", target: .advanced),
              .init("Make the call necessary", "Write a case asking for an order’s status. In Setup → Advanced → Session profile, review whether a tool is required before the final answer.", "Allow enough calls under Model → Context and tool limits. All turns share the allowance."),
              .init("Check what happened", "Run the case. Inspect its trace for the tool name, arguments and returned status, then compare the final reply.", "If there is no call, clarify when the tool should be used in its description and the instructions.")),
        .init("spotlight", .suite, "Check what Spotlight search returns", "Use a small indexed folder containing only test files.",
              .init("Scope the search", "Open Setup → Advanced → Tools. Enable Spotlight search and Search one selected local folder. Use Choose Folder to limit the search.", "Check the folder and returned attributes before running. Results can enter model requests and saved evidence.", target: .advanced),
              .init("Ask for a known file", "Add a case requesting a file by a distinctive name. Use a tool-capable model and allow a tool call.", "Run and inspect the search arguments and matching results in the trace."),
              .init("Diagnose an empty result", "Look for the same name in Finder. Check folder access, indexing and search filters, then run again.", "Confirm the file appears in tool output before trusting the model’s summary.")),
        .init("fields", .suite, "Check individual fields in JSON", "Use a model that supports structured output.",
              .init("Describe the response", "In Setup → Advanced → Structured output add a required string field named city. For a fixed vocabulary, specify choices.", "The shape defines what can be returned. A separate assertion checks the right city.", target: .advanced),
              .init("Add an assertion", "Choose Contains text in Scoring. In Cases ask for the city in “Paris, France”, set Required text to Paris, then open More options → Field checks → Add Assertion.", "Enter /city as the JSON pointer and check equality with the JSON string \"Paris\", including quotes."),
              .init("Inspect failures", "Run and compare the returned JSON with the assertion and text result. For a nested address, use /address/city.", "The pointer must match the actual field path and type. All enabled checks must pass.")),
        .init("performance", .suite, "Measure response speed and inspect errors", "Use the same cases, provider and repetition count for both runs.",
              .init("Record a starting point", "Run the suite once. Open Setup → Advanced → Performance and change only streaming or prewarming.", "First visible content measures a display update. Prewarming may have no benefit."),
              .init("Capture enough evidence", "Under Model → Advanced model options review Transcript and errors. Decide whether to keep failed turns. Only enable Save full public transcript for safe input.", "A full transcript can include tool data and passages. Enabling it later cannot recover discarded content."),
              .init("Compare like with like", "Run again. Open the new run → Performance and select the earlier run for comparison.", "Compare timing with completed sample counts. Inspect errors in Report before drawing conclusions."))
    ]

    private static let results: [Self] = [
        .init("run", .suite, "Run a suite and fix blocked runs", "Select a suite with at least one case.",
              .init("Check the destination", "Open the menu beside Run. Choose This Mac · built-in evaluator for the suite’s own model. Open Run Details to review the request count.", "A selected app uses its own feature. Confirm the destination before continuing."),
              .init("Run or diagnose", "Choose Run or press ⌘↩. If disabled, hover over Run. Check expected answers in Cases, provider readiness in Setup and unfinished imports.", "Watch the completed response count. Cancel or ⌘. can leave a partial run."),
              .init("Verify the save", "Find the run under Runs. If Retry Save appears, restore storage access and retry before starting another run.", "Compare saved and planned counts. Investigate missing responses separately from failures.")),
        .init("report", .results, "Understand a failed answer and retest it", "Use a saved run. If you need one, run the selected suite first.",
              .init("Read one result", "Open a saved run under Runs → Report. Select Failed and open a response. Compare its input, expected answer, reply and explanation.", "Try Issues for request errors or All if a filter hides everything. A pass rate only counts scored responses."),
              .init("Correct the cause", "For a single text failure choose Edit case. Fix a wrong expectation or clarify the prompt. If unavailable, reopen Cases in the suite.", "Keep the original expected value when the model was wrong. Check that suite edits saved."),
              .init("Verify the fix", "Run again and compare the same case in both reports. Check the other cases for regressions.", "Both runs stay in history. If the case changed, factor that change into the comparison.")),
        .init("export", .results, "Export a run or transcript", "Use saved evidence you’re allowed to share.",
              .init("Choose the evidence", "Open a saved run under Runs. Check the suite, date, version and response in Report.", "Choose Export Run as JSON in the toolbar to save the whole run locally."),
              .init("Isolate a transcript", "For one request, inspect its trace and look for Export Transcript JSON on the recorded evidence.", "If unavailable, enable Save full public transcript in advanced model options before a new run."),
              .init("Inspect the file", "Review the complete JSON for prompts, passages, replies, metadata and tool arguments before sharing or attaching feedback.", "The exported text can exceed the preview. Keep the file private if it contains sensitive material.")),
        .init("traces", .traces, "Trace a slow or incorrect response", "Use a saved run with workflow evidence.",
              .init("Pick a request", "Select a run in Traces. Use Case to choose the case and repetition. From a report, Inspect trace opens the selected response.", "If no runs appear, check the selected suite and save a run first."),
              .init("Find the slow step", "Expand spans in Workflow trace. Select a long span and inspect its duration, metadata and available input and output.", "Nested operations can overlap. Adding all durations together overstates elapsed time."),
              .init("Check the cause", "Compare the tool result, generation and scoring spans with the final response in Report.", "The timeline shows the original outcome. A later corrected assessment can differ.")),
        .init("history", .suite, "Compare two saved runs", "Use runs from before and after a single change.",
              .init("Keep the comparison fair", "Run the suite before editing. Change one setting or instruction, then run again. Keep case IDs, scoring and environment stable.", "Check both runs finished and have the planned number of scored samples."),
              .init("Choose a reference", "Open Runs → Compare runs. Select the newer run and choose the earlier baseline under Analysis.", "Read compatibility warnings. Missing comparison data does not mean a zero change."),
              .init("Investigate the trade-off", "Inspect cases that lost a pass, then compare latency and error counts. Use All runs to return to history.", "A temporary comparison leaves the approved release baseline untouched.")),
        .init("experiment", .suite, "Test a replacement instruction", "Use a scored suite with a proposed change to its shared instructions.",
              .init("Write a candidate", "Open Runs → Compare runs → Instruction experiments → New Experiment. Name the change, enter proposed instructions and choose Create experiment.", "Keep the change narrow so a difference has a clear cause."),
              .init("Run both versions", "Choose Run on the experiment row. Expand Compare instructions to check what actually changed.", "Look for newly failing cases as well as newly passing ones. Investigate incomplete trials."),
              .init("Record the decision", "Use Record decision. Choose Adopt candidate only if you want to replace the shared instructions.", "Check Setup → Instructions before the next suite run.")),
        .init("improve", .suite, "Evaluate suggested instructions", "Use an on-device model and a scored, non-document suite with at least two distinct cases.",
              .init("Reserve a fair test", "Open Setup → Instructions → Improve instructions. Under Choose examples, reserve fresh Final check cases and leave others for Practice.", "Keep at least one in each group. Reduce repetitions if the suite exceeds 100 planned samples.", target: .instructions),
              .init("Compare suggestions", "Check the response budget and the suite’s provider and judge. Choose Compare suggestions.", "Two alternatives compete on Practice. Without an improvement, there may be no Final check."),
              .init("Inspect before applying", "Check held-back results and individual replies. Use History to reopen a comparison. Choose Use suggestion only after reviewing the trade-off.", "Rerun the suite after applying. Use fresh reserved cases for the next comparison.")),
        .init("release", .results, "Approve a baseline and read a release report", "Start with a complete run you trust and permission to set the reference.",
              .init("Set the policy", "In the suite’s Setup → Scoring → Release requirements review pass-rate, latency, error and critical-case limits. Run with the intended policy.", "Review completion and assessment in Report before approving anything."),
              .init("Approve a reference", "Open the trusted run → Report → Review and release → Approve as baseline. Confirm the run and assessment before Use as baseline.", "This replaces the saved reference. Use a temporary comparison if you are still deciding."),
              .init("Check a candidate", "Run the candidate and open Review and release → Release report. Read each failed requirement against the reference.", "If blocked, check missing evidence and compatibility before changing any thresholds.")),
        .init("reassess", .results, "Correct or rerun a judgment", "Use a saved AI-assessed run and a configured judge for reassessment.",
              .init("Inspect the evidence", "In Runs open the report → Review and release. Read the original requirements and response against the selected assessment.", "A human review in Review outputs is separate from a saved assessment."),
              .init("Choose one remedy", "Use Correct a judgment to select a sample and Save correction. Or use Reassess saved responses to select a judge after reviewing any transfer prompt.", "The original response stays available. Older evidence without conversation context may require a fresh run."),
              .init("Verify the decision", "Select the resulting assessment and inspect changed verdicts. Reopen Release report for the current decision.", "Check which assessment a baseline uses before relying on the comparison."))
    ]

    private static let reviews: [Self] = [
        .init("review", .review, "Label an answer and keep a regression case", "Select a suite with saved outputs.",
              .init("Read before revealing", "In Samples select a reply. Read the prompt, reference and recorded context before revealing the AI judgment.", "Use Clear filters if the list is empty. Show runs helps you locate missing evidence."),
              .init("Record a verdict", "Choose Passed, Failed or Needs more evidence. Write a note, add failure tags and choose Save review.", "Check the saved count, then Reveal AI judgment. Revisit any Source changed warning.", target: .saveReview),
              .init("Keep a failure", "For a confirmed failure, choose Create regression case, enter the verified answer and choose Create case.", "Inspect the new case in Cases and rerun it. Incomplete evidence needs a fresh sample before a firm verdict.", target: .promote)),
        .init("patterns", .review, "Find a recurring failure", "Use saved human failures with consistent tags.",
              .init("Tag the same problem", "In Samples, label two confirmed failures with the same tag, such as missing-unit. Save each review.", "Draft notes and unconfirmed labels do not count toward the pattern.", target: .saveReview),
              .init("Inspect the group", "Open Patterns and select a tag. Choose Show all examples to examine its source samples.", "The list filters to Human failures with that tag. Clear filters to widen the search."),
              .init("Test the cause", "Compare the offending prompts and replies. Create a regression case for a representative failure and try a narrow instruction change.", "Run again and check the affected cases as well as cases that used to pass.")),
        .init("judges", .settings, "Connect an independent judge", "Have a trusted endpoint, model name and credential. External requests may cost money.",
              .init("Add a connection", "Open Intents → Settings → Judges. Choose Add connection, select Service and enter the endpoint, model and key.", "Check the exact destination. Changing provider or endpoint requires key re-entry."),
              .init("Test it", "Choose Save, then Check connection. This sends a small test request without evaluation evidence.", "If the check fails, confirm the endpoint, service and saved credential before proceeding."),
              .init("Use it on a suite", "Close Settings. In Setup → Scoring choose AI rubric and the saved judge. Read the evidence disclosure before approving any transfer.", "Check the selected judge in the report. Compare against human labels before relying on its verdict.")),
        .init("judge-checks", .review, "Measure judge mistakes against human labels", "Use a configured judge and saved human passes and failures.",
              .init("Separate tuning and validation", "In Samples choose Use as judge check. Put tuning cases in Development and fresh cases in Held-out test.", "All repetitions of a case move together. Keep validation examples out of tuning."),
              .init("Replay the judge", "In Judge checks select the connection. Read the evidence transfer terms before choosing Run judge checks.", "The judge sees recorded responses. The subject app is never rerun by this check."),
              .init("Investigate disagreements", "Open report on a false acceptance or rejection. Compare the scoring requirement with the human note.", "Resolve unavailable evidence separately. Repeat validation on fresh held-out cases after tuning."))
    ]

    private static let batches: [Self] = [
        .init("dataset", .batch, "Freeze a suite or import a dataset", "Select the suite whose settings you want to use.",
              .init("Choose the source", "In Datasets use Freeze current suite to snapshot current cases. For external data choose Import examples and a UTF-8 JSONL file.", "Give each example a stable ID. Group related examples with a pseudonymous sourceID.", target: .freeze),
              .init("Verify the data", "For an import, review prompts, expected values and metadata before confirming redaction. Name the version and import it.", "Confirmation does not remove private data. Correct rejected lines and review the file again before retrying."),
              .init("Inspect the revision", "Open Dataset details and check counts and source IDs before New batch. Map every critical case to a source.", "If the suite changes, freeze a new revision. Existing jobs keep their original data.")),
        .init("batch", .batch, "Create, run and resume a batch", "Start with a frozen dataset and a matching Mac.",
              .init("Plan the work", "In Datasets choose New batch. Check repetitions, target labels, limits, release requirements and planned responses. Choose Create batch.", "The configuration appears in Jobs. Creating it does not start execution."),
              .init("Start and monitor", "Select the job and choose Run on this Mac. Check progress and worker details. Use Pause if you need to interrupt it.", "Cancellation is permanent. After interruption, check for outstanding work or costs before resuming."),
              .init("Continue or repeat", "Choose Resume on this Mac for remaining requests. For a separate run of the frozen settings, use Repeat batch.", "Inspect Results for saved responses and Reports for missing trials. Interrupted attempts are not automatically replayed.")),
        .init("captured", .batch, "Audit captured app replies", "Use redacted JSONL with capturedOutput and optional feedback.",
              .init("Prepare existing outputs", "In Datasets import the examples. Choose Review captured outputs, then Run on this Mac in Jobs.", "This prepares the captured replies for review. Check the selected dataset if the action is unavailable."),
              .init("Assign and label", "Open Results, select a response and use Assign. Review the captured output and feedback before Record label.", "Check that the label was saved under the intended reviewer. Retry saving a failed draft."),
              .init("Resolve disagreement", "Review conflicting labels and evidence. Use Adjudicate as the assigned reviewer when a decision is justified.", "Unresolved disagreement stays uncertain. Only reconcile interrupted actions after checking their effects and cost.")),
        .init("batch-report", .batch, "Read batch evidence and qualify a candidate", "Use a completed batch with the intended release requirements.",
              .init("Check completeness", "Open Reports for the batch. Read the release decision before the pass rate. Compare planned, missing, errored and unscored trials.", "A partial cost misses some charges. Use Results to inspect specific failures."),
              .init("Check the groups", "Compare cohorts, critical sources, distinct-source confidence and latency. Inspect any failed requirement.", "Repeated examples from one source are related. A curated dataset cannot establish the production failure rate."),
              .init("Set a reference only if ready", "For eligible evidence, choose Approve as baseline and add a review note. Check the next candidate’s report against it. Use Export evidence for a local copy.", "Changed reviews or results invalidate approval. Review exports for private data.")),
        .init("workers", .batch, "Schedule repeat work on a worker", "You need a trusted polling worker with access to the batch storage.",
              .init("Match the worker", "Select a batch in Jobs. Open Workers and compare registered labels with the job’s target labels.", "If no suitable worker is listed, start the configured polling worker before expecting unattended runs."),
              .init("Set a bounded schedule", "Check the selected batch, hours between runs and number of runs. Review the total request budget before Schedule selected batch.", "Verify the schedule entry. Leaving this window open does not advance schedules."),
              .init("Verify execution", "After the due time check Jobs and worker provenance. Use Pause schedule to stop future scheduling.", "If nothing appears, check worker polling, shared storage and labels. Inspect any running job separately."))
    ]

    private static let integration: [Self] = [
        .init("device", .suite, "Run a feature in your own app", "Use a development build with FoundationEvalsDeveloper, a registered feature and DeveloperRunnerView.",
              .init("Pair the app", "Open the app’s runner and choose Start pairing. In the suite’s destination menu open Manage Devices & Apps → Find devices.", "If the app is missing, check that both devices share a network permitting discovery."),
              .init("Choose the feature", "Choose Connect for the correct app, enter the displayed code and choose Pair device. Return to the destination menu and select the device and Feature.", "Confirm the feature ID and version. The connected app controls its model and tools."),
              .init("Run a safe case", "Use test data and choose Run. Inspect the feature evidence in the saved report and trace.", "If disconnected, reconnect explicitly. Intents will not silently switch to This Mac.")),
        .init("siri", .intents, "Test a Siri conversation", "Use a test build with ToolIntent metadata, Xcode and a matching signing identity. Actions can change app data.",
              .init("Register the build", "Install and open the app once, then quit it. In Siri Studio select Choose app and select that installed build.", "If no actions appear, check ToolIntent support and the installed version. Recheck after replacing the build."),
              .init("Prepare the test", "In Setup resolve any Xcode, team and signing requirements. Open Conversations, select a conversation and mention the app in the first message.", "Use Choose expected action under the message. Add turn tests a follow-up."),
              .init("Run and inspect", "Choose Save, then Run. In Results select Observed turn for each message and compare the action and reply with your expectation.", "A required action allows extra calls. Check for unwanted actions before treating the result as correct.")),
        .init("siri-checks", .intents, "Tighten Siri action and reply checks", "Open a saved Siri Studio conversation for a test app.",
              .init("Expose advanced controls", "In Siri Studio choose Advanced → Show advanced controls. Open Conversations and select a turn.", "Make sure the expected action belongs to the installed build."),
              .init("Constrain a call", "Add an argument or result constraint for a known value. Forbid an unwanted call or require a phrase in the reply.", "Check repeat counts and any setup hooks before Run. Repeated actions may change test data."),
              .init("Read the actual call", "Save and run. In Results inspect Observed turn and the raw evidence for the failed constraint.", "If the right action received the wrong argument, compare its identifier and value before editing the scenario.")),
        .init("siri-export", .intents, "Export Siri tests and reopen results", "Choose the matching installed app in Siri Studio and save a conversation first.",
              .init("Save the scenarios", "In Advanced choose Export scenario document for an editable copy. Use Open scenario document with the same app to reload it.", "If a scenario has invalid actions, check the installed build against the selected intent metadata."),
              .init("Bring a test to Xcode", "Choose Advanced → Export Swift for one conversation or Export all scenarios as Swift. Check the generated actions and inputs before running them.", "Resolve scenario validation errors if the export is disabled. Use test data for actions with side effects."),
              .init("Revisit evidence", "Open Advanced → Open saved run or Import result bundle for an Xcode result. In Results, compare the observed turns with the scenario.", "Choose Export verdict summary for a smaller report. Check any transcripts for sensitive data before sharing.")),
        .init("direct", .intents, "Call a Mac App Intent with JSON", "Use an installed Mac test app and Xcode signing credentials. The action can change data.",
              .init("Select the action", "From Siri Studio choose Advanced → Test an action directly. In Direct Action choose the built macOS app and an Action.", "If the action is missing, confirm the selected build includes its App Intents metadata."),
              .init("Define the input", "Enter an object in Inputs JSON using the exact parameter IDs shown. Enable Compare returned value and enter the expected JSON.", "Leave comparison off only for an execution check. Match strings, numbers and booleans to their parameter types."),
              .init("Run the native test", "Review signing settings for Xcode, team and identity. Choose Run native test with safe inputs.", "Read the returned value. Use Show log in Finder or Open result bundle to distinguish setup errors from a mismatch.")),
        .init("mcp", .settings, "Connect Codex through MCP", "Use your own trusted Codex installation. The connector can access evaluation work.",
              .init("Review the connector", "Open Intents → Settings → MCP Connector. Check the status and intended installation before choosing Connect to Codex.", "If already connected, keep the existing setup. Avoid sharing manual configuration or credentials."),
              .init("Verify the connection", "Restart Codex and keep Intents open. Check that Status is running in MCP Connector.", "If unavailable, confirm Codex read the updated configuration and Intents is still running."),
              .init("Try a read first", "Ask Codex to list suites in a test project. Compare the names with the sidebar before requesting changes.", "Use Remove from Codex if you no longer want the integration, then restart Codex.")),
        .init("privacy", .settings, "Control telemetry and copy diagnostics", "These choices are separate from model, judge and connected app transfers.",
              .init("Check usage sharing", "Open Intents → Settings → Privacy. Read Share usage statistics and set your preference.", "If sharing is unavailable, local diagnostic reports can still be copied."),
              .init("Check diagnostics separately", "Review Share diagnostic statistics and its crash reporting description. Change it only if you want that sharing policy.", "Turning sharing off clears queued events. Previously received events remain separate."),
              .init("Inspect a local report", "After a problem, choose Copy diagnostic report and paste into a private document. Check recent operations and error categories.", "Review the contents before sharing. The diagnostic history covers this session only."))
    ]
}

extension TutorialBookmark {
    enum Placement { case page, prompt, actions }

    /// Keep navigation beside Stop and outside the disabled prompt editor during a request.
    func placement(for instruction: TutorialStep, busy: Bool) -> Placement {
        if busy && guide == .firstTest && index <= 2 { return .actions }
        if guide == .firstTest && index == 0 { return .prompt }
        switch instruction.target {
        case .prompt, .turn: return busy ? .actions : .prompt
        case .runPrompt, .saveTest, .swift: return .actions
        default: return .page
        }
    }

    /// Match the sample only while the user is working with the unedited starter question.
    static func isStarter(_ draft: PlaygroundDraft) -> Bool {
        draft.prompt == TutorialGuide.starter.prompt && draft.instructions.isEmpty && draft.turns.isEmpty
            && draft.image == nil && draft.features == PlaygroundDraft().features
    }

    /// Adapt the directions without changing the user's input, progress or model selection.
    func directions(for draft: PlaygroundDraft, running: Bool) -> TutorialStep {
        guard guide == .firstTest, index <= 2 else { return step }
        if running {
            return TutorialStep("Wait for the reply", "Read the answer under Response when it arrives.",
                                "Click Stop to cancel the request. Your question stays in the editor.", target: .runPrompt)
        }
        if draft.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if index == 0 { return step }
            return TutorialStep("Add a question first", "Type in Ask the model or click Try a prompt below.",
                                "Once you fill in the box, you can \(index == 1 ? "run the prompt" : "save the test").", target: .prompt)
        }
        let sample = Self.isStarter(draft)
        let answer = TutorialGuide.starter.expected
        switch index {
        case 0:
            return TutorialStep("Your prompt is ready", "Click Next to try your question with the model.",
                                sample ? "The delivery city changed from Lyon to \(answer). Look for a reply containing only \(answer)."
                                       : "Decide what the correct reply should be. You’ll use it to check the model’s answer.")
        case 1:
            let action = draft.compare || draft.primary != .general
                ? "Select On device and make sure Compare is off. Then click Run prompt."
                : "Click Run prompt below. Scroll to Response to read the model’s reply."
            let goal = sample ? "Check for exactly \(answer)." : "Compare the reply with the answer you expected."
            return TutorialStep(step.action, action, "\(goal) If you can’t run it here, click Next to save it anyway.",
                                target: draft.compare || draft.primary != .general ? nil : .runPrompt)
        default:
            return TutorialStep(step.action, "Click Turn into a test to save this question and check future replies.",
                                sample ? "Use \(answer) as the verified answer, even if the model got it wrong."
                                       : "Use the answer you know is correct, even if the model got it wrong.", target: .saveTest)
        }
    }
}
