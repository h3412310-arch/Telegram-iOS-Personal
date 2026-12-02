#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers
import UIKit
import ChatGPTTranslation

@MainActor struct ImportedProvidersView: View {
    @StateObject private var store = ImportedProviderStore()
    @AppStorage("personalAI.importedSelection") private var active = ""
    @State private var pickFile = false
    @State private var importing = false
    @State private var importGeneration = UUID()
    @State private var preview: ImportPreview?
    @State private var confirm = false
    @State private var status = ""
    var body: some View {
        Form {
            Section(header: Text("本机授权文件导入")) {
                Button("从文件选择 auth.json / Kelivo ZIP") {
                    preview = nil; status = ""; importGeneration = UUID(); pickFile = true
                }.disabled(importing)
                Text("只在本机解析。导入不等于验证身份或请求可用；未知 OAuth、原生 Anthropic / Gemini / Vertex 不支持。不会上传整个文件或发起测试请求。")
                Text("支持标准 OpenAI Chat Completions、Responses 及固定官方 Codex。自定义请求头/请求体、代理、多密钥配置会明确跳过；启用模型含别名或模型级协议/请求覆盖也跳过，不会静默改写。模型显示名、推理和工具偏好不移植，仅管理原始模型标识。")
            }
            if let pending = preview {
                Section(header: Text("导入预览（尚未保存）")) {
                    Text("可导入 \(pending.providers.count) 个供应商、\(pending.modelCount) 个模型")
                    ForEach(pending.providers.map(\.metadata)) { p in
                        Text("\(p.name) · \(p.wire == .codex ? "Codex Responses" : (p.wire == .responses ? "OpenAI Responses" : "OpenAI Chat Completions")) · \(URL(string: p.endpoint)?.host ?? "") · \(p.models.count) 个模型")
                    }
                    ForEach(ImportSkip.allCases, id: \.rawValue) { reason in
                        if let count = pending.skipped[reason] { Text("跳过 \(count)：\(reason.rawValue)") }
                    }
                    Text("文件可能含可直接使用的敏感凭据。请确认上述接收域名可信。确认后只将必需凭据保存到设备钥匙串，不将原文件、邮箱、会话身份或 JWT 声明加入持久配置。")
                    Button("确认保存到本机钥匙串…") { confirm = true }.disabled(pending.providers.isEmpty)
                    Button("丢弃预览", role: .cancel) { preview = nil }
                }
            }
            Section(header: Text("助手供应商与模型")) {
                Picker("助手供应商", selection: $active) {
                    Text("未选择助手供应商").tag("")
                    ForEach(store.providers) { Text($0.name).tag($0.id) }
                }
                ForEach(store.providers) { p in
                    NavigationLink(p.name) { ImportedProviderDetail(store: store, provider: p) }
                }
                Text("每个助手供应商分别保存模型选择；不会自动切换、付费兜底、重试或外发聊天历史。API 可能计费，Codex 可能消耗计划额度。")
            }
            Section(header: Text("统一安全诊断")) {
                NavigationLink("查看 / 复制 / 导出诊断日志") { ChatGPTDiagnosticsView(diagnostics: ChatGPTServices.authorization.diagnostics) }
                Text("导入、模型请求、手动刷新及 HTTP/固定错误码自动记录；无令牌、声明、网址、身份或正文。导入成功从不标记为请求通过。")
            }
            if !status.isEmpty { Text(status) }
        }
        .navigationTitle("供应商授权与模型")
        .sheet(isPresented: $pickFile) {
            ProviderImportDocumentPicker { urls in
                pickFile = false
                guard let urls = urls else {
                    ChatGPTServices.authorization.diagnostics.record(.providerImportCancelled)
                    status = "已取消文件选择；未读取或保存凭据。"
                    return
                }
                ChatGPTServices.authorization.diagnostics.record(.providerImportSelected)
                guard urls.count == 1, let url = urls.first else {
                    rejectImport(.selection); return
                }
                importing = true
                status = "正在本机读取并检查文件…"
                let generation = importGeneration
                // File-provider coordination and ZIP inflation must not block the main actor.
                DispatchQueue.global(qos: .userInitiated).async {
                    let result = ProviderImportFileReader.readPreview(url)
                    ProviderImportFileReader.removeSandboxImportCopy(url)
                    DispatchQueue.main.async {
                        guard generation == importGeneration else {
                            ChatGPTServices.authorization.diagnostics.record(.providerImportCancelled)
                            return
                        }
                        importing = false
                        switch result {
                        case .success(let pending):
                            preview = pending
                            ChatGPTServices.authorization.diagnostics.record(.providerImportPreview, accepted: pending.providers.count, skipped: pending.skipped.values.reduce(0,+))
                            for reason in ImportSkip.allCases {
                                if let count = pending.skipped[reason] {
                                    ChatGPTServices.authorization.diagnostics.record(.providerImportSkipped, skipped: count, skipReason: reason.diagnostic)
                                }
                            }
                            for entry in pending.providers {
                                let wire = entry.metadata.wire
                                ChatGPTServices.authorization.diagnostics.record(.providerImportPreview, accepted: 1,
                                    importedProtocol: wire == .codex ? .codex : (wire == .responses ? .responses : .chatCompletions),
                                    authKind: wire == .codex ? .oauthBearer : .apiKeyBearer)
                            }
                            status = pending.providers.isEmpty
                                ? "文件已解析，但没有受支持的供应商；请查看预览中的跳过原因。未保存凭据。"
                                : "仅完成本机格式预览；未验证凭据或访问任何供应商。"
                        case .failure(let failure): rejectImport(failure)
                        }
                    }
                }
            }.interactiveDismissDisabled()
        }
        .alert("保存这些供应商凭据？", isPresented: $confirm) {
            Button("取消", role: .cancel) {}
            Button("确认本机保存") {
                do {
                    guard let pending = preview else { return }
                    try store.accept(pending)
                    ChatGPTServices.authorization.diagnostics.record(.providerImportSaved, accepted: pending.providers.count)
                    status = "已保存到本机钥匙串，尚未验证请求可用。请分别选择模型并逐次确认发送。"; preview = nil
                } catch {
                    status = "保存失败，未添加此次供应商列表。"
                    ChatGPTServices.authorization.diagnostics.record(.providerImportSaveFailed, importFailure: .storage)
                }
            }
        } message: { Text("不会连接网络。供应商列表只保存模型标识与地址等非凭据配置。原有配置不会被覆盖。") }
        .onDisappear { preview = nil; importGeneration = UUID(); importing = false }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            preview = nil; importGeneration = UUID(); importing = false
        }
    }
    private func rejectImport(_ failure: SIWCProviderImportFailure) {
        preview = nil
        ChatGPTServices.authorization.diagnostics.record(.providerImportRejected, importFailure: failure)
        switch failure {
        case .selection: status = "未导入：请选择一个 JSON 或 ZIP 文件。"
        case .read: status = "未导入：无法读取文件。请先在“文件”中下载到本机，再重新选择。"
        case .size: status = "未导入：文件为空或超过 2 MiB 本机导入上限。"
        case .archive: status = "未导入：ZIP 格式暂不兼容或安全检查失败；请查看诊断的 archive_reason。此提示不代表 OAuth 凭据无效。"
        case .schema: status = "未导入：文件结构不是受支持的 auth.json 或 Kelivo 备份。"
        case .unsupported: status = "未导入：此授权格式暂不支持；未猜测 OAuth 类型或保存凭据。"
        case .storage: status = "保存失败，未添加此次供应商列表。"
        }
    }

}

// Native import-as-copy avoids depending on an external provider URL after dismissal.
// Keep the public JSON/ZIP UTIs (not app-exported private type identifiers).
private struct ProviderImportDocumentPicker: UIViewControllerRepresentable {
    var completion: ([URL]?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json, .zip], asCopy: true)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        ChatGPTServices.authorization.diagnostics.record(.providerImportPickerPresented)
        return picker
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private var completion: (([URL]?) -> Void)?
        init(completion: @escaping ([URL]?) -> Void) { self.completion = completion }
        private func finish(_ urls: [URL]?) {
            // UIKit delegate callbacks are on main; deliver exactly once, including cancel.
            let callback = completion; completion = nil; callback?(urls)
        }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { finish(urls) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(nil) }
    }
}

// No UIKit/View conformance: coordination and parsing remain callable off the main actor.
enum ProviderImportFileReader {
    static func removeSandboxImportCopy(_ url: URL) {
        // Only picker-owned sandbox copies; never delete a selected external original.
        let fileManager = FileManager.default
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        var roots = [fileManager.temporaryDirectory]
        if let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first {
            roots.append(documents.appendingPathComponent("Inbox", isDirectory: true))
        }
        guard roots.contains(where: { resolved.path.hasPrefix($0.resolvingSymlinksInPath().standardizedFileURL.path + "/") }),
              (try? resolved.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return }
        do { try fileManager.removeItem(at: resolved) }
        catch { ChatGPTServices.authorization.diagnostics.record(.providerImportCopyCleanupFailed) }
    }
    static func readPreview(_ url: URL) -> Result<ImportPreview, SIWCProviderImportFailure> {
        let diagnostics = ChatGPTServices.authorization.diagnostics
        guard url.isFileURL, ["json", "zip"].contains(url.pathExtension.lowercased()) else { return .failure(.selection) }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        // A sandbox import copy need not grant a security scope. A false return is NOT an error.
        diagnostics.record(.providerImportReadStart)
        var coordinationError: NSError?
        var result: Result<Data, SIWCProviderImportFailure> = .failure(.read)
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { readableURL in
            do {
                let values = try readableURL.resourceValues(forKeys: [.isRegularFileKey])
                guard values.isRegularFile == true, let stream = InputStream(url: readableURL) else { return }
                stream.open(); defer { stream.close() }
                var bytes = Data()
                var buffer = [UInt8](repeating: 0, count: 65536)
                while true {
                    // Read at most cap+1; never mmap or trust absent/stale provider size metadata.
                    let count = stream.read(&buffer, maxLength: min(buffer.count, BoundedKelivoZIP.maximum + 1 - bytes.count))
                    guard count >= 0 else { return }
                    if count == 0 { break }
                    bytes.append(contentsOf: buffer.prefix(count))
                    guard bytes.count <= BoundedKelivoZIP.maximum else { result = .failure(.size); return }
                }
                guard !bytes.isEmpty else { result = .failure(.size); return }
                result = .success(bytes)
            } catch { result = .failure(.read) }
        }
        guard coordinationError == nil else { return .failure(.read) }
        switch result {
        case .failure(let failure): return .failure(failure)
        case .success(let data):
            diagnostics.record(.providerImportReadSucceeded)
            diagnostics.record(.providerImportParseStart)
            do { return .success(try ProviderImport.parse(data, zip: url.pathExtension.lowercased() == "zip")) }
            catch let failure as KelivoArchiveError {
                diagnostics.record(.providerImportRejected, importFailure: .archive, archiveFailure: failure.reason)
                return .failure(.archive)
            }
            catch ImportFailure.archive { return .failure(.archive) }
            catch ImportFailure.unsupported { return .failure(.unsupported) }
            catch { return .failure(.schema) }
        }
    }
}

@MainActor private struct ImportedProviderDetail: View {
    @ObservedObject var store: ImportedProviderStore
    @State var provider: ImportedProvider
    @State private var model = ""
    @State private var status = ""
    @State private var operation: Task<Void, Never>?
    @State private var confirmModels = false
    @State private var confirmRefresh = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Form {
            Text(provider.name)
            Text(URL(string: provider.endpoint)?.host ?? "")
            Picker("已导入模型", selection: $model) {
                Text("请手填或选择").tag("")
                ForEach(provider.models, id: \.self) { Text($0).tag($0) }
                if !model.isEmpty && !provider.models.contains(model) { Text(model).tag(model) }
            }
            TextField("手填模型标识", text: $model).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("保存此供应商的模型选择") {
                guard ProviderImport.model(model) else { status = "模型标识不能为空或超过 128 个 ASCII 字节。"; return }
                provider.selectedModel = model; store.update(provider); status = "已保存；未验证模型资格。"
            }
            if provider.wire == .codex {
                Button("请求官方 Codex 模型列表…") { confirmModels = true }.disabled(operation != nil)
                Button("手动刷新 Codex 凭据…") { confirmRefresh = true }.disabled(operation != nil)
                Text("只访问固定官方 Codex 后端；与原有 ChatGPT 登录独立。刷新会向官方授权服务器发送刷新令牌，可能轮换凭据。无自动刷新、401 重放或付费 API 兜底。失败请重新导入，勿连续刷新。")
            }
            if operation != nil { Button("取消当前请求") { operation?.cancel() } }
            Text("未执行真实凭据可用性测试。导入不代表帐号身份、订阅资格或模型权限已验证。")
            Button("删除此供应商及本机凭据", role: .destructive) {
                guard operation == nil else { return }
                do { try store.remove(provider); dismiss() } catch { status = "无法删除设备钥匙串，请解锁后重试。" }
            }.disabled(operation != nil)
            if !status.isEmpty { Text(status) }
        }
        .navigationTitle("供应商模型")
        .onAppear { model = provider.selectedModel }
        .alert("向官方请求模型目录？", isPresented: $confirmModels) {
            Button("取消", role: .cancel) {}
            Button("确认请求") { run(refresh: false) }
        } message: { Text("只发送此供应商的令牌和帐号标识，不发送聊天正文。会连接 chatgpt.com。") }
        .alert("向官方刷新此凭据？", isPresented: $confirmRefresh) {
            Button("取消", role: .cancel) {}
            Button("确认刷新一次") { run(refresh: true) }
        } message: { Text("只连接 auth.openai.com；可能轮换刷新令牌。不会自动重试或发送聊天内容。") }
        .onDisappear { operation?.cancel() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in operation?.cancel() }
    }
    private func run(refresh: Bool) {
        operation = Task { @MainActor in
            defer { operation = nil }
            do {
                if refresh {
                    try await CodexImportedClient.shared.refresh(provider, confirmed: true)
                    status = "刷新响应已安全存储；未验证推理可用。"
                } else {
                    let models = try await CodexImportedClient.shared.models(provider, confirmed: true)
                    try Task.checkCancellation(); provider.models = models; store.update(provider)
                    status = "已收到 \(models.count) 个可展示模型；不等于聊天推理请求已通过。"
                }
            } catch is CancellationError { status = "已取消；不会自动重试。若刷新已在服务器发生，请重新导入最新凭据。" }
            catch let failure as CodexAuthorizationFailure { status = failure.guidance }
            catch TranslationFailure.unauthorized { status = "未认证（HTTP 401）。请重新导入最新授权并核对授权类型；不能仅据此判断令牌无效。不会自动刷新、重放或切换服务。" }
            catch TranslationFailure.credentialExpired { status = "本机凭据已过期或即将到期，未发送请求。可重新导入最新凭据，或明确确认手动刷新一次。" }
            catch TranslationFailure.forbidden { status = "权限或资格被拒绝（HTTP 403）；导入不代表服务资格。" }
            catch TranslationFailure.endpointUnsupported { status = "服务不支持此操作路径；请核对供应商类型与配置。" }
            catch { status = "请求未通过，请查看统一安全诊断；不会显示服务端原始错误、自动重试或切换服务。" }
        }
    }
}
#endif
