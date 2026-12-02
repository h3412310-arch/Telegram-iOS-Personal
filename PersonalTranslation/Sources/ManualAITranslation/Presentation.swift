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
            Section(header: Text("隐私与能力范围")) {
                Text("聊天窗口只发送本窗口手写对话，逐次确认服务、模型与字节范围；本机只读卡片需另行同意外发。不自动读取 Telegram 历史；没有消息发送、删除、安全、钱包、登录或主题修改工具。网络外观工具尚未实现。")
            }
        }
        .navigationTitle("AI 助手")
    }
}
#endif
