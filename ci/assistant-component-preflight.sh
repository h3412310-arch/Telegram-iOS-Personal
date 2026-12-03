#!/bin/bash
# Component-only validation; no Telegram API credentials, Bazel, archive, IPA or upload.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -s)" == Darwin ]] || { echo 'STOP: Apple SDK/macOS required; Linux source tests are not Swift execution'; exit 2; }
python3 Tests/AssistantChat/test_assistant_chat.py
python3 Tests/AssistantChat/test_readonly_tool_boundaries.py
python3 Tests/AssistantChat/test_cc_attachment_boundaries.py
python3 Tests/AssistantChat/test_three_patch_integration.py
# 18 standalone appearance contracts + 12 actual integrated native-entry contracts.
python3 Tests/AppearanceTools/test_source_contracts.py
python3 Tests/AppearanceTools/test_native_integration.py
python3 Tests/LocalAssistantList/test_local_assistant_source.py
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
# SwiftPM discovers AssistantReadOnlyToolTests.swift (8 synthetic tests) together
# with the existing assistant/auth/coalescer tests; none is an external CE run.
# Also discovers AppearanceToolCapabilityTests.swift: 12 synthetic capability/bridge
# tests (including find-only non-upgrade, synchronous completion and snapshot undo).
# The Telegram engine backend itself still requires the full Apple/TG graph.
swift test --package-path PersonalTranslation --parallel
DERIVED="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/AssistantComponentDerived"
(cd PersonalTranslation && xcodebuild -scheme ManualAITranslation -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DERIVED" CODE_SIGNING_ALLOWED=NO build)
# Syntax only; these TG modules are NOT dependencies of either package above.
# LocalAssistantListTests belongs to //submodules/ChatListUI:ChatListUITests (Bazel,
# real Apple/TG dependency graph), NOT either swift test invocation. Do not count
# this parse as executing its nine XCTest cases or typechecking the bridge.
xcrun swiftc -frontend -parse submodules/SettingsUI/Sources/Themes/TelegramAppearanceToolBackend.swift submodules/SettingsUI/Sources/AIAssistantNativeController.swift submodules/SettingsUI/Sources/XiaofeijiSettingsController.swift submodules/TelegramUI/Sources/ChatInterfaceStateContextMenus.swift submodules/AccountContext/Sources/AccountContext.swift submodules/AccountContext/Sources/LocalAIAssistantBridge.swift submodules/ChatListUI/Sources/Node/ChatListNode.swift submodules/ChatListUI/Sources/Node/ChatListNodeEntries.swift submodules/ChatListUI/Sources/Node/ChatListLocalAssistantItem.swift submodules/ChatListUI/Sources/Node/LocalAssistantListPolicy.swift submodules/SettingsUI/Sources/LocalAIAssistantFactory.swift submodules/TelegramUI/Sources/SharedAccountContext.swift submodules/ChatListUI/Tests/LocalAssistantListTests.swift
printf '%s\n' 'PASS: synthetic package XCTest + iOS component compile + integration syntax; NOT ChatListUITests execution, TG typecheck, full app or device UI validation'
