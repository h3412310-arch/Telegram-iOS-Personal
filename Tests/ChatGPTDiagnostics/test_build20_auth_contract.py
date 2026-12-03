"""Offline source contracts only. Apple XCTest/Swift typecheck are not run here."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
MANUAL = ROOT / 'PersonalTranslation/Sources/ManualAITranslation'
SHARED = ROOT / 'PersonalChatGPTTranslation/Sources/ChatGPTTranslation'
IMPORT = (MANUAL / 'ProviderImport.swift').read_text()
CLIENT = (MANUAL / 'CodexImportedClient.swift').read_text()
AUTH = (SHARED / 'ImportedAuthDiagnostics.swift').read_text()
PRESENTATION = (SHARED / 'Presentation.swift').read_text()
TESTS = (ROOT / 'PersonalTranslation/Tests/ManualAITranslationTests/CodexAuthEvidenceTests.swift').read_text()

class AuthSourceContracts(unittest.TestCase):
    def test_fixed_routes_and_headers_unchanged(self):
        self.assertIn('https://chatgpt.com/backend-api/codex', IMPORT)
        self.assertIn('p.endpoint == ProviderImport.codexBase', CLIENT)
        for field in ['Authorization', 'ChatGPT-Account-Id', 'originator']:
            self.assertIn('forHTTPHeaderField: "' + field + '"', CLIENT)
        self.assertIn('https://auth.openai.com/oauth/token', CLIENT)
        self.assertIn('"grant_type": "refresh_token", "client_id": Self.clientID, "refresh_token": refresh', CLIENT)
        self.assertIn('"store": false, "stream": p.wire == .codex', CLIENT)

    def test_expiry_is_bounded_and_deny_only(self):
        expiry = IMPORT[IMPORT.index('    static func accessExpiry('):IMPORT.index('\nstruct PendingProvider')]
        for guard in ['access.utf8.count <= 32768', 'parts.count == 3', 'bytes.count <= 12288',
                      'object["exp"] as? NSNumber', 'CFBooleanGetTypeID()', 'seconds.isFinite',
                      'return min(a, b)', 'expiryState(now: now) == .expired']:
            self.assertIn(guard, expiry)
        for forbidden in ['object["sub"]', 'object["email"]', 'object["account_id"]', 'URLSession', 'refresh(']:
            self.assertNotIn(forbidden, expiry)
        self.assertIn('case TranslationFailure.credentialExpired:', CLIENT)
        self.assertIn('try secret.validateAccess()', CLIENT)

    def test_new_expiry_never_inherits_old_token_expiry(self):
        refresh = CLIENT[CLIENT.index('    func refresh('):CLIENT.index('    func translate(')]
        self.assertIn('secret.expiresAt = nil', refresh)
        self.assertLess(refresh.index('secret.access = access'), refresh.index('ImportedRefreshSessions.shared.commit(secret, lease: lease)'))
        self.assertIn('testRefreshWithoutExpiresInStillGuardsReplacementJWTExpiry', TESTS)
        self.assertIn('testAlreadySavedAuthJSONWithoutExpiresAtCannotSendExpiredAccess', TESTS)

    def test_source_stays_in_endpoint_bound_vault_not_provider_metadata(self):
        metadata = IMPORT[IMPORT.index('public struct ImportedProvider:'):IMPORT.index('struct ImportedSecret:')]
        self.assertNotIn('credentialSource', metadata)
        self.assertIn('credentialSource: .authJSON', IMPORT)
        self.assertIn('credentialSource: .kelivo', IMPORT)
        self.assertIn('"org.personal.imported-provider."+p.id, endpoint: URL(string: p.endpoint)', IMPORT)
        self.assertIn('source: secret.credentialSource ?? .legacy', CLIENT)

    def test_only_finite_error_code_not_message_is_exported(self):
        classifier = AUTH[AUTH.index('    public static func classify'):AUTH.index('public enum SIWCAuthPhase')]
        for accepted in ['nested?["code"]', 'root["code"]', 'root["error"]', 'data.count <= 16_384', 'Self(rawValue: code.lowercased()) ?? .unknown']:
            self.assertIn(accepted, classifier)
        for forbidden in ['["message"]', '["error_description"]', 'String(decoding:', 'localizedDescription']:
            self.assertNotIn(forbidden, AUTH)
        self.assertIn('rows.count > 32', AUTH)
        self.assertIn('code: SIWCAuthCode = .unknown', AUTH)
        self.assertIn('SIWCImportedAuthDiagnostics.shared.snapshot()', PRESENTATION)
        self.assertIn('SIWCImportedAuthDiagnostics.shared.clear()', PRESENTATION)

    def test_401_no_automatic_refresh_replay_or_fallback(self):
        checked = CLIENT[CLIENT.index('    private func checked('):CLIENT.index('    private func request(')]
        self.assertEqual(checked.count('transport.send('), 1)
        self.assertNotRegex(checked, r'\b(?:refresh|translate|models)\(')
        self.assertIn('if let secret = evidence, status == 401 || (status == 400 && endpoint == .oauthRefresh)', checked)
        self.assertIn('if code != .unknown { throw CodexAuthorizationFailure', checked)
        self.assertIn('try TranslationFailure.checkHTTP(status)', checked)
        self.assertNotIn('while ', CLIENT)

    def test_synthetic_runtime_tests_exist_but_not_claimed_executed(self):
        self.assertEqual(len(re.findall(r'    func test\w+\(', TESTS)), 5)
        for assertion in ['mock.requests.isEmpty', 'mock.requests.count, 1', 'mock.requests.count, 2',
                          'private-server-message', 'code=invalid_grant', 'source=kelivo']:
            self.assertIn(assertion, TESTS)
        self.assertIn('as CodexAuthorizationFailure', (MANUAL / 'AssistantChatService.swift').read_text())
        self.assertIn('catch let failure as CodexAuthorizationFailure', (MANUAL / 'ImportedProvidersView.swift').read_text())

if __name__ == '__main__':
    unittest.main(verbosity=2)
