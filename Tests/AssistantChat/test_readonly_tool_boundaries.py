"""Offline source-boundary regression only; NOT Swift compilation or protocol execution."""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = ROOT / 'PersonalTranslation/Sources/ManualAITranslation'

class ReadOnlyBoundaryTests(unittest.TestCase):
    def setUp(self):
        self.tools = (SRC / 'AssistantReadOnlyTools.swift').read_text()
        self.service = (SRC / 'AssistantChatService.swift').read_text()
        self.stream = (SRC / 'AssistantStreaming.swift').read_text()
        self.ui = (SRC / 'AssistantChatController.swift').read_text()
    def test_no_device_or_execution_capability(self):
        for name in ['FileManager', 'Process(', 'shell', 'ImportedVault', 'UserDefaults', 'localInfo()', 'diagnostics.snapshot()', 'URLSession']:
            self.assertNotIn(name, self.tools)
        self.assertIn('let snapshots: [AssistantReadTool: [String: String]]', self.tools)
    def test_schema_has_no_path_or_parameter_escape_hatch(self):
        self.assertIn('"additionalProperties": false', self.tools)
        self.assertIn('"strict": true', self.tools)
        self.assertIn('== "{}"', self.tools)
        self.assertIn('Set(fields.keys) == Self.keys(tool)', self.tools)
        self.assertIn('case "version", "build"', self.tools)
    def test_budgets_and_atomic_batch_preflight(self):
        for limit in ['rounds < 3', 'calls + batch.count <= 8', 'nextBytes <= 65536', 'args.utf8.count <= 1024']:
            self.assertIn(limit, self.tools)
        self.assertLess(self.service.index('let results = try budget.results'), self.service.index('await toolState(call.id'))
        self.assertIn('180_000_000_000', self.service)
        self.assertIn('defer { group.cancelAll() }', self.service)
    def test_complete_not_prefix_authority(self):
        self.assertIn('permitsTools: Bool = false', self.stream)
        self.assertIn('try toolAssembly.validate(round.calls)', self.stream)
        self.assertIn('guard final == text', self.stream)
        self.assertIn('item.done', self.tools)
        self.assertIn('item.arguments == call.arguments', self.tools)
        self.assertIn('final == item.arguments', self.tools)
    def test_wire_not_translation_or_text_impersonation(self):
        self.assertIn('"type": "function_call_output", "call_id": call.id', self.tools)
        self.assertIn('continuation += round.output + results', self.service)
        self.assertNotIn('.translate(', self.service)
        self.assertIn('guard provider.wire != .chatCompletions', self.service)
        self.assertIn('guard wire != .chatCompletions', self.service)
        # Keep the old tools=[] privacy guard for ALL ordinary requests. Only
        # an explicit grant may select the separate Responses adapter; CC must
        # reject that grant before make() can read credentials or send anything.
        core = (SRC / 'AssistantChatCore.swift').read_text()
        self.assertIn('"tools": []', core)
        reply = self.service.split('func reply(', 1)[1].split('// Exact production consumer', 1)[0]
        granted = reply.split('if let grant {', 1)[1].split('        let request = try AssistantRequest.make', 2)
        self.assertIn('guard provider.wire != .chatCompletions', granted[0])
        self.assertIn('toolLoop(request: request', reply)
        self.assertIn('return try await consume(request: request', reply)
        self.assertNotIn('body["tools"] =', reply)
        self.assertIn('body["tools"] = grant.schemas', self.service)
        self.assertIn('snapshots[$0] != nil', self.tools)
        cc = self.stream.split('if wire == .chatCompletions', 1)[1].split('} else {', 1)[0]
        self.assertIn('part["tool_calls"] == nil', cc)
    def test_user_sees_exact_fields_before_opt_in(self):
        self.assertIn('self.approvedSnapshots[tool] = fields', self.ui)
        self.assertIn('cardText(grant.snapshots[$0]!)', self.ui)
        self.assertIn('grant: grant', self.ui)
        self.assertIn('approvedSnapshots.removeAll()', self.ui)
        self.assertIn('仅以上实际字段', self.ui)
    def test_stable_blocks_and_existing_final_flush_are_preserved(self):
        self.assertIn('token.uuidString + "." + id', self.ui)
        self.assertIn('coalescer.finish(validatedText: result)', self.service)
        self.assertIn('round.calls.isEmpty, let final = coalescer.finish', self.service)
        self.assertIn('requestRowID = rows[index].stableID', self.ui)
    def test_swift_synthetic_coverage_is_present_not_claimed_executed(self):
        tests = (ROOT / 'PersonalTranslation/Tests/ManualAITranslationTests/AssistantReadOnlyToolTests.swift').read_text()
        for name in ['testRealResponsesRoundAndFunctionOutputWire', 'testEverySplitAndTruncatedArgumentsCannotExecute', 'testPromptInjectionUnknownToolsAndExtraArgumentsFailBeforeContinuation', 'testRoundBudgetAndRepeatedCallIDFailClosed', 'testWholeBatchPreflightAndEightCallsBudget', 'testPrivateProjectionAndGrantCannotSmuggleAdditionalData', 'testCancellationAfterToolResultDoesNotTransmitIt', 'testCancellationAndUnsupportedWireNeverSend']:
            self.assertIn(name, tests)

if __name__ == '__main__':
    unittest.main()
