#if os(iOS)
import SwiftUI
import UIKit

// Provider management for the explicit per-message AI translation only.
// The standalone AI assistant chat was removed; there is no chat, tool or history access.
// Existing Keychain/UserDefaults records are deliberately not cleared by this UI migration.
@MainActor public struct AITranslationSettingsView: View {
    public init() {}
    public var body: some View {
        Form {
            Section(header: Text("AI 翻译授权")) {
                NavigationLink("授权文件 / 供应商与模型") { ImportedProvidersView() }
                Text("OA 文件仅用于外部模型授权，不是 Telegram 登录。导入和保存不代表凭据、订阅或模型资格已验证。")
            }
            Section(header: Text("隐私与能力范围")) {
                Text("仅在消息菜单中手动选择“AI 翻译”并逐次确认后，才外发该条原文。不影响 Telegram 官方翻译，不读取聊天历史，不提供任何聊天助手或工具。")
            }
        }
        .navigationTitle("AI 翻译授权")
    }
}

private struct AITranslationSettingsRoot: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationView {
            AITranslationSettingsView()
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        }
        .navigationViewStyle(.stack)
    }
}

@MainActor public enum AITranslationSettingsPresentation {
    public static func controller() -> UIViewController {
        UIHostingController(rootView: AITranslationSettingsRoot())
    }
}
#endif
