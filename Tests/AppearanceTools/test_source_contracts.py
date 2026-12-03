"""Local source/API contract gates only; these do NOT compile or execute Swift."""
from pathlib import Path
import unittest
ROOT = Path(__file__).resolve().parents[2]
CORE = (ROOT / 'PersonalTranslation/Sources/ManualAITranslation/AppearanceToolCapability.swift').read_text()
NATIVE = (ROOT / 'submodules/SettingsUI/Sources/Themes/TelegramAppearanceToolBackend.swift').read_text()

def source(path):
    return (ROOT / path).read_text()

class AppearanceSourceContracts(unittest.TestCase):
    def test_default_deny_and_trusted_source_only(self):
        self.assertIn('private var intent: AppearanceIntent?', CORE)
        self.assertIn('case explicitUserAction(AppearanceIntent), untrusted', CORE)
        self.assertIn('guard let intent = self.intent, self.finish == nil', CORE)
        self.assertNotIn('NSRegularExpression', CORE)
    def test_typed_appearance_only_surface(self):
        requests = CORE.split('public enum AppearanceToolRequest {')[1].split('}')[0]
        self.assertEqual(requests.count('case '), 4)
        for forbidden in ['URL', 'account', 'message', 'wallet', 'payment', 'source', 'scope']:
            self.assertNotIn(forbidden, requests)
    def test_catalog_bound_handles(self):
        self.assertIn('self.candidates[id] == .theme', CORE)
        self.assertIn('self.candidates[id] == .wallpaper', CORE)
        self.assertIn('self.payloads[candidate]', NATIVE)
        self.assertIn('UUID().uuidString', NATIVE)
    def test_real_theme_and_wallpaper_signatures(self):
        engine = source('submodules/TelegramCore/Sources/TelegramEngine/Themes/TelegramEngineThemes.swift')
        self.assertIn('public func getChatThemes(accountManager: AccountManager<TelegramAccountManagerTypes>, forceUpdate: Bool = false, onlyCached: Bool = false)', engine)
        self.assertIn('public func wallpapers(forceUpdate: Bool = false)', engine)
        self.assertIn('getChatThemes(accountManager: context.sharedContext.accountManager, forceUpdate: true)', NATIVE)
        self.assertIn('context.engine.themes.wallpapers(forceUpdate: true)', NATIVE)
    def test_real_transaction_contract(self):
        impl = source('submodules/TelegramCore/Sources/AccountManager/AccountManagerImpl.swift')
        self.assertIn('public let getCurrent: () -> (AccountRecordId, [Types.Attribute])?', impl)
        self.assertIn('public let getSharedData:', impl)
        self.assertIn('public let updateSharedData:', impl)
        self.assertIn('public typealias EngineDataBuffer = ValueBoxKey', source('submodules/TelegramCore/Sources/TelegramEngine/ItemCache/TelegramEngineItemCache.swift'))
    def test_ui_mode_and_renderer_contract(self):
        settings = source('submodules/TelegramUIPreferences/Sources/BubblelessThemeSettings.swift')
        self.assertIn('var currentModeTheme: PresentationThemeReference', settings)
        self.assertIn('var currentModeAutomaticThemeSwitchSetting: AutomaticThemeSwitchSetting', settings)
        renderer = source('submodules/TelegramPresentationData/Sources/MakePresentationTheme.swift')
        self.assertIn('public func makePresentationTheme(cloudTheme: TelegramTheme, baseTheme: TelegramBaseTheme? = nil)', renderer)
        self.assertIn('makePresentationTheme(cloudTheme: theme, baseTheme: nil)', NATIVE)
        self.assertNotIn('makePresentationTheme(cloudTheme: theme)', NATIVE)
    def test_no_arbitrary_downloader_or_purchase(self):
        for forbidden in ['URLSession', 'URL(string:', 'WKWebView', 'dlopen', 'Process(', 'purchase(', 'installTheme(', 'setChatTheme(', 'setChatWallpaper(']:
            self.assertNotIn(forbidden, NATIVE)
        self.assertIn('!query.contains("://")', NATIVE)
        self.assertIn('file: nil, settings: cleanSettings', NATIVE)
    def test_bounded_structured_data(self):
        for required in ['query.utf8.count <= 128', 'theme.slug.utf8.count <= 128', '(1...4).contains(settings.count)', '$0.messageColors.count <= 4', 'themes.prefix(64)', 'wallpapers.prefix(256)', '2 * 1024 * 1024']:
            self.assertIn(required, NATIVE)
        self.assertEqual(NATIVE.count('timeout(15.0'), 2)
        self.assertEqual(NATIVE.count('then(.single(.unavailable))'), 2)
    def test_unknown_resource_types_fail_closed(self):
        policy = NATIVE.split('private static func safeWallpaper')[1].split('private static func sanitized')[0]
        self.assertIn('default: return false', policy)
        self.assertNotIn('case .file:', policy)
        self.assertNotIn('case .image:', policy)
    def test_atomic_undo_single_snapshot(self):
        self.assertNotIn('FileManager', NATIVE)
        self.assertNotIn('snapshotURL', NATIVE)
        self.assertIn('if saved == nil', NATIVE)
        self.assertIn('transaction.updateSharedData(snapshotKey, { _ in snapshotWrite })', NATIVE)
        self.assertLess(NATIVE.index('guard let encoded = EnginePreferencesEntry(updated)'), NATIVE.index('if undo { transaction.updateSharedData(snapshotKey'))
        self.assertIn('transaction.updateSharedData(snapshotKey, { _ in nil })', NATIVE)
        self.assertIn('updated.themeSpecificChatWallpapers = saved.before.themeSpecificChatWallpapers', NATIVE)
        self.assertIn('0x415050554E444F31', NATIVE)
    def test_cancel_switch_and_stale_completion(self):
        self.assertIn('return gate.perform {', NATIVE)
        self.assertIn('guard transaction.getCurrent()?.0 == context.account.id', NATIVE)
        self.assertIn('if record?.0 != context.account.id { capability?.endTurn() }', NATIVE)
        self.assertIn('self.operation == operation', CORE)
        self.assertIn('finish?(committed ??', CORE)
    def test_no_unrelated_setting_writes(self):
        for forbidden in ['setCurrentId(', 'updateRecord(', 'setAccessChallengeData(', 'inAppNotificationSettings', 'walletState', 'sendMessage']:
            self.assertNotIn(forbidden, NATIVE)
        self.assertNotIn('updated.fontSize =', NATIVE)
        self.assertNotIn('updated.chatBubbleSettings =', NATIVE)

    def test_timeout_and_empty_completion_are_failures_not_empty_catalog_success(self):
        self.assertNotIn('then(.single([]))', NATIVE)
        self.assertNotIn('alternate: .single([])', NATIVE)
        self.assertEqual(NATIVE.count('case .unavailable:'), 2)
        self.assertEqual(NATIVE.count('官方目录暂不可用或请求超时'), 2)
        self.assertEqual(NATIVE.count('case .cancelled:'), 2)
    def test_trusted_entry_is_current_raw_submission_not_model_output(self):
        patch = source('Documentation/AppearanceTools/trusted-entry.patch')
        self.assertIn('let text = input.text ?? ""', patch)
        self.assertIn('AppearanceUserTask.parseSubmittedText(text)', patch)
        self.assertIn('runAppearance(task, submittedText: text); return', patch)
        self.assertNotIn('AssistantChatService.shared.reply', patch)
        self.assertNotIn('diff --git a/PersonalTranslation/Sources/ManualAITranslation/AssistantChatService.swift', patch)
    def test_exact_grammar_does_not_use_regex_or_model_classification(self):
        bridge = source('PersonalTranslation/Sources/ManualAITranslation/AppearanceUserTaskBridge.swift')
        self.assertIn('if text == "/换壁纸"', bridge)
        self.assertIn('if text == "/撤销外观"', bridge)
        self.assertIn(r'!text.contains("\n")', bridge)
        self.assertNotIn('NSRegularExpression', bridge)
        self.assertNotIn('AssistantChatService', bridge)
    def test_find_only_never_auto_applies(self):
        bridge = source('PersonalTranslation/Sources/ManualAITranslation/AppearanceUserTaskBridge.swift')
        self.assertIn('guard !findOnly, result.state == .found, let first = result.candidates.first', bridge)
        self.assertIn('self.capability.call(.apply(candidate: first.id)', bridge)
        self.assertIn('self.capability.endTurn()\n            completion(result)', bridge)
    def test_real_host_injection_and_undo_button_not_prose_claim(self):
        host = source('Documentation/AppearanceTools/native-adapter.patch')
        entry = source('Documentation/AppearanceTools/trusted-entry.patch')
        self.assertIn('chat.appearanceTaskBridge = AppearanceUserTaskBridge(capability: self.appearanceTools.capability)', host)
        self.assertIn('result.state == .applied', entry)
        self.assertIn('undo.addTarget(self, action: #selector(undoAppearancePressed)', entry)
        self.assertIn('runAppearance(.undo, submittedText: "/撤销外观")', entry)
        self.assertIn('appearanceTaskBridge?.cancel()', entry)
    def test_synchronous_completion_and_reentry_have_source_regressions(self):
        tests = source('PersonalTranslation/Tests/ManualAITranslationTests/AppearanceToolCapabilityTests.swift')
        self.assertIn('testSynchronousAutoApplyAndReentrantUserUndo', tests)
        self.assertIn('testBridgeStopBeforeCommitNeverApplies', tests)
        self.assertIn('testBridgeStopAfterCommitStillOffersUndo', tests)
        self.assertIn('testFindOnlyNeverAppliesAndRevokesTurn', tests)

if __name__ == '__main__':
    unittest.main()
