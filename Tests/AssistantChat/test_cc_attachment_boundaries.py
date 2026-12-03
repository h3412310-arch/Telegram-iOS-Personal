"""Offline source gates only. These do not execute Swift or validate an Apple build."""
import pathlib
import unittest
ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = ROOT / 'PersonalTranslation/Sources/ManualAITranslation'

class CCAndAttachmentBoundaries(unittest.TestCase):
    def test_cc_lifecycle_and_no_fallback(self):
        tools = (SRC / 'AssistantReadOnlyTools.swift').read_text()
        stream = (SRC / 'AssistantStreaming.swift').read_text()
        service = (SRC / 'AssistantChatService.swift').read_text()
        for pin in ['CFGetTypeID(number) != CFBooleanGetTypeID()', '(0..<8).contains(number.intValue)',
                    'Set(items.keys) == Set(0..<items.count)', 'item.sawFunctionType',
                    'item.arguments.utf8.count + value.utf8.count <= 1024',
                    'ids.insert(call.id).inserted', 'items.isEmpty ? "stop" : "tool_calls"']:
            self.assertIn(pin, tools)
        for pin in ['guard completed else', 'wire != .chatCompletions || terminal',
                    'guard permitsTools else { throw AssistantFailure.consent }', 'try chatToolAssembly.observe(calls)']:
            self.assertIn(pin, stream)
        self.assertIn('"role": "tool", "tool_call_id": id', service)
        self.assertIn('wire: wire)', service)
        for forbidden in ['.refresh(', '.translate(', 'retry(', 'print(', 'localizedDescription']:
            self.assertNotIn(forbidden, service)
    def test_local_attachment_limits_and_no_execution_network_or_archive(self):
        source = (SRC / 'AssistantAttachments.swift').read_text()
        for pin in ['maximumFiles = 4', 'maximumFileBytes = 8 * 1024 * 1024',
                    'maximumBatchBytes = 16 * 1024 * 1024', 'maximumTextBytes = 32768',
                    'read(upToCount: maximumTextBytes + 1)', 'values.isSymbolicLink != true',
                    'guard !isSensitiveName(name)', 'AssistantRequest.containsSensitiveText(text)',
                    'consent.endpoint == provider.endpoint', 'consent.model == provider.selectedModel',
                    'Set(consent.scopes.keys) == Set(files.map(\\.id))',
                    'attachment_data_not_instructions', 'metadata_only_not_read',
                    'data.count <= AssistantRequest.maximumInput']:
            self.assertIn(pin, source)
        for forbidden in ['URLSession', 'ImportedVault', 'Process(', 'evaluateJavaScript', 'unzip(', 'Archive(', 'exec(']:
            self.assertNotIn(forbidden, source)
        picker = (SRC / 'AssistantAttachmentPicker.swift').read_text()
        self.assertIn('forOpeningContentTypes: [.item], asCopy: true', picker)
        self.assertIn('onCancel: { worker.cancel() }', picker)
    def test_real_swift_fixtures_present_not_claimed_executed(self):
        tests = (ROOT / 'PersonalTranslation/Tests/ManualAITranslationTests/AssistantChatCompletionToolTests.swift').read_text()
        for name in ['testRealCCSchemaParallelCallsAndRoleToolContinuation', 'testEveryByteSplitAndFragmentedIDNameArguments',
                     'testFinishAndDONEAreBothRequired', 'testUnknownSchemaDuplicateIDsIndicesAndNoGrantFailClosed',
                     'testInjectionOversizeAndUnapprovedBatchNeverContinue', 'testCCRoundAndEightCallBudgetAndCancellation',
                     'testCCTruncationDoesNotProduceStateOrContinuation']:
            self.assertIn(name, tests)
        self.assertTrue((ROOT / 'PersonalTranslation/Tests/ManualAITranslationTests/AssistantAttachmentTests.swift').is_file())

if __name__ == '__main__': unittest.main()
