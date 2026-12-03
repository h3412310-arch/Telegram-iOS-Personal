"""Integrated source contracts, not Apple compilation or on-device UI execution."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
def read(path):
    return (ROOT / path).read_text()
CHAT = read('PersonalTranslation/Sources/ManualAITranslation/AssistantChatController.swift')
HOST = read('submodules/SettingsUI/Sources/AIAssistantNativeController.swift')
CORE = read('PersonalTranslation/Sources/ManualAITranslation/AppearanceToolCapability.swift')
BRIDGE = read('PersonalTranslation/Sources/ManualAITranslation/AppearanceUserTaskBridge.swift')
BACKEND = read('submodules/SettingsUI/Sources/Themes/TelegramAppearanceToolBackend.swift')

def section(start, end):
    return CHAT.split(start, 1)[1].split('\n    ' + end, 1)[0]

class IntegratedAppearanceContracts(unittest.TestCase):
    def test_native_owns_and_injects_actual_account_capability(self):
        self.assertIn('self.appearanceTools = TelegramAppearanceTools(context: context)', HOST)
        self.assertIn('chat.appearanceTaskBridge = AppearanceUserTaskBridge(capability: self.appearanceTools.capability)', HOST)
        self.assertEqual(HOST.count('self.appearanceTools.capability.endTurn()'), 2)
    def test_menu_prefills_only_and_send_is_trusted_entry(self):
        menu = section('@objc private func toolsPressed()', 'private func runReadTool')
        self.assertIn('self?.input.text = command', menu)
        self.assertNotIn('.submit(', menu)
        send = section('@objc private func sendPressed()', 'private func runAppearance')
        self.assertIn('AppearanceUserTask.parseSubmittedText(text)', send)
        self.assertLess(send.index('runAppearance(task, submittedText: text); return'), send.index('confirm(turns:'))
        self.assertIn('appearanceTaskBridge?.cancel()', send)
    def test_real_apply_and_undo_call_chain_not_model_prose(self):
        run = section('private func runAppearance', 'private func confirm')
        self.assertIn('bridge.submit(task)', run)
        self.assertIn('result.state == .applied', run)
        self.assertIn('runAppearance(.undo, submittedText: "/撤销外观")', run)
        self.assertIn('self.capability.call(.apply(candidate: first.id)', BRIDGE)
        self.assertIn('self.capability.call(.undo, completion: finish)', BRIDGE)
        self.assertIn('return self.commit(payload: payload, undo: false', BACKEND)
        self.assertIn('return self.commit(payload: nil, undo: true', BACKEND)
        self.assertIn('undo.addTarget(self, action: #selector(undoAppearancePressed)', CHAT)
        self.assertIn('assistant.appearance.undo', CHAT)
    def test_no_extra_appearance_confirmation_or_external_model(self):
        run = CHAT.split('private func runAppearance(_', 1)[1].split('\n    }', 1)[0]
        self.assertNotIn('UIAlertController', run)
        self.assertNotIn('AssistantChatService', run)
        self.assertNotIn('history.append', run)
        self.assertNotIn('approvedSnapshots[', run)
    def test_readonly_grants_and_owner_generation_remain(self):
        for text in ['AssistantToolGrant(snapshots: approvedSnapshots)', 'approvedSnapshots.removeAll()', 'requestRowID', 'self.activeOverlay === controller', 'parent?.navigationController?.topViewController === parent', 'self.generation == token', 'self?.updateToolState(id: id, state: state, token: token)']:
            self.assertIn(text, CHAT)
        self.assertIn('AssistantReadTool.allCases', CHAT)
        run = CHAT.split('private func runAppearance(_', 1)[1].split('\n    }', 1)[0]
        self.assertIn('approvedSnapshots.removeAll()', run)
    def test_stop_leave_background_revoke_and_remove_buttons(self):
        stop = section('public func stop()', 'private func finishRequest')
        self.assertIn('appearanceTaskBridge?.cancel()', stop)
        self.assertIn('appearanceGeneration = UUID()', stop)
        self.assertIn('rows[i].appearanceUndo = false', stop)
        self.assertIn('reload(); return', stop)
        self.assertIn('self?.stop(); self?.closeOverlay(state: .background)', CHAT)
        self.assertIn('stop()\n        closeOverlay(state: .left)', CHAT)
    def test_late_results_and_shifted_rows_cannot_mutate_new_turn(self):
        run = section('private func runAppearance', 'private func confirm')
        self.assertIn('self.appearanceGeneration == token', run)
        self.assertIn('self.rows.firstIndex(where: { $0.stableID == rowID })', run)
        self.assertIn('activeOverlay == nil, !overlayTransition, didReportReady', run)
        self.assertIn('self.operation == operation', CORE)
    def test_find_only_has_no_capability_upgrade(self):
        self.assertIn('case theme, wallpaper, undo, findThemes', CORE)
        self.assertIn('(.findThemes, .findThemes)', CORE)
        self.assertNotIn('(.findThemes, .apply', CORE)
        self.assertIn('findOnly ? .findThemes : .theme', BRIDGE)
        self.assertIn('guard !findOnly, result.state == .found', BRIDGE)
    def test_build_globs_include_new_sources_with_required_dependencies(self):
        manual = read('PersonalTranslation/BUILD')
        settings = read('submodules/SettingsUI/BUILD')
        self.assertIn('Sources/ManualAITranslation/*.swift', manual)
        self.assertIn('Sources/**/*.swift', settings)
        for target in ['ManualAITranslation', 'TelegramCore', 'TelegramPresentationData', 'TelegramUIPreferences', 'SwiftSignalKit', 'AccountContext']:
            self.assertIn(':' + target + '"', settings)
        # This checkout has one SettingsUI library, not a separate SettingsUIThemes target.
        self.assertNotIn('name = "SettingsUIThemes"', settings)
    def test_preflight_includes_both_contract_suites_and_swift_package_tests(self):
        preflight = read('ci/assistant-component-preflight.sh')
        self.assertIn('python3 Tests/AppearanceTools/test_source_contracts.py', preflight)
        self.assertIn('python3 Tests/AppearanceTools/test_native_integration.py', preflight)
        self.assertIn('python3 Tests/AssistantChat/test_cc_attachment_boundaries.py', preflight)
        self.assertIn('python3 Tests/ProviderImport/test_provider_import.py', preflight)
        self.assertIn('swift test --package-path PersonalTranslation --parallel', preflight)
        self.assertIn('submodules/SettingsUI/Sources/Themes/TelegramAppearanceToolBackend.swift', preflight)
        tests = read('PersonalTranslation/Tests/ManualAITranslationTests/AppearanceToolCapabilityTests.swift')
        self.assertEqual(len(re.findall(r'func test\w+\(', tests)), 12)
    def test_native_atomic_account_and_single_snapshot_undo_remain(self):
        for text in ['return gate.perform {', 'guard transaction.getCurrent()?.0 == context.account.id', 'if saved == nil', 'transaction.updateSharedData(snapshotKey, { _ in nil })', 'EnginePreferencesEntry(updated)']:
            self.assertIn(text, BACKEND)
        self.assertIn('if record?.0 != context.account.id { capability?.endTurn() }', BACKEND)
    def test_freeze_matrix_does_not_claim_model_driven_completion(self):
        matrix = read('Documentation/AppearanceTools/FROZEN-INTEGRATION.md')
        self.assertIn('NOT IMPLEMENTED', matrix)
        self.assertIn('SettingsUIThemes', matrix)
        self.assertIn('未执行 Apple', matrix)

if __name__ == '__main__':
    unittest.main()
