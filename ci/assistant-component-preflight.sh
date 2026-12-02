#!/bin/bash
# Component-only validation; no Telegram API credentials, Bazel, archive, IPA or upload.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -s)" == Darwin ]] || { echo 'STOP: Apple SDK/macOS required; Linux source tests are not Swift execution'; exit 2; }
python3 Tests/AssistantChat/test_assistant_chat.py
python3 Tests/AssistantChat/test_three_patch_integration.py
python3 Tests/ChatGPTDiagnostics/test_build20_auth_contract.py
python3 Tests/ChatGPTModelsRepair/test_models_repair.py
python3 Tests/GroupOwnDeletePolicy/test_current_chat_scope.py
python3 Tests/GroupOwnDeletePolicy/test_ui_compile_contract.py
python3 Tests/GroupOwnDeletePolicy/run_tests.py
python3 Tests/HorizonTransfer/test_policy.py
python3 Tests/ChatGPTIntegration/test_integration.py
python3 Tests/ProviderImport/test_provider_import.py
python3 Tests/ChatGPTDiagnostics/test_diagnostics.py
python3 Tests/XiaofeijiSettings/test_settings.py
swift test --package-path PersonalChatGPTTranslation --parallel
swift test --package-path PersonalTranslation --parallel
DERIVED="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/AssistantComponentDerived"
(cd PersonalTranslation && xcodebuild -scheme ManualAITranslation -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DERIVED" CODE_SIGNING_ALLOWED=NO build)
# Parse integration sources against Apple Swift syntax. This is NOT SettingsUI/TelegramUI typecheck.
xcrun swiftc -frontend -parse submodules/SettingsUI/Sources/AIAssistantNativeController.swift submodules/SettingsUI/Sources/XiaofeijiSettingsController.swift submodules/TelegramUI/Sources/ChatInterfaceStateContextMenus.swift
printf '%s\n' 'PASS: synthetic package XCTest + iOS component compile + integration syntax; NOT full app or device UI validation'
