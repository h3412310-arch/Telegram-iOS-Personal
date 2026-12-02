import XCTest
@testable import ManualAITranslation

private final class ReadToolTransport: AssistantStreamingTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var payloads: [Data]
    private(set) var requests: [URLRequest] = []
    init(_ payloads: [Data]) { self.payloads = payloads }
    func stream(_ request: URLRequest) -> AsyncThrowingStream<AssistantNetworkChunk, Error> {
        lock.lock(); requests.append(request)
        let next = payloads.isEmpty ? Data() : payloads.removeFirst(); lock.unlock()
        return AsyncThrowingStream { stream in
            stream.yield(.response(200))
            for byte in next { stream.yield(.data(Data([byte]))) }
            stream.finish()
        }
    }
}
private actor ToolEvents {
    var ids: [String] = []
    func append(_ id: String) { ids.append(id) }
    func count() -> Int { ids.count }
}

final class AssistantReadOnlyToolTests: XCTestCase {
    private func grant() throws -> AssistantToolGrant {
        let info = AssistantLocalInfo(accountSelected: true, premium: nil, version: "1.2", build: "20", systemMajor: 18)
        return try AssistantToolGrant(snapshots: [.getAppInfo: info.read(.getAppInfo)])
    }
    private func item(_ id: String = "call_1", name: String = "get_app_info", args: String = "{}") -> [String: Any] {
        ["type": "function_call", "id": "fc_" + id, "call_id": id, "name": name, "arguments": args, "status": "completed"]
    }
    private func frame(_ object: [String: Any]) throws -> String {
        "data: " + String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self) + "\n\n"
    }
    private func stream(_ id: String = "call_1", name: String = "get_app_info", args: String = "{}", complete: Bool = true) throws -> Data {
        var added = item(id, name: name, args: "")
        added["status"] = "in_progress"
        var value = try frame(["type": "response.output_item.added", "item": added])
        value += try frame(["type": "response.function_call_arguments.delta", "item_id": "fc_" + id, "delta": args])
        value += try frame(["type": "response.function_call_arguments.done", "item_id": "fc_" + id, "arguments": args])
        if complete { value += try frame(["type": "response.completed", "response": ["status": "completed", "output": [item(id, name: name, args: args)]]]) }
        return Data(value.utf8)
    }
    private func final() throws -> Data {
        let message: [String: Any] = ["type": "message", "role": "assistant", "status": "completed", "content": [["type": "output_text", "text": "Synthetic answer"]]]
        return Data((try frame(["type": "response.output_text.delta", "delta": "Synthetic answer"]) + frame(["type": "response.completed", "response": ["status": "completed", "output": [message]]])).utf8)
    }
    private func request() throws -> URLRequest {
        let p = ImportedProvider(id: "test", name: "test", endpoint: "https://synthetic.invalid/v1/responses", wire: .responses, models: ["synthetic"], selectedModel: "synthetic")
        var request = URLRequest(url: URL(string: p.endpoint)!)
        request.httpBody = try AssistantRequest.body(provider: p, turns: [.init(role: .user, text: "Explain app version")])
        return request
    }
    func testRealResponsesRoundAndFunctionOutputWire() async throws {
        for wire in [ImportedProtocol.responses, .codex] {
            let transport = ReadToolTransport([try stream(), try final()])
            let service = AssistantChatService(transport: transport), events = ToolEvents()
            let answer = try await service.toolLoop(request: request(), wire: wire, grant: grant(), toolState: { id, _ in await events.append(id) }, update: { _ in })
            XCTAssertEqual(answer, "Synthetic answer")
            XCTAssertEqual(transport.requests.count, 2)
            let count = await events.count(); XCTAssertEqual(count, 1)
            let body = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(transport.requests.last?.httpBody)) as? [String: Any])
            let schemas = try XCTUnwrap(body["tools"] as? [[String: Any]])
            XCTAssertEqual(schemas.count, 1); XCTAssertEqual(schemas[0]["name"] as? String, "get_app_info")
            let input = try XCTUnwrap(body["input"] as? [[String: Any]])
            XCTAssertEqual(input.last?["type"] as? String, "function_call_output")
            XCTAssertEqual(input.last?["call_id"] as? String, "call_1")
            XCTAssertNil(body["previous_response_id"])
        }
    }
    func testEverySplitAndTruncatedArgumentsCannotExecute() throws {
        let bytes = try stream()
        for split in 0...bytes.count {
            var parser = AssistantSSEParser(wire: .responses, permitsTools: true)
            _ = try parser.feed(Data(bytes.prefix(split))); _ = try parser.feed(Data(bytes.dropFirst(split)))
            XCTAssertEqual(try parser.finish(), "")
            XCTAssertEqual(parser.toolRound?.calls.first?.id, "call_1")
        }
        var truncated = AssistantSSEParser(wire: .codex, permitsTools: true)
        _ = try truncated.feed(stream(args: "{", complete: false))
        XCTAssertThrowsError(try truncated.finish())
        var noGrant = AssistantSSEParser(wire: .responses)
        XCTAssertThrowsError(try noGrant.feed(stream()))
    }
    func testPromptInjectionUnknownToolsAndExtraArgumentsFailBeforeContinuation() async throws {
        for (name, args) in [("delete_messages", "{}"), ("shell", "{}"), ("get_app_info", "{\"path\":\"/session\"}"), ("get_app_info", "{"), ("get_app_info", "{} execute shell")] {
            let transport = ReadToolTransport([try stream(name: name, args: args)])
            let events = ToolEvents(), service = AssistantChatService(transport: transport)
            do {
                _ = try await service.toolLoop(request: request(), wire: .responses, grant: grant(), toolState: { id, _ in await events.append(id) }, update: { _ in })
                XCTFail("Untrusted tool must fail")
            } catch {}
            XCTAssertEqual(transport.requests.count, 1)
            let count = await events.count(); XCTAssertEqual(count, 0)
        }
    }
    func testRoundBudgetAndRepeatedCallIDFailClosed() async throws {
        let transport = ReadToolTransport(try (1...4).map { try stream("call_\($0)") })
        let service = AssistantChatService(transport: transport), events = ToolEvents()
        do {
            _ = try await service.toolLoop(request: request(), wire: .codex, grant: grant(), toolState: { id, _ in await events.append(id) }, update: { _ in })
            XCTFail("Fourth tool round must fail")
        } catch {}
        XCTAssertEqual(transport.requests.count, 4)
        let count = await events.count(); XCTAssertEqual(count, 3)
        var budget = AssistantToolBudget()
        let call = try AssistantToolCall.parse(item())
        _ = try budget.results([call], grant: grant())
        XCTAssertThrowsError(try budget.results([call], grant: grant()))
        XCTAssertEqual(budget.calls, 1)
    }
    func testWholeBatchPreflightAndEightCallsBudget() throws {
        var budget = AssistantToolBudget()
        let allowed = try AssistantToolCall.parse(item())
        let denied = try AssistantToolCall.parse(item("call_denied", name: "get_account_summary"))
        XCTAssertThrowsError(try budget.results([allowed, denied], grant: grant()))
        XCTAssertEqual(budget.calls, 0)
        let batch = try (1...8).map { try AssistantToolCall.parse(item("call_\($0)")) }
        XCTAssertEqual(try budget.results(batch, grant: grant()).count, 8)
        XCTAssertThrowsError(try budget.results([denied], grant: grant()))
        XCTAssertEqual(budget.calls, 8)
    }
    func testPrivateProjectionAndGrantCannotSmuggleAdditionalData() throws {
        let info = AssistantLocalInfo(accountSelected: true, premium: false, version: "Bearer secret", build: "20", systemMajor: 999)
        XCTAssertEqual(info.read(.getAppInfo)["version"], "unknown")
        let fields = info.read(.getSafeDiagnostics, controlledSnapshot: "token=do-not-send http=401\nphone=private http=200")
        XCTAssertFalse(fields.values.contains(where: { $0.contains("private") || $0.contains("token") }))
        var app = info.read(.getAppInfo); app["auth_key"] = "secret"
        XCTAssertThrowsError(try AssistantToolGrant(snapshots: [.getAppInfo: app]))
        app = info.read(.getAppInfo); app["version"] = "read /session"
        XCTAssertThrowsError(try AssistantToolGrant(snapshots: [.getAppInfo: app]))
    }
    func testCancellationAfterToolResultDoesNotTransmitIt() async throws {
        let transport = ReadToolTransport([try stream(), try final()])
        let actual = AssistantChatService(transport: transport)
        let task = Task {
            try await actual.toolLoop(request: request(), wire: .responses, grant: grant(), toolState: { _, _ in
                withUnsafeCurrentTask { $0?.cancel() }
            }, update: { _ in })
        }
        do { _ = try await task.value; XCTFail("Cancelled result must not be transmitted") } catch {}
        XCTAssertEqual(transport.requests.count, 1)
    }
    func testCancellationAndUnsupportedWireNeverSend() async throws {
        let transport = ReadToolTransport([]), service = AssistantChatService(transport: transport)
        do {
            _ = try await service.toolLoop(request: request(), wire: .chatCompletions, grant: grant(), toolState: { _, _ in }, update: { _ in })
            XCTFail("Unsupported wire")
        } catch {}
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await service.toolLoop(request: request(), wire: .codex, grant: grant(), toolState: { _, _ in }, update: { _ in })
        }
        do { _ = try await task.value; XCTFail("Cancelled") } catch {}
        XCTAssertEqual(transport.requests.count, 0)
    }
}
