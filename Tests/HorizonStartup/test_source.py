#!/usr/bin/env python3
"""Host-side regression checks; no credentials, iOS SDK or dependencies required."""
import ast
import json
import os
from pathlib import Path
import tempfile

root = Path(__file__).resolve().parents[2]
source = (root / 'build-system/Make/BuildConfiguration.py').read_text()
node = next(n for n in ast.parse(source).body if isinstance(n, ast.ClassDef) and n.name == 'BuildConfiguration')
ns = {'json': json, 'os': os}
exec(compile(ast.Module(body=[node], type_ignores=[]), '<BuildConfiguration>', 'exec'), ns)
Config = ns['BuildConfiguration']
def config(bundle='org.h3412310.horizonchat', group=''):
    return Config(bundle, '0', 'test-placeholder', 'TEST', 'true', 'false', '0', 'horizonchat', '', False, False, group)
with tempfile.TemporaryDirectory() as temp:
    for group in ['', 'group.c62c547e05ec8894.2']:
        path = Path(temp) / 'variables.bzl'
        config(group=group).write_to_variables_file('/test/bazel', False, '', path)
        text = path.read_text()
        line = next(x for x in text.splitlines() if x.startswith('telegram_selfsign_app_group_identifier = '))
        assert json.loads(line.partition(' = ')[2]) == group
for group in ['invalid', 'group.x"\n', 'group.<script>', 'group.']:
    try:
        config(group=group)
        raise AssertionError('invalid configuration accepted')
    except ValueError:
        pass
try:
    config(bundle='ph.telegra.Telegraph', group='group.example')
    raise AssertionError('selfsign enabled for official build')
except ValueError:
    pass
# Exhaustive runtime container-call audit: all Swift requests go through the shared helper.
for directory in ['Telegram', 'submodules']:
    for path in (root / directory).rglob('*.swift'):
        assert 'containerURL(forSecurityApplicationGroupIdentifier:' not in path.read_text(), path
startup = (root / 'submodules/BuildConfig/Sources/HorizonStartup.m').read_text()
assert 'HorizonSelectStorage(pinState, shared != nil)' in startup
assert 'localizedDescription' not in startup
assert 'NSLog(' not in startup
assert 'v1 phase=%ld\\n' in startup
app = (root / 'submodules/TelegramUI/Sources/AppDelegate.swift').read_text()
termination = app.split('func applicationWillTerminate', 1)[1].split('\n    }', 1)[0]
assert 'Logger.sharedIfInitialized?' in termination
assert 'Logger.shared.log(' not in termination
assert 'self.showStartupNotice(fatal: true)' in app
print('PASS: configuration opt-in, invalid input, official-build isolation, all Swift container sites, diagnostics and termination guard')

# V2 is an explicit appearance/diagnostics subset, not a destructive history tool.
import platform
import shutil
import subprocess
horizon = (root / 'submodules/SettingsUI/Sources/Themes/HorizonTools.swift').read_text()
settings = (root / 'submodules/SettingsUI/Sources/Themes/ThemeSettingsController.swift').read_text()
native_settings = (root / 'submodules/SettingsUI/Sources/XiaofeijiSettingsController.swift').read_text()
assert 'horizonButton' not in settings and 'presentHorizonTools' not in settings
assert 'ItemListController(context: context, state: signal)' in native_settings
assert 'HorizonTransferPolicy.isSupported' in native_settings
preferences = (root / 'submodules/TelegramUIPreferences/Sources/PresentationThemeSettings.swift').read_text()
presentation = (root / 'submodules/TelegramPresentationData/Sources/PresentationData.swift').read_text()
keys = (root / 'submodules/TelegramUIPreferences/Sources/PostboxKeys.swift').read_text()
for color in ['0x168544', '0x95EC69', '0xEDEDED']:
    assert color in preferences
for forbidden in ['deleteMessages', 'clearHistory', 'removeItem', 'apiKey', 'Logger.shared', 'URLSession', '.account.peerId']:
    assert forbidden not in horizon, forbidden
assert 'JSONEncoder' not in horizon and 'JSONDecoder' not in horizon
assert 'UserDefaults' not in horizon
assert 'Apply green & white' not in horizon and '确认应用' not in horizon
assert 'horizonRestoreAppearance(accountManager:' not in native_settings  # redundant custom restore UI removed; backend/prefs below stay protected
assert 'public func horizonRestoreAppearance(' in preferences
assert 'horizonUsesBuiltinAppearance ? horizonAppearancePreset(settings) : settings' in preferences
assert 'Bundle.main.bundleIdentifier == "org.h3412310.horizonchat"' in preferences
assert 'HorizonAppGroupIdentifier' in preferences
migration = preferences.split('public func horizonInitializeAppearance(', 1)[1].split('\npublic func horizonRestoreAppearance', 1)[0]
assert 'horizonAppearanceState) == nil' in migration
assert 'EnginePreferencesEntry(HorizonAppearanceState(previous: current))' in migration
assert 'EnginePreferencesEntry(horizonAppearancePreset(current))' in migration
assert migration.count('transaction.updateSharedData(') == 2
for forbidden in ['JSONEncoder', 'JSONDecoder', 'UserDefaults', 'Logger', 'DispatchQueue', '.start(', '.transaction', 'try!']:
    assert forbidden not in migration, forbidden
initial = presentation.split('return accountManager.transaction { transaction -> InternalData in', 1)[1]
assert initial.index('horizonInitializeAppearance(transaction: transaction)') < initial.index('transaction.getSharedData(')
assert presentation.count('horizonInitializeAppearance(') == 1
assert 'case horizonAppearanceState = 206001' in keys
assert 'trigger: .explicitNone' in preferences and 'bubbles.bubbleMode = true' in preferences
restore = preferences.split('public func horizonRestoreAppearance(', 1)[1].split('\npublic func updatePresentation', 1)[0]
assert 'EnginePreferencesEntry(current.withUpdatedTheme' in restore
assert 'horizonAppearanceState, ' not in restore  # Never clear the completion marker.
assert 'withUpdatedFontSize' not in restore
assert 'size.intValue <= 65536' in horizon
assert '.suffix(256)' in horizon
assert 'horizonSafeStartupPhases(input).map' in horizon
assert 'group-v1:' in startup and 'pin.hasPrefix("group-v1:")' in horizon
assert 'deleteMessages' not in native_settings and 'clearHistory' not in native_settings
assert '打开 AI 助手' not in native_settings and 'AI 翻译授权' in native_settings and '手动 API Key 翻译设置' not in native_settings and 'ChatGPT 官方登录与翻译' not in native_settings
manual_action = native_settings.split('case 31:', 1)[1].split('default:', 1)[0]
assert 'AITranslationSettingsPresentation.controller()' in manual_action
assert 'AIAssistantNativeController' not in native_settings
assert 'presentImpl' not in native_settings
# Run the actual production Swift sanitizer on the macOS CI host, not a Python reimplementation.
start = horizon.index('func horizonSafeStartupPhases(')
end = horizon.index('\nfunc horizonDiagnosticReport', start)
sanitizer = horizon[start:end]
swift_tests = r'''
let valid = (1...14).map { "v1 phase=\($0)" }.joined(separator: "\n")
precondition(horizonSafeStartupPhases(valid) == Array(1...14))
let invalid = ["v1 phase=0", "v1 phase=15", "v1 phase=-1", "v1 phase=01", "v1 phase=+1", "v1 phase=1=secret", "v1 phase=1 token=secret", "https://private.invalid", "token=secret", "v1 phase=999999999999999999999999", "v1 phase=1\r"]
precondition(horizonSafeStartupPhases(invalid.joined(separator: "\n")).isEmpty)
precondition(horizonSafeStartupPhases("").isEmpty)
precondition(horizonSafeStartupPhases("v1 phase=1\nv1 phase=14") == [1, 14])
precondition(horizonSafeStartupPhases(Array(repeating: "v1 phase=2", count: 1000).joined(separator: "\n")).count == 256)
print("PASS: actual production Swift diagnostic sanitizer, closed vocabulary, injection rejection, bounded output")
'''
if shutil.which('swift'):
    with tempfile.TemporaryDirectory() as temp:
        script = Path(temp) / 'HorizonSanitizerTest.swift'
        script.write_text(sanitizer + swift_tests)
        subprocess.run(['swift', str(script)], check=True, timeout=120)
        # Execute the exact production RawObjectData.encode precondition in a CHILD.
        # This is the V2 failure: `try?` cannot catch a Swift precondition trap.
        raw_source = (root / 'submodules/Postbox/Sources/Utils/Encoder/AdaptedPostboxEncoder.swift').read_text()
        raw = raw_source.split('    public final class RawObjectData: Encodable {', 1)[1].split('\n    }', 1)[0]
        repro = Path(temp) / 'RawObjectDataCrash.swift'
        repro.write_text('import Foundation\nfinal class RawObjectData: Encodable {' + raw + '\n}\nlet _ = try? JSONEncoder().encode(RawObjectData(typeHash: 1, data: Data()))\n')
        binary = Path(temp) / 'raw-object-crash'
        subprocess.run(['swiftc', str(repro), '-o', str(binary)], check=True, timeout=120)
        import resource
        def no_core():
            resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
        result = subprocess.run([str(binary)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, preexec_fn=no_core, timeout=30)
        assert result.returncode in (-4, -5), 'Production RawObjectData JSON encoding must trap, not throw'
        print('PASS: actual production RawObjectData JSON precondition trap reproduced in isolated child; try? is not protection')
elif platform.system() == 'Darwin':
    raise AssertionError('CI must execute the production Swift sanitizer')
else:
    print('SKIP locally: Swift unavailable; actual production sanitizer execution is required on macOS CI')
print('PASS: automatic first-launch/upgrade appearance, atomic native backup, persistent manual choices, bounded diagnostics, non-destructive scope')
