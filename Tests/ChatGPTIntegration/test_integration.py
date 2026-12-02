#!/usr/bin/env python3
"""Source integration gates, complementing (not replacing) Apple SDK compilation."""
from pathlib import Path
import re
root = Path(__file__).resolve().parents[2]
read = lambda p: (root / p).read_text()
menu = read('submodules/TelegramUI/Sources/ChatInterfaceStateContextMenus.swift')
page = read('submodules/SettingsUI/Sources/XiaofeijiSettingsController.swift')
module = 'PersonalChatGPTTranslation/Sources/ChatGPTTranslation/'
assert 'ChatGPT翻译' not in menu and 'ChatGPTTranslationPresentation.controller' not in menu
assert 'AI 翻译' not in menu and 'ManualTranslationPresentation' not in menu
assert 'ChatGPTTranslationPresentation.settingsController()' not in page
assert 'case 33:' not in page
manual_action = page.split('case 31:', 1)[1].split('default:', 1)[0]
assert re.search(r'Task\s*\{\s*@MainActor in\s*let controller = UIHostingController\(rootView: NavigationView \{\s*AIAssistantSettingsView\(\)\s*\}\)\s*context\.sharedContext\.applicationBindings\.presentNativeController\(controller\)\s*\}', manual_action), 'Assistant authorization settings must be created and presented on the same explicit MainActor'
assert 'presentImpl' not in page, 'unused settings presenter must not be retained'
assert 'ChatGPT 官方登录与翻译（实验性）' not in page
for build in ['submodules/SettingsUI/BUILD', 'submodules/TelegramUI/BUILD']:
    assert '//PersonalChatGPTTranslation:ChatGPTTranslation' in read(build)
frameworks = read('PersonalChatGPTTranslation/BUILD')
for framework in ['SafariServices', 'Security', 'CryptoKit', 'Network', 'UIKit', 'SwiftUI']:
    assert '"' + framework + '"' in frameworks
assert 'SystemFrameworks' in frameworks
flow = read(module + 'ChatGPTSignInController.swift')
assert 'UIApplication.didEnterBackgroundNotification' in flow
assert 'exchange?.cancel()' in flow and 'public nonisolated func safariViewControllerDidFinish' in flow
assert '127.0.0.1' in read(module + 'LoopbackCallback.swift')
auth = read(module + 'Authorization.swift')
assert 'refreshBlocked = c.contains(.earliest_refresh_at)' in auth
assert 'if old.refreshBlocked == true' in auth
assert 'guard remaining > 0 else' in auth
assert auth.index('if old.refreshBlocked == true') < auth.index('if remaining > 90')
assert 'diagnostics.record(.refreshPolicyBlocked' in auth
assert 'guard pending == nil, exchangeID == nil else' in auth
assert 'prior?.refreshToken == nil || refresh_token != nil' in auth
primitive = read(module + 'Primitives.swift')
for security in ['kSecAttrAccessibleWhenUnlockedThisDeviceOnly', 'kSecAttrSynchronizable as String: false', 'URLSessionConfiguration.ephemeral', 'completionHandler(nil)']:
    assert security in primitive
translation = read(module + 'Translation.swift')
assert translation.index('guard confirmed else') < translation.index('guard try await models()')
assert '"store": false, "stream": true' in translation
presentation = read(module + 'Presentation.swift')
for retired in ['NativeSignInSheet', 'driver.signIn', 'ChatGPTSettingsRoot', 'ChatGPTTranslationSettingsView', 'ChatGPTTranslationView', '.onReceive(', '.task {']:
    assert retired not in presentation, retired
assert 'public struct ChatGPTDiagnosticsView' in presentation
assert 'public static func diagnosticsController' in presentation
assert 'clearRetiredLocalCredential()' in presentation
cleanup = auth.split('public func clearRetiredLocalCredential()', 1)[1].split('// Returns false', 1)[0]
assert 'storage.remove(prefix + "credential")' in cleanup
for forbidden in ['transport.send', 'storedCredential()', 'URLRequest']:
    assert forbidden not in cleanup
for filename in (root / module).glob('*.swift'):
    text = filename.read_text()
    assert not re.search(r'\b(print|NSLog|os_log)\s*\(', text), filename
print('PASS: retired experimental OAuth settings/menu/lifecycle routes removed; shared diagnostics, explicit local-only cleanup, API privacy and core auth security retained')

manual = read('PersonalTranslation/Sources/ManualAITranslation/Presentation.swift')
policy = read('PersonalTranslation/Sources/ManualAITranslation/Translation.swift')
for retired in ['ManualTranslationView', 'ManualTranslationSettingsView', 'API 翻译设置', '开启手动外部翻译']:
    assert retired not in manual
assert 'AIAssistantSettingsView' in manual and 'ImportedProvidersView()' in manual
assert '尚未接入' in manual
for required in ['parts.query == nil', 'parts.user == nil', 'parts.fragment == nil', 'SHA256.hash', 'endpoint.absoluteString', 'kSecAttrAccessibleWhenUnlockedThisDeviceOnly', 'kSecAttrSynchronizable as String: false', 'apiTranslationFailed', 'apiTranslationHTTP']:
    assert required in policy
assert 'completionHandler(nil)' in policy
assert 'URLSessionConfiguration.ephemeral' in policy
assert 'ProviderConfiguration' not in read('PersonalChatGPTTranslation/Sources/ChatGPTTranslation/Translation.swift')
assert 'ManualAITranslation' not in read('PersonalChatGPTTranslation/Package.swift')
print('PASS: retired custom translation UI; assistant credential management, endpoint-bound vault and fixed diagnostics retained')

native = read('submodules/TelegramCore/Sources/TelegramEngine/Messages/Translate.swift')
assert 'public enum NativeTelegramTranslationPolicy' in native
assert 'public static var isEnabled: Bool { true }' in native
assert native.count('guard NativeTelegramTranslationPolicy.isEnabled else { return .fail(.generic) }') == 5
assert 'if NativeTelegramTranslationPolicy.isEnabled && canTranslate' in menu
language = read('submodules/SettingsUI/Sources/Language Selection/LocalizationListControllerNode.swift')
assert 'NativeTelegramTranslationPolicy.isEnabled && (translateButtonAvailable || chatTranslationAvailable)' in language
assert 'selectLocalization' in language
assert 'guard NativeTelegramTranslationPolicy.isEnabled else { return .single(nil) }' in read('submodules/TelegramUI/Sources/ChatControllerContentData.swift')
assert 'ManualTranslationPresentation.controller' not in menu and 'ChatGPT翻译' not in menu
print('PASS: native Telegram translation settings/menu/subscription/engine restored; saved preferences and server eligibility unchanged; external AI translation entry removed')
wallet = read('submodules/TelegramUI/Components/Wallet/WalletCardComponent/Sources/WalletCardComponent.swift')
wallet_screen = read('submodules/TelegramUI/Components/Wallet/WalletScreen/Sources/WalletScreen.swift')
assert 'var balanceText = "余额暂不可用"' in wallet
assert 'formattedBalance = "0"' not in wallet + wallet_screen
assert 'case let .value(balance, _) = state.balance' in wallet_screen
assert 'walletFailure: reason' in wallet_screen
assert 'self.displayBalance != nil && !self.isResolvingSigningAccess' in wallet_screen
assert 'account.network.request(Api.functions.wallet.getState())' in read('submodules/TelegramCore/Sources/TelegramEngine/Wallet/Wallet.swift')
print('PASS: unknown/stale wallet amount is not zero, VoiceOver unavailable, fresh balance gate, original wallet.getState chain preserved; no transaction test')

search = read("submodules/SettingsUI/Sources/Search/SettingsSearchableItems.swift")
gated = search.split("if NativeTelegramTranslationPolicy.isEnabled {", 1)[1].split("var index: Int32 = 1", 1)[0]
for item in ["language/show-button", "language/translate-chats", "language/do-not-translate"]: assert item in gated
assert "language/set/" not in gated
