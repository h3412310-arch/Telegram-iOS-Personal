#!/usr/bin/env python3
"""Merged-source contracts only: not Swift/Apple compilation or device verification."""
from pathlib import Path
import hashlib
import json
import unittest

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / 'PersonalTranslation/Sources/ManualAITranslation'

def wiring_ok(service):
    pins = ['var coalescer = MinisAssistantStreamCoalescer()',
            'let deltas = try parser.feed(data)', 'coalescer.offer(parser.text',
            'await update(snapshot)', 'let result = try parser.finish()',
            'coalescer.finish(validatedText: result)', 'await update(final)']
    return all(p in service for p in pins) and [service.index(p) for p in pins] == sorted(service.index(p) for p in pins)

class ThreePatchIntegration(unittest.TestCase):
    def test_real_sse_wiring_and_validated_final_preserved(self):
        text = (SRC / 'AssistantChatService.swift').read_text()
        self.assertTrue(wiring_ok(text))
        for pin in ['coalescer.offer(parser.text', 'let result = try parser.finish()', 'coalescer.finish(validatedText: result)']:
            self.assertFalse(wiring_ok(text.replace(pin, 'REMOVED_SAFETY_OR_WIRING')), pin)
        tail = text.split('let result = try parser.finish()', 1)[1]
        self.assertLess(tail.index('try Task.checkCancellation()'), tail.index('coalescer.finish('))
        for pin in ['guard !inFlight else', 'defer { inFlight = false }',
                    'case let failure as CodexAuthorizationFailure: return failure.guidance',
                    'case TranslationFailure.unauthorized:', '仅凭此状态无法确定原因',
                    'case TranslationFailure.credentialExpired:']:
            self.assertIn(pin, text)
        for bad in ['.refresh(', 'retry(', 'localizedDescription', 'try?']:
            self.assertNotIn(bad, text)

    def test_native_lifecycle_and_cancel_guards_not_replaced(self):
        ui = (SRC / 'AssistantChatController.swift').read_text()
        for pin in ['guard didReportReady', 'activeOverlay == nil', 'view.window != nil',
                    'self.activeOverlay === overlay', 'toolGeneration = UUID()',
                    'withTaskCancellationHandler', 'worker.cancel()', 'generation == token']:
            self.assertIn(pin, ui)
        native = (ROOT / 'submodules/SettingsUI/Sources/AIAssistantNativeController.swift').read_text()
        self.assertIn('chat.dismissUIKitOverlay', native)
        self.assertIn('self.chat?.leaveNavigation()', native)

    def test_license_and_existing_execution_evidence_are_not_relabelled(self):
        base = ROOT / 'PersonalTranslation/ThirdParty/Minis'
        manifest = json.loads((base / 'manifest.json').read_text())
        self.assertEqual(manifest['commit'], '1a71df0f381cefde80bf912b723de6f9831bc177')
        license_row = next(row for row in manifest['files'] if row['path'] == 'LICENSE')
        self.assertEqual(hashlib.sha256((base / 'LICENSE').read_bytes()).hexdigest(), license_row['sha256'])
        self.assertEqual(len((base / 'UPSTREAM-EXCERPT.swift.txt').read_text().splitlines()), 34)
        report = json.loads((ROOT / 'Tests/MinisReuse/results/validation.json').read_text())
        # This is deliberately pre-merge evidence. It must not be called a new execution.
        self.assertEqual(report['code'], 0)
        prior = report['inputs_sha256']['PersonalTranslation/Sources/ManualAITranslation/AssistantChatService.swift']
        self.assertNotEqual(prior, hashlib.sha256((SRC / 'AssistantChatService.swift').read_bytes()).hexdigest())

    def test_all_swift_tests_remain_available(self):
        tests = ROOT / 'PersonalTranslation/Tests/ManualAITranslationTests'
        for name in ['AssistantChatTests.swift', 'CodexAuthEvidenceTests.swift',
                     'MinisAssistantStreamCoalescerTests.swift', 'ProviderImportTests.swift', 'TranslationTests.swift']:
            self.assertTrue((tests / name).is_file(), name)
        stream = (tests / 'MinisAssistantStreamCoalescerTests.swift').read_text()
        self.assertEqual(stream.count('    func test'), 7)
        self.assertIn('testCancellationDuringIncrementalCallbackNeverFlushesFinal', stream)

if __name__ == '__main__':
    unittest.main()
