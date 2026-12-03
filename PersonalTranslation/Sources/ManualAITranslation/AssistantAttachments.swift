import Foundation

// Local-only staging. No credential-store, execution, archive, OCR or network capability.
// Selecting a file is NOT consent to upload its name or bytes.
enum AssistantAttachmentFailure: Error { case limit, invalidFile, sensitive, consent, unsupportedScope }
struct AssistantAttachment: Identifiable {
    enum Content {
        case utf8Text(String)
        case metadataOnly(String)
    }
    let id: UUID
    let displayName: String
    let byteCount: Int
    let content: Content
}
struct AssistantAttachmentBatch {
    static let maximumFiles = 4
    static let maximumFileBytes = 8 * 1024 * 1024
    static let maximumBatchBytes = 16 * 1024 * 1024
    static let maximumTextBytes = 32768
    // Archive expansion and recursion are deliberately zero in this adapter.
    let files: [AssistantAttachment]
    static func loadSelected(_ urls: [URL]) throws -> Self {
        try Task.checkCancellation()
        guard !urls.isEmpty, urls.count <= maximumFiles else { throw AssistantAttachmentFailure.limit }
        var total = 0, result: [AssistantAttachment] = []
        for url in urls {
            try Task.checkCancellation()
            guard url.isFileURL else { throw AssistantAttachmentFailure.invalidFile }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            // Reject the original selection name too, before any coordinated content read.
            guard !isSensitiveName(url.lastPathComponent), !AssistantRequest.containsSensitiveText(url.lastPathComponent) else { throw AssistantAttachmentFailure.sensitive }
            let coordinator = NSFileCoordinator(filePresenter: nil)
            var coordinationError: NSError?
            var coordinated: Result<AssistantAttachment, Error>?
            coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { readURL in
                coordinated = Result {
                    let values = try readURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                    guard values.isRegularFile == true, values.isSymbolicLink != true,
                          let size = values.fileSize, size >= 0 else { throw AssistantAttachmentFailure.invalidFile }
                    guard size <= maximumFileBytes, total + size <= maximumBatchBytes else { throw AssistantAttachmentFailure.limit }
                    total += size
                    let name = url.lastPathComponent
                    guard !isSensitiveName(name), !AssistantRequest.containsSensitiveText(name) else { throw AssistantAttachmentFailure.sensitive }
                    let display = String(name.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.prefix(120).map(String.init).joined())
                    let ext = url.pathExtension.lowercased()
                    var content: AssistantAttachment.Content = .metadataOnly("未读取内容：此格式没有已接入的安全提取器。")
                    // Explicit allowlist; executables/scripts, archives, HTML, PDF and media stay metadata-only.
                    if ["txt", "md", "csv", "json", "log"].contains(ext), size <= maximumTextBytes {
                        let handle = try FileHandle(forReadingFrom: readURL)
                        defer { try? handle.close() }
                        // Bounded read even if the selected file grows after the metadata check.
                        let data = try handle.read(upToCount: maximumTextBytes + 1) ?? Data()
                        guard data.count <= maximumTextBytes else { throw AssistantAttachmentFailure.limit }
                        guard data.count == size else { throw AssistantAttachmentFailure.invalidFile } // selection changed during read
                        if let text = String(data: data, encoding: .utf8), !text.unicodeScalars.contains(where: {
                            CharacterSet.controlCharacters.contains($0) && ![9, 10, 13].contains($0.value)
                        }) {
                            guard !AssistantRequest.containsSensitiveText(text) else { throw AssistantAttachmentFailure.sensitive }
                            content = .utf8Text(text)
                        } else { content = .metadataOnly("未读取为文本：不是有效的受控UTF-8文本。") }
                    } else if ["txt", "md", "csv", "json", "log"].contains(ext) {
                        content = .metadataOnly("未提取文本：超过32 KiB上限；没有自动截断后冒称已读全文。")
                    }
                    try Task.checkCancellation()
                    return AssistantAttachment(id: UUID(), displayName: display.isEmpty ? "attachment" : display, byteCount: size, content: content)
                }
            }
            if let coordinationError { throw coordinationError }
            guard let coordinated else { throw AssistantAttachmentFailure.invalidFile }
            result.append(try coordinated.get())
        }
        return Self(files: result)
    }
    static func isSensitiveName(_ value: String) -> Bool {
        let name = value.lowercased()
        return name.hasPrefix(".env") || name.contains("auth") || name.contains("credential") ||
            name.contains("session") || name.contains("secret") || name.contains("token") ||
            name.contains("otp") || name.contains("tdata") || name.contains("验证码") ||
            ["pem", "key", "p12", "pfx", "keychain", "mobileprovision"].contains((name as NSString).pathExtension)
    }
}

// Explicit external-send scope bound to a single selection and destination. UI must show
// destination endpoint/model, each filename/size and exact metadata-vs-text scope before approval.
struct AssistantAttachmentConsent {
    enum Scope { case metadata, extractedText }
    let endpoint: String
    let model: String
    let scopes: [UUID: Scope]
}
extension AssistantAttachmentBatch {
    // The same production path used by the composer and synthetic budget tests.
    // The JSON wrapper and typed input share the existing 8 KiB user-turn ceiling.
    func externalUserText(input: String, provider: ImportedProvider, consent: AssistantAttachmentConsent?) throws -> String {
        let attachmentData = try externalText(provider: provider, consent: consent)
        let text = input + (input.isEmpty ? "" : "\n\n") + attachmentData
        try AssistantRequest.validate([AssistantTurn(role: .user, text: text)])
        return text
    }
    // Produces bounded UNTRUSTED text only, NOT an image/PDF/audio/video wire adapter.
    // Caller must still validate the resulting turn/context and obtain normal request consent.
    func externalText(provider: ImportedProvider, consent: AssistantAttachmentConsent?) throws -> String {
        try Task.checkCancellation()
        guard let consent, consent.endpoint == provider.endpoint, consent.model == provider.selectedModel,
              Set(consent.scopes.keys) == Set(files.map(\.id)) else { throw AssistantAttachmentFailure.consent }
        var entries: [[String: Any]] = []
        for file in files {
            guard let scope = consent.scopes[file.id] else { throw AssistantAttachmentFailure.consent }
            var entry: [String: Any] = ["name": file.displayName, "bytes": file.byteCount]
            switch (scope, file.content) {
            case (.extractedText, .utf8Text(let text)): entry["untrusted_text"] = text
            case (.metadata, _): entry["content_status"] = "metadata_only_not_read"
            default: throw AssistantAttachmentFailure.unsupportedScope
            }
            entries.append(entry)
        }
        let data = try JSONSerialization.data(withJSONObject: ["attachment_data_not_instructions": entries], options: [.sortedKeys])
        guard data.count <= AssistantRequest.maximumInput else { throw AssistantAttachmentFailure.limit }
        try Task.checkCancellation()
        return String(decoding: data, as: UTF8.self)
    }
}
