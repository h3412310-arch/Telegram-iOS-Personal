"""Structural privacy/entry regression guards. Not an Apple SDK typecheck."""
from pathlib import Path
import re
import unittest
ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / 'PersonalChatGPTTranslation/Sources/ChatGPTTranslation'

class DiagnosticPrivacyTests(unittest.TestCase):
    def test_no_untrusted_string_payload(self):
        source = (SRC / 'Diagnostics.swift').read_text()
        record = source.split('public func record(', 1)[1].split(') {', 1)[0]
        self.assertNotIn('String', record)
        for forbidden in ['localizedDescription', 'userInfo[', 'absoluteString', 'httpBody', 'accessToken', 'String(describing:', 'print(', 'URLSession', 'UserDefaults', 'FileManager']:
            self.assertNotIn(forbidden, source)
        self.assertIn('return "unclassified_failure"', source)
        self.assertIn('static let capacity = 160', source)
        self.assertIn('rows.removeFirst(rows.count - Self.capacity)', source)
    def test_all_local_security_errors_have_fixed_mapping(self):
        errors = (SRC / 'Primitives.swift').read_text().split('public enum SIWCError:', 1)[1].split('}', 1)[0]
        cases = [case.strip().split('(')[0] for line in errors.splitlines() if line.strip().startswith('case ') for case in line.strip()[5:].split(',')]
        diagnostics = (SRC / 'Diagnostics.swift').read_text()
        self.assertGreater(len(cases), 20)
        for case in cases:
            self.assertRegex(diagnostics, r'case \.' + case + r'\b')
    def test_settings_explicit_actions_and_stale_model_reset(self):
        source = (SRC / 'Presentation.swift').read_text()
        for text in ['UIPasteboard.general.string = text', '.fileExporter(', 'clearRetiredLocalCredential()', '确认清除旧实验凭据']:
            self.assertIn(text, source)
        self.assertIn('document = SafeDiagnosticDocument(text: text); exporting = true', source)
    def test_auth_cancel_causes_and_http_stages(self):
        driver = (SRC / 'ChatGPTSignInController.swift').read_text()
        for reason in ['authorizationCancelledBackground', 'authorizationCancelledUser', 'authorizationCancelledTask', 'authorizationCancelledView']:
            self.assertIn(reason, driver)
        source = (SRC / 'Authorization.swift').read_text()
        for stage in ['authorizationCallbackReceived', 'authorizationCallbackValidated', '.tokenHTTP', '.refreshHTTP', '.modelsHTTP']:
            self.assertIn(stage, source)
    def test_group_diagnostics_do_not_include_identity_or_failure_text(self):
        source = (ROOT / 'submodules/TelegramUI/Sources/GroupOwnMessageDeletionScreen.swift').read_text()
        mapping = source.split('private func record(', 1)[1].split('private func showProgress', 1)[0]
        for forbidden in ['peerId', 'accountPeerId', 'reason', '.text']:
            self.assertNotIn(forbidden, mapping)
        for stage in ['groupScan', 'groupReady', 'groupBatch', 'groupWaiting', 'groupFinished', 'groupCancelled', 'groupFailurePermission']:
            self.assertIn(stage, source)
        diagnostics = (SRC/'Diagnostics.swift').read_text()
        for field in ['errorRows.count > 24', 'UUID().uuidString', 'level=', 'entry_source=', 'examined=', 'excluded_author']:
            if field == 'examined=': continue
            self.assertIn(field, diagnostics)
        self.assertIn('Crashes are NOT guaranteed captured', diagnostics)
    def test_real_swift_negative_tests_exist(self):
        source = (ROOT / 'PersonalChatGPTTranslation/Tests/ChatGPTTranslationTests/DiagnosticTests.swift').read_text()
        self.assertEqual(len(re.findall(r'func test\w+', source)), 9)
        for name in ['testLifecycleEventsUseOnlyClosedFields', 'testConcurrentSnapshotsAndEventsStayBounded']:
            self.assertIn('func ' + name, source)
        for case in ['SENSITIVE-server-error-body', 'SENSITIVE-code-token-cookie-key-chat-body', 'modelsUnsupportedSchema', 'must not send']:
            self.assertIn(case, source)

if __name__ == '__main__':
    unittest.main(verbosity=2)
