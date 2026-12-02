#!/usr/bin/env python3
"""Source/mutation privacy gates only. Real Swift execution is a separate macOS gate."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / 'PersonalTranslation/Sources/ManualAITranslation'

def read(name):
    return (SRC / name).read_text()

def request_policy(text):
    required = ['guard confirmed else', 'try validate(turns)', 'p.endpoint == ProviderImport.codexBase',
                'try secret.validateAccess()', '"tools": []', '"store": false', '"stream": true',
                'maximumInput = 8192', 'maximumContext = 32768', 'maximumTurns = 16',
                'guard !containsSensitiveText(turn.text)', 'ImportedVault.read(p)']
    return all(pin in text for pin in required)

def stream_policy(text):
    return all(pin in text for pin in ['completionHandler(nil)', 'URLSessionConfiguration.ephemeral',
        'config.httpCookieStorage = nil', 'config.urlCache = nil', 'continuation.onTermination',
        'task?.cancel()', '.bufferingOldest(272)', 'received <= 1048576', 'line.count <= 262144',
        'frameBytes <= 262144', 'text.utf8.count + delta.utf8.count <= 196608',
        'guard completed else', 'wire != .chatCompletions || terminal', 'guard final == text',
        'part["tool_calls"] == nil', 'retainedSession = nil', 'http.mimeType?.lowercased() == "text/event-stream"'])

class AssistantSourceTests(unittest.TestCase):
    def test_request_privacy_and_no_translation_prompt(self):
        core = read('AssistantChatCore.swift')
        self.assertTrue(request_policy(core))
        for forbidden in ['Translate the user text', 'TranslationProvider(', 'CodexImportedClient.shared.translate', 'messages.getHistory']:
            self.assertNotIn(forbidden, core)
        for pin in ['parts.query == nil', 'parts.user == nil', 'parts.fragment == nil']:
            self.assertIn(pin, read('Translation.swift'))

    def test_sensitive_mutations_are_rejected(self):
        core = read('AssistantChatCore.swift')
        for pin in ['guard confirmed else', 'try secret.validateAccess()', '"tools": []', '"store": false', 'maximumContext = 32768']:
            self.assertFalse(request_policy(core.replace(pin, 'UNSAFE_MUTATION')), pin)
        stream = read('AssistantStreaming.swift')
        self.assertTrue(stream_policy(stream))
        for pin in ['completionHandler(nil)', 'received <= 1048576', 'guard completed else', 'guard final == text', 'task?.cancel()']:
            self.assertFalse(stream_policy(stream.replace(pin, 'UNSAFE_MUTATION')), pin)

    def test_only_three_typed_read_only_tools(self):
        core = read('AssistantChatCore.swift')
        tools = core.split('public enum AssistantReadTool:', 1)[1].split('// Typed', 1)[0]
        self.assertEqual(re.findall(r'= "([a-z_]+)"', tools), ['get_account_summary', 'get_app_info', 'get_safe_diagnostics'])
        projection = core.split('public struct AssistantLocalInfo', 1)[1]
        for forbidden in ['ImportedVault', 'FileManager', 'UserDefaults', 'URLSession', 'peerId', 'phone', 'session', 'authkey']:
            self.assertNotIn(forbidden, projection)
        self.assertIn('Never return the snapshot itself', projection)
        self.assertIn('"http_\\(code)_lines"', projection)

    def test_ui_requires_explicit_scope_and_card_isolation(self):
        ui = read('AssistantChatController.swift')
        for pin in ['UITableView', 'UITextView', 'view.keyboardLayoutGuide', '"仅本次发送"', '"确认本次外发"',
                    'if !card { self.history = turns', 'guard requestTask == nil, let fields',
                    'willResignActiveNotification', 'self?.stop()', 'generation == token',
                    'task.cancel()', '未加入后续上下文', 'personalAI.importedSelection']:
            self.assertIn(pin, ui)
        for forbidden in ['evaluateJavaScript', 'WKWebView', 'deleteMessages', 'sendMessage(', '.wallet.', 'applyTheme', 'FileManager']:
            self.assertNotIn(forbidden, ui)
        service = read('AssistantChatService.swift')
        self.assertIn('for try await chunk', service)
        self.assertIn('try Task.checkCancellation()', service)
        for forbidden in ['.refresh(', 'translate(', 'retry(', 'try?', 'print(', 'localizedDescription']:
            self.assertNotIn(forbidden, service)

    def test_actual_telegram_navigation_and_theme_read_only_projection(self):
        wrapper = (ROOT / 'submodules/SettingsUI/Sources/AIAssistantNativeController.swift').read_text()
        for pin in ['final class AIAssistantNativeController: ViewController', 'NavigationBarPresentationData',
                    'context.sharedContext.presentationData', 'data.theme.list.itemAccentColor',
                    'context.engine.data.get(', 'self?.premium = peer?.isPremium', 'self.chat?.stop()',
                    'self.addChild(chat)']:
            self.assertIn(pin, wrapper)
        for forbidden in ['user.phone', 'username', 'authKey', 'network.request', 'messages.getHistory', 'updatePresentationThemeSettingsInteractively']:
            self.assertNotIn(forbidden, wrapper)

    def test_parallel_translation_actions_not_fallback(self):
        menu = (ROOT / 'submodules/TelegramUI/Sources/ChatInterfaceStateContextMenus.swift').read_text()
        for pin in ['text: "AI 翻译"', 'AssistantTranslationPresentation.controller(for: aiSelection)',
                    'isSensitiveServiceMessage: sensitiveAIService', 'isVerificationCodes', 'isServicePeer($0)',
                    'isEphemeral: message.containsSecretMedia', 'isProtected: isCopyProtected',
                    'if NativeTelegramTranslationPolicy.isEnabled && canTranslate', '.translate)']:
            self.assertIn(pin, menu)
        ui = read('AssistantTranslationController.swift')
        self.assertIn('CodexImportedClient.shared.translate(p, selection: selection', ui)
        self.assertIn('"同意并发送"', ui)
        self.assertNotIn('AssistantChatService.shared.reply', ui)
        self.assertNotIn('UIHostingController', ui)
        self.assertNotIn('ImportedProvidersView()', ui)

    def test_no_raw_logging_or_executable_tools(self):
        for name in ['AssistantChatCore.swift', 'AssistantChatController.swift', 'AssistantChatService.swift', 'AssistantStreaming.swift', 'AssistantTranslationController.swift']:
            text = read(name)
            self.assertIsNone(re.search(r'\b(print|NSLog|os_log)\s*\(', text), name)
            for forbidden in ['localizedDescription', 'Process(', 'evaluateJavaScript', 'SecItemCopyMatching', 'wallet.send']:
                self.assertNotIn(forbidden, text, name)

    def test_actual_swift_synthetic_tests_are_present_not_claimed_run(self):
        tests = (ROOT / 'PersonalTranslation/Tests/ManualAITranslationTests/AssistantChatTests.swift').read_text()
        for name in ['testIncrementalUTF8EveryPossibleSplitAndCRLF', 'testChatCompletionNeedsStopAndDone',
                     'testTruncatedFailedMismatchAndPostTerminalFailClosed', 'testSSELineFrameTotalAndOutputBounds',
                     'testCancellationTerminatesSyntheticStreamAndNeverCompletesPartialText',
                     'testSensitiveSelectionsBlockedBeforeExternalTranslationTransport',
                     'testExactServiceConsumesSyntheticChunksAndDoesNotReplay401']:
            self.assertIn('func ' + name, tests)
        self.assertIn('https://synthetic.invalid', tests)

if __name__ == '__main__':
    unittest.main()
