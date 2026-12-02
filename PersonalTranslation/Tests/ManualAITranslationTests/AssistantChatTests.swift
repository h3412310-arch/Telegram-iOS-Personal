import XCTest
@testable import ManualAITranslation

private struct AssistantFixtureTransport: AssistantStreamingTransport {
    let payload: Data
    var status = 200
    var holdOpen = false
    var started: (() -> Void)?
    var terminated: (() -> Void)?
    func stream(_ request: URLRequest) -> AsyncThrowingStream<AssistantNetworkChunk, Error> {
        AsyncThrowingStream { continuation in
            continuation.onTermination = { _ in terminated?() }
            continuation.yield(.response(status))
            for byte in payload { continuation.yield(.data(Data([byte]))) }
            started?()
            if !holdOpen { continuation.finish() }
        }
    }
}
private actor AssistantUpdateRecorder {
    var texts: [String] = []
    func append(_ text: String) { texts.append(text) }
    func last() -> String? { texts.last }
}

final class AssistantChatTests: XCTestCase {
    private func provider(_ wire: ImportedProtocol) -> ImportedProvider {
        ImportedProvider(id: "synthetic-id", name: "Synthetic provider", endpoint: wire == .codex ? ProviderImport.codexBase : "https://synthetic.invalid/v1/chat/completions", wire: wire, models: ["synthetic-model"], selectedModel: "synthetic-model")
    }
    private func event(_ object: [String: Any]) throws -> String {
        "data: " + String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self) + "\n\n"
    }
    private func responses(_ text: String = "你好🙂") throws -> Data {
        let delta = try event(["type": "response.output_text.delta", "delta": text])
        let done = try event(["type": "response.completed", "response": ["status": "completed", "output": [["type": "message", "content": [["type": "output_text", "text": text]]]]]])
        return Data((delta + done).utf8)
    }
    private func chat(_ text: String = "hello") throws -> Data {
        let delta = try event(["choices": [["index": 0, "delta": ["content": text], "finish_reason": NSNull()]]])
        let stop = try event(["choices": [["index": 0, "delta": [:], "finish_reason": "stop"]]])
        return Data((delta + stop + "data: [DONE]\n\n").utf8)
    }
    func testIncrementalUTF8EveryPossibleSplitAndCRLF() throws {
        let data = try responses()
        for split in 0...data.count {
            var parser = AssistantSSEParser(wire: .codex)
            _ = try parser.feed(Data(data.prefix(split)))
            _ = try parser.feed(Data(data.dropFirst(split)))
            XCTAssertEqual(try parser.finish(), "你好🙂")
        }
        for newline in ["\r\n", "\r"] {
            let converted = Data(String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\n", with: newline).utf8)
            var parser = AssistantSSEParser(wire: .responses)
            var deltas: [String] = []
            for byte in converted { deltas += try parser.feed(Data([byte])) }
            XCTAssertEqual(deltas, ["你好🙂"]); XCTAssertEqual(try parser.finish(), "你好🙂")
        }
    }
    func testChatCompletionNeedsStopAndDone() throws {
        var parser = AssistantSSEParser(wire: .chatCompletions)
        _ = try parser.feed(chat())
        XCTAssertEqual(try parser.finish(), "hello")
        let variants = [
            try event(["choices": [["index": 0, "delta": ["content": "partial"], "finish_reason": NSNull()]]]),
            try event(["choices": [["index": 0, "delta": ["content": "partial"], "finish_reason": "length"]]]),
            try event(["choices": [["index": 0, "delta": ["tool_calls": []], "finish_reason": "tool_calls"]]]),
            "data: [DONE]\n\n"
        ]
        for value in variants {
            XCTAssertThrowsError(try { () -> String in
                var p = AssistantSSEParser(wire: .chatCompletions); _ = try p.feed(Data(value.utf8)); return try p.finish()
            }())
        }
        var missingDone = AssistantSSEParser(wire: .chatCompletions)
        let noDone = String(decoding: try chat(), as: UTF8.self).replacingOccurrences(of: "data: [DONE]\n\n", with: "")
        _ = try missingDone.feed(Data(noDone.utf8)); XCTAssertThrowsError(try missingDone.finish())
    }
    func testTruncatedFailedMismatchAndPostTerminalFailClosed() throws {
        let delta = try event(["type": "response.output_text.delta", "delta": "partial"])
        let failures = [delta, delta + "data: {\"type\":\"response.completed\"}",
                        delta + (try event(["type": "response.failed"])),
                        String(decoding: try responses(), as: UTF8.self) + delta,
                        delta + String(decoding: try responses(), as: UTF8.self)]
        for value in failures {
            XCTAssertThrowsError(try { () -> String in
                var parser = AssistantSSEParser(wire: .codex); _ = try parser.feed(Data(value.utf8)); return try parser.finish()
            }())
        }
    }
    func testSSELineFrameTotalAndOutputBounds() throws {
        var line = AssistantSSEParser(wire: .codex)
        XCTAssertThrowsError(try line.feed(Data(repeating: 65, count: 262145)))
        var total = AssistantSSEParser(wire: .codex)
        XCTAssertThrowsError(try total.feed(Data(repeating: 10, count: 1048577)))
        var output = AssistantSSEParser(wire: .codex)
        let bigDelta = try event(["type": "response.output_text.delta", "delta": String(repeating: "x", count: 196609)])
        XCTAssertThrowsError(try output.feed(Data(bigDelta.utf8)))
        var invalid = AssistantSSEParser(wire: .codex)
        XCTAssertThrowsError(try invalid.feed(Data([0xff, 10, 10])))
    }
    func testChatBodyIndependentOfTranslationAndNoToolAuthority() throws {
        for wire in [ImportedProtocol.codex, .responses, .chatCompletions] {
            let data = try AssistantRequest.body(provider: provider(wire), turns: [AssistantTurn(role: .user, text: "Explain a rainbow")])
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(object["store"] as? Bool, false); XCTAssertEqual(object["stream"] as? Bool, true)
            XCTAssertEqual(object["model"] as? String, "synthetic-model")
            XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("Translate the user text"))
            for forbidden in ["access_token", "refresh_token", "chat_history", "authkey", "private_key"] { XCTAssertNil(object[forbidden]) }
            if wire != .chatCompletions { XCTAssertEqual((object["tools"] as? [Any])?.count, 0) }
        }
        XCTAssertThrowsError(try AssistantRequest.make(provider: provider(.codex), turns: [AssistantTurn(role: .user, text: "hello")], confirmed: false)) { XCTAssertEqual($0 as? AssistantFailure, .consent) }
    }
    func testBoundedContextAndCredentialHeuristics() throws {
        for text in ["verification code 000000", "验证码 000000", "access_token: synthetic-only", "Bearer synthetic-only", "-----BEGIN PRIVATE KEY-----"] {
            XCTAssertThrowsError(try AssistantRequest.validate([AssistantTurn(role: .user, text: text)]))
            let selection = TranslationSelection(text: text, isSecretChat: false, isProtected: false, isEphemeral: false)
            XCTAssertThrowsError(try selection.validate())
        }
        XCTAssertThrowsError(try AssistantRequest.validate([AssistantTurn(role: .user, text: String(repeating: "x", count: 8193))]))
        XCTAssertThrowsError(try AssistantRequest.validate([AssistantTurn(role: .assistant, text: "not user")]))
        let tooMany = (0..<17).map { AssistantTurn(role: $0 % 2 == 0 ? .user : .assistant, text: "test") }
        XCTAssertThrowsError(try AssistantRequest.validate(tooMany))
        let hugeContext = [AssistantTurn(role: .user, text: "test"), AssistantTurn(role: .assistant, text: String(repeating: "a", count: 32768)), AssistantTurn(role: .user, text: "test")]
        XCTAssertThrowsError(try AssistantRequest.validate(hugeContext))
        try AssistantRequest.validate([AssistantTurn(role: .user, text: "ordinary question")])
    }
    func testOnlyTypedReadOnlyToolsAndSanitizedDiagnostics() {
        XCTAssertEqual(Set(AssistantReadTool.allCases.map(\.rawValue)), ["get_account_summary", "get_app_info", "get_safe_diagnostics"])
        let info = AssistantLocalInfo(accountSelected: true, premium: nil, version: "1.2.3", build: "19", systemMajor: 26)
        XCTAssertEqual(info.read(.getAccountSummary), ["account_selected": "true", "premium": "unknown", "source": "local_engine_projection", "chat_history": "not_read", "account_writes": "not_available"])
        XCTAssertEqual(info.read(.getAppInfo), ["version": "1.2.3", "build": "19", "system_major": "26", "assistant_tools": "local_readonly", "external_send": "explicit_per_request_consent", "diagnostics_storage": "memory_only"])
        XCTAssertEqual(AssistantReadTool.allCases.map(\.displayName), ["账号安全摘要", "应用与系统信息", "本机安全诊断摘要"])
        let snapshot = "synthetic-secret-never-send http=401\nhttp=200\nhttp=4019\nresponse_http=401"
        let fields = info.read(.getSafeDiagnostics, controlledSnapshot: snapshot)
        XCTAssertEqual(fields["http_401_lines"], "1"); XCTAssertEqual(fields["http_200_lines"], "1")
        XCTAssertFalse(fields.values.contains(where: { $0.contains("synthetic-secret") }))
        let unsafe = AssistantLocalInfo(accountSelected: true, premium: true, version: "synthetic-token-value", build: "../bad", systemMajor: -42)
        let sanitized = unsafe.read(.getAppInfo)
        XCTAssertEqual(sanitized["version"], "unknown"); XCTAssertEqual(sanitized["build"], "unknown"); XCTAssertEqual(sanitized["system_major"], "0")
        XCTAssertNil(AssistantReadTool(rawValue: "delete_messages")); XCTAssertNil(AssistantReadTool(rawValue: "apply_theme"))
    }
    func testExactServiceConsumesSyntheticChunksAndDoesNotReplay401() async throws {
        let recorder = AssistantUpdateRecorder()
        let service = AssistantChatService(transport: AssistantFixtureTransport(payload: try responses()))
        let result = try await service.consume(request: URLRequest(url: URL(string: "https://synthetic.invalid")!), wire: .codex) { text in await recorder.append(text) }
        XCTAssertEqual(result, "你好🙂")
        let last = await recorder.last(); XCTAssertEqual(last, result)
        let unauthorized = AssistantChatService(transport: AssistantFixtureTransport(payload: try responses(), status: 401))
        do {
            _ = try await unauthorized.consume(request: URLRequest(url: URL(string: "https://synthetic.invalid")!), wire: .codex) { _ in XCTFail("401 must not emit text") }
            XCTFail("401 must fail")
        } catch { XCTAssertEqual(error as? TranslationFailure, .unauthorized) }
    }
    func testCancellationTerminatesSyntheticStreamAndNeverCompletesPartialText() async throws {
        let started = expectation(description: "stream started")
        let ended = expectation(description: "stream cancelled")
        let delta = try event(["type": "response.output_text.delta", "delta": "partial"])
        let fixture = AssistantFixtureTransport(payload: Data(delta.utf8), holdOpen: true, started: { started.fulfill() }, terminated: { ended.fulfill() })
        let service = AssistantChatService(transport: fixture)
        let task = Task {
            try await service.consume(request: URLRequest(url: URL(string: "https://synthetic.invalid")!), wire: .codex) { _ in }
        }
        await fulfillment(of: [started], timeout: 3)
        task.cancel()
        do { _ = try await task.value; XCTFail("cancelled stream must not succeed") } catch { XCTAssertTrue(error is CancellationError) }
        await fulfillment(of: [ended], timeout: 3)
    }
    func testSensitiveSelectionsBlockedBeforeExternalTranslationTransport() async throws {
        final class NoSend: TranslationTransport {
            var sent = 0
            func send(_ request: URLRequest, maximumBytes: Int) async throws -> (Data, Int) { sent += 1; throw AssistantFailure.protocolViolation }
        }
        let transport = NoSend(); let client = CodexImportedClient(transport: transport)
        for selection in [
            TranslationSelection(text: "ordinary", isSecretChat: true, isProtected: false, isEphemeral: false),
            TranslationSelection(text: "ordinary", isSecretChat: false, isProtected: true, isEphemeral: false),
            TranslationSelection(text: "ordinary", isSecretChat: false, isProtected: false, isEphemeral: true),
            TranslationSelection(text: "ordinary", isSecretChat: false, isProtected: false, isEphemeral: false, isSensitiveServiceMessage: true),
            TranslationSelection(text: "验证码 000000", isSecretChat: false, isProtected: false, isEphemeral: false)
        ] {
            do { _ = try await client.translate(provider(.codex), selection: selection, target: "简体中文", confirmed: true); XCTFail("sensitive input must fail") }
            catch { XCTAssertEqual(error as? TranslationFailure, .blocked) }
        }
        XCTAssertEqual(transport.sent, 0)
    }
}
