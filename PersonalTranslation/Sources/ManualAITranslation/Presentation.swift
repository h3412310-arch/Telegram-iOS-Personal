#if os(iOS)
import SwiftUI
import UIKit

// Provider management is independent of Telegram's native translation and account session.
// Existing Keychain/UserDefaults records are deliberately not cleared by this UI migration.
@MainActor public struct AIAssistantSettingsView: View {
    public init() {}
    public var body: some View {
        Form {
            Section(header: Text("AI 助手授权")) {
                NavigationLink("授权文件 / 供应商与模型") { ImportedProvidersView() }
                Text("OA 文件仅用于外部模型授权，不是 Telegram 登录。导入和保存不代表凭据、订阅或模型资格已验证。")
            }
            Section(header: Text("实现状态")) {
                Text("此页目前只管理本机授权与模型。聊天窗口、流式回复与可执行工具尚未接入；不会读取 Telegram 历史或自动发送内容。")
            }
        }
        .navigationTitle("AI 助手")
    }
}
#endif
