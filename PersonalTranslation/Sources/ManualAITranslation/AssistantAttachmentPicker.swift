#if canImport(UIKit)
import UIKit
import UniformTypeIdentifiers

// Standalone entry point, intentionally not mounted in the main controller in this patch.
// Host retains this adapter for picker lifetime, calls cancel() on dismissal/background,
// and previews batch metadata/extraction status before separate external-send confirmation.
@MainActor
final class AssistantAttachmentPickerAdapter: NSObject, UIDocumentPickerDelegate {
    private var task: Task<Void, Never>?
    private let completion: (Result<AssistantAttachmentBatch, Error>) -> Void
    init(completion: @escaping (Result<AssistantAttachmentBatch, Error>) -> Void) {
        self.completion = completion
    }
    func makePicker() -> UIDocumentPickerViewController {
        // Any file type may be selected; extraction is separately allowlisted and bounded.
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = self
        return picker
    }
    func cancel() { task?.cancel(); task = nil }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { cancel() }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        cancel()
        task = Task { [weak self] in
            let worker = Task.detached(priority: .userInitiated) { try AssistantAttachmentBatch.loadSelected(urls) }
            do {
                let batch = try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
                try Task.checkCancellation()
                self?.completion(.success(batch))
            } catch {
                if !Task.isCancelled { self?.completion(.failure(error)) }
            }
        }
    }
    deinit { task?.cancel() }
}
#endif
