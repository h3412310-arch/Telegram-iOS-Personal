#if os(iOS)
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct SafeDiagnosticDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    var text: String
    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws {
        text = String(data: configuration.file.regularFileContents ?? Data(), encoding: .utf8) ?? ""
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

// Shared by both translation packages; keep one sanitized snapshot/Files export implementation.
public struct ChatGPTDiagnosticsView: View {
    let diagnostics: SIWCDiagnostics
    var additionalReport = ""
    public init(diagnostics: SIWCDiagnostics, additionalReport: String = "") {
        self.diagnostics = diagnostics
        self.additionalReport = additionalReport
    }
    private func snapshot() -> String { diagnostics.snapshot() + "\n\n" + SIWCImportedAuthDiagnostics.shared.snapshot() + (additionalReport.isEmpty ? "" : "\n\n" + additionalReport) }
    @State private var text = ""
    @State private var exporting = false
    @State private var document = SafeDiagnosticDocument(text: "")
    @State private var notice = ""
    @State private var clearLegacy = false
    @State private var clearingLegacy = false
    public var body: some View {
        VStack(alignment: .leading) {
            Text("自动记录本 App 受控模块：最近 160 条事件及 24 条错误摘要，重启即清除。不保证捕获崩溃，不收集原始日志。不自动上传；导出时在“文件”中选择位置。")
            HStack {
                Button("刷新") { text = snapshot() }
                Button("复制") { text = snapshot(); UIPasteboard.general.string = text; notice = "已复制安全诊断（剪贴板可能被其他 App 读取）。" }
                Button("导出到文件") { text = snapshot(); document = SafeDiagnosticDocument(text: text); exporting = true }
                Button("清空", role: .destructive) { diagnostics.clear(); SIWCImportedAuthDiagnostics.shared.clear(); text = snapshot(); notice = "已清空本机内存诊断；已复制或导出的副本需自行删除。" }
            }
            Button("清理已停用的实验登录凭据…", role: .destructive) { clearLegacy = true }.disabled(clearingLegacy)
            if !notice.isEmpty { Text(notice) }
            ScrollView { Text(text).font(.system(.caption, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .padding()
        .navigationTitle("翻译与本人消息批删诊断")
        .onAppear { text = snapshot() }
        .alert("仅清除旧实验登录的本机凭据？", isPresented: $clearLegacy) {
            Button("取消", role: .cancel) {}
            Button("确认清除旧实验凭据", role: .destructive) {
                clearingLegacy = true
                Task { @MainActor in
                    defer { clearingLegacy = false }
                    do {
                        try await ChatGPTServices.authorization.clearRetiredLocalCredential()
                        UserDefaults.standard.set(false, forKey: "personalSIWC.enabled")
                        UserDefaults.standard.removeObject(forKey: "personalSIWC.model")
                        notice = "已清除旧实验登录的本机凭据；未连接网络或撤销远程会话。文件导入的供应商和 API Key 不受影响。"
                    } catch { notice = "清除失败，请解锁设备后重试；未清除导入的供应商。" }
                }
            }
        } message: { Text("实验登录和独立翻译入口已停用。仅在您确认后清除旧登录钥匙串，不影响 auth.json / Kelivo 导入的独立凭据，也不连接服务器。如需撤销远程会话，请前往 ChatGPT 设置。") }
        .fileExporter(isPresented: $exporting, document: document, contentType: .plainText,
                      defaultFilename: "current-chat-safe-diagnostics") { result in
            switch result {
            case .success: notice = "安全诊断已导出。"
            case .failure: notice = "导出未完成或已取消；没有自动上传。"
            }
        }
    }
}

private struct ChatGPTDiagnosticsRoot: View {
    var additionalReport = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationView {
            ChatGPTDiagnosticsView(diagnostics: ChatGPTServices.authorization.diagnostics, additionalReport: additionalReport)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        }
    }
}

// The retired experimental OAuth UI has no settings/message route or lifecycle tasks.
// Diagnostics remains public because API translation, file import and deletion share it.
@MainActor public enum ChatGPTTranslationPresentation {
    public static func diagnosticsController(additionalReport: String = "") -> UIViewController {
        UIHostingController(rootView: ChatGPTDiagnosticsRoot(additionalReport: additionalReport))
    }
}
#endif
