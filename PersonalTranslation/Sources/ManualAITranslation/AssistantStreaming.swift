import Foundation

// Incremental byte framing: no full-response buffering, no UTF-8 decoding across split bytes.
struct AssistantSSEParser {
    let wire: ImportedProtocol
    private var line = Data()
    private var fields: [String] = []
    private var frameBytes = 0
    private var total = 0
    private var count = 0
    private var skipLF = false
    private var completed = false
    private var terminal = false
    private(set) var text = ""
    private let permitsTools: Bool
    private var toolAssembly = AssistantToolAssembly()
    private var chatToolAssembly = AssistantChatToolAssembly()
    private(set) var toolRound: AssistantToolRound?

    init(wire: ImportedProtocol, permitsTools: Bool = false) {
        self.wire = wire; self.permitsTools = permitsTools
    }
    mutating func feed(_ bytes: Data) throws -> [String] {
        total += bytes.count
        guard total <= 1048576 else { throw AssistantFailure.tooLarge }
        var deltas: [String] = []
        for byte in bytes {
            if skipLF { skipLF = false; if byte == 10 { continue } }
            if byte == 10 || byte == 13 {
                if byte == 13 { skipLF = true }
                if let delta = try finishLine() { deltas.append(delta) }
            } else {
                line.append(byte)
                guard line.count <= 262144 else { throw AssistantFailure.tooLarge }
            }
        }
        return deltas
    }
    private mutating func finishLine() throws -> String? {
        guard let value = String(data: line, encoding: .utf8) else { throw AssistantFailure.protocolViolation }
        line.removeAll(keepingCapacity: true)
        if value.isEmpty {
            defer { fields.removeAll(keepingCapacity: true); frameBytes = 0 }
            guard !fields.isEmpty else { return nil }
            count += 1
            guard count <= 20000 else { throw AssistantFailure.tooLarge }
            return try event(fields.joined(separator: "\n"))
        }
        frameBytes += value.utf8.count
        guard frameBytes <= 262144 else { throw AssistantFailure.tooLarge }
        if value.hasPrefix("data:") {
            var field = String(value.dropFirst(5))
            if field.hasPrefix(" ") { field.removeFirst() }
            fields.append(field)
        }
        return nil
    }
    private mutating func event(_ payload: String) throws -> String? {
        guard !terminal else { throw AssistantFailure.protocolViolation }
        if payload == "[DONE]" {
            guard completed else { throw AssistantFailure.incomplete }
            terminal = true
            return nil
        }
        guard let object = try JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
              object["error"] == nil || object["error"] is NSNull else { throw AssistantFailure.protocolViolation }
        var delta: String?
        if wire == .chatCompletions {
            guard let choices = object["choices"] as? [[String: Any]], choices.count <= 1 else { throw AssistantFailure.protocolViolation }
            if choices.isEmpty { return nil } // optional usage-only frame
            guard !completed, let choice = choices.first, choice["index"] as? Int == 0,
                  let part = choice["delta"] as? [String: Any], part["function_call"] == nil,
                  Set(part.keys).isSubset(of: ["role", "content", "tool_calls", "refusal"]),
                  part["role"] == nil || part["role"] as? String == "assistant",
                  part["refusal"] == nil || part["refusal"] is NSNull else { throw AssistantFailure.protocolViolation }
            if let calls = part["tool_calls"] {
                guard permitsTools else { throw AssistantFailure.consent }
                try chatToolAssembly.observe(calls)
            }
            if let content = part["content"], !(content is NSNull) {
                guard let value = content as? String else { throw AssistantFailure.protocolViolation }
                delta = value
            }
            if let reason = choice["finish_reason"], !(reason is NSNull) {
                guard let reason = reason as? String else { throw AssistantFailure.protocolViolation }
                if permitsTools {
                    toolRound = try chatToolAssembly.round(text: text + (delta ?? ""), reason: reason)
                } else {
                    guard reason == "stop" else { throw AssistantFailure.incomplete }
                }
                completed = true
            }
        } else {
            guard !completed, let type = object["type"] as? String else { throw AssistantFailure.protocolViolation }
            if permitsTools { try toolAssembly.observe(object) }
            switch type {
            case "response.output_text.delta":
                guard let value = object["delta"] as? String else { throw AssistantFailure.protocolViolation }
                delta = value
            case "response.completed":
                guard let response = object["response"] as? [String: Any] else { throw AssistantFailure.protocolViolation }
                let final: String
                if permitsTools {
                    let round = try AssistantToolRound.parse(response)
                    try toolAssembly.validate(round.calls)
                    toolRound = round; final = round.text
                } else {
                    final = try CodexImportedClient.responseText(JSONSerialization.data(withJSONObject: response))
                }
                guard final == text else { throw AssistantFailure.protocolViolation }
                completed = true
            case "response.function_call_arguments.delta", "response.function_call_arguments.done":
                guard permitsTools else { throw AssistantFailure.incomplete }
            case "response.failed", "response.incomplete", "error", "response.refusal.delta", "response.refusal.done":
                throw AssistantFailure.incomplete
            default: break // bounded lifecycle/reasoning metadata is never interpreted as commands
            }
        }
        if let delta {
            guard text.utf8.count + delta.utf8.count <= 196608 else { throw AssistantFailure.tooLarge }
            text += delta
        }
        return delta
    }
    func finish() throws -> String {
        guard line.isEmpty, fields.isEmpty, completed, wire != .chatCompletions || terminal,
              (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (permitsTools && !(toolRound?.calls.isEmpty ?? true))) else { throw AssistantFailure.incomplete }
        return text
    }
}

enum AssistantNetworkChunk { case response(Int), data(Data) }
protocol AssistantStreamingTransport {
    func stream(_ request: URLRequest) -> AsyncThrowingStream<AssistantNetworkChunk, Error>
}

struct AssistantURLTransport: AssistantStreamingTransport {
    func stream(_ request: URLRequest) -> AsyncThrowingStream<AssistantNetworkChunk, Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingOldest(272)) { continuation in
            let delegate = AssistantStreamDelegate(continuation: continuation)
            let config = URLSessionConfiguration.ephemeral
            config.httpCookieStorage = nil; config.httpShouldSetCookies = false
            config.urlCache = nil; config.requestCachePolicy = .reloadIgnoringLocalCacheData
            config.timeoutIntervalForRequest = 90; config.timeoutIntervalForResource = 180
            let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
            delegate.retainUntilCompletion(session)
            let task = session.dataTask(with: request)
            continuation.onTermination = { [weak session, weak task] _ in task?.cancel(); session?.invalidateAndCancel() }
            task.resume()
        }
    }
}

// URLSession serial delegate queue owns all mutable state; the stream has a bounded queue.
private final class AssistantStreamDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let continuation: AsyncThrowingStream<AssistantNetworkChunk, Error>.Continuation
    private var received = 0
    private var ended = false
    private var retainedSession: URLSession?
    init(continuation: AsyncThrowingStream<AssistantNetworkChunk, Error>.Continuation) { self.continuation = continuation }
    func retainUntilCompletion(_ session: URLSession) { retainedSession = session }
    private func fail(_ error: Error, session: URLSession) {
        guard !ended else { return }; ended = true
        continuation.finish(throwing: error); session.invalidateAndCancel(); retainedSession = nil
    }
    private func yield(_ chunk: AssistantNetworkChunk, session: URLSession) {
        switch continuation.yield(chunk) {
        case .dropped: fail(AssistantFailure.tooLarge, session: session)
        case .terminated: session.invalidateAndCancel()
        case .enqueued: break
        @unknown default: fail(AssistantFailure.protocolViolation, session: session)
        }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil); fail(TranslationFailure.network, session: session)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard !ended, let http = response as? HTTPURLResponse else {
            completionHandler(.cancel); fail(AssistantFailure.protocolViolation, session: session); return
        }
        do {
            try TranslationFailure.checkHTTP(http.statusCode)
            guard http.mimeType?.lowercased() == "text/event-stream" else { throw AssistantFailure.protocolViolation }
            guard response.expectedContentLength <= 1048576 else { throw AssistantFailure.tooLarge }
            yield(.response(http.statusCode), session: session)
            completionHandler(ended ? .cancel : .allow)
        } catch { completionHandler(.cancel); fail(error, session: session) }
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !ended else { return }
        received += data.count
        guard received <= 1048576 else { fail(AssistantFailure.tooLarge, session: session); return }
        // Normalize callbacks to bounded chunks; never allow an unbounded buffered network response.
        for offset in stride(from: 0, to: data.count, by: 4096) {
            guard !ended else { return }
            yield(.data(data.subdata(in: offset..<min(offset + 4096, data.count))), session: session)
        }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard !ended else { return }; ended = true
        if let error { continuation.finish(throwing: error) } else { continuation.finish() }
        session.finishTasksAndInvalidate(); retainedSession = nil
    }
}
