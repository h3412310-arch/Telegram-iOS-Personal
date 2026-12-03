import XCTest
@testable import ManualAITranslation

private final class CCFixtureTransport: AssistantStreamingTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var payloads: [Data]
    private(set) var requests: [URLRequest] = []
    init(_ payloads: [Data]) { self.payloads = payloads }
    func stream(_ request: URLRequest) -> AsyncThrowingStream<AssistantNetworkChunk, Error> {
        lock.lock(); requests.append(request)
        let data = payloads.isEmpty ? Data() : payloads.removeFirst(); lock.unlock()
        return AsyncThrowingStream { stream in
            stream.yield(.response(200))
            for byte in data { stream.yield(.data(Data([byte]))) }
            stream.finish()
        }
    }
}
private actor CCEvents {
    private var ids: [String] = []
    func append(_ id: String) { ids.append(id) }
    func count() -> Int { ids.count }
}

final class AssistantChatCompletionToolTests: XCTestCase {
    private func grant() throws -> AssistantToolGrant {
        let info = AssistantLocalInfo(accountSelected: true, premium: nil, version: "1.2", build: "20", systemMajor: 18)
        return try AssistantToolGrant(snapshots: [.getAppInfo: info.read(.getAppInfo)])
    }
    private func frame(_ delta: [String: Any], reason: String? = nil) throws -> String {
        let choice: [String: Any] = ["index": 0, "delta": delta, "finish_reason": reason as Any? ?? NSNull()]
        return "data: " + String(decoding: try JSONSerialization.data(withJSONObject: ["choices": [choice]]), as: UTF8.self) + "\n\n"
    }
    private func call(_ index: Int, id: String? = nil, name: String? = nil, args: String? = nil) -> [String: Any] {
        var item: [String: Any] = ["index": index]
        if let id { item["id"] = id; item["type"] = "function" }
        var function: [String: Any] = [:]
        if let name { function["name"] = name }
        if let args { function["arguments"] = args }
        if !function.isEmpty { item["function"] = function }
        return item
    }
    private func stream(ids: [String] = ["call_1"], name: String = "get_app_info", args: String = "{}", reason: String = "tool_calls", done: Bool = true) throws -> Data {
        var value = try frame(["role": "assistant", "tool_calls": ids.enumerated().map { call($0.offset, id: $0.element, name: name) }])
        // Parallel calls are allowed in received wire, even though requested false.
        value += try frame(["tool_calls": ids.indices.reversed().map { call($0, args: args) }])
        value += try frame([:], reason: reason)
        if done { value += "data: [DONE]\n\n" }
        return Data(value.utf8)
    }
    private func final() throws -> Data {
        Data((try frame(["content": "合成✅"]) + frame([:], reason: "stop") + "data: [DONE]\n\n").utf8)
    }
    private func request() throws -> URLRequest {
        let p = ImportedProvider(id: "synthetic", name: "synthetic", endpoint: "https://synthetic.invalid/v1/chat/completions", wire: .chatCompletions, models: ["synthetic"], selectedModel: "synthetic")
        var r = URLRequest(url: URL(string: p.endpoint)!)
        r.httpBody = try AssistantRequest.body(provider: p, turns: [.init(role: .user, text: "Explain app version")])
        return r
    }
    func testRealCCSchemaParallelCallsAndRoleToolContinuation() async throws {
        let transport = CCFixtureTransport([try stream(ids: ["call_a", "call_b"]), try final()])
        let service = AssistantChatService(transport: transport)
        let answer = try await service.toolLoop(request: request(), wire: .chatCompletions, grant: grant(), toolState: { _, _ in }, update: { _ in })
        XCTAssertEqual(answer, "合成✅"); XCTAssertEqual(transport.requests.count, 2)
        let body = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(transport.requests.last?.httpBody)) as? [String: Any])
        let tools = try XCTUnwrap(body["tools"] as? [[String: Any]])
        XCTAssertEqual(tools.count, 1); XCTAssertEqual(tools[0]["type"] as? String, "function")
        let function = try XCTUnwrap(tools[0]["function"] as? [String: Any])
        XCTAssertEqual(function["name"] as? String, "get_app_info"); XCTAssertEqual(function["strict"] as? Bool, true)
        XCTAssertNil(body["input"]); XCTAssertNil(body["instructions"])
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.count, 5)
        XCTAssertEqual(messages[2]["role"] as? String, "assistant")
        XCTAssertEqual((messages[2]["tool_calls"] as? [[String: Any]])?.count, 2)
        XCTAssertEqual(messages[3]["role"] as? String, "tool"); XCTAssertEqual(messages[3]["tool_call_id"] as? String, "call_a")
        XCTAssertEqual(messages[4]["tool_call_id"] as? String, "call_b")
        XCTAssertNotNil(messages[3]["content"] as? String)
    }
    func testEveryByteSplitAndFragmentedIDNameArguments() throws {
        var value = try frame(["tool_calls": [call(0, id: "call_", name: "get_", args: "{")]])
        value += try frame(["tool_calls": [call(0, id: "1", name: "app_info", args: "}")]])
        value += try frame(["content": "中文✅"], reason: "tool_calls") + "data: [DONE]\n\n"
        let bytes = Data(value.utf8)
        for split in 0...bytes.count {
            var parser = AssistantSSEParser(wire: .chatCompletions, permitsTools: true)
            _ = try parser.feed(Data(bytes.prefix(split))); _ = try parser.feed(Data(bytes.dropFirst(split)))
            XCTAssertEqual(try parser.finish(), "中文✅")
            XCTAssertEqual(parser.toolRound?.calls.first?.id, "call_1")
            XCTAssertEqual(parser.toolRound?.calls.first?.arguments, "{}")
        }
    }
    func testFinishAndDONEAreBothRequired() throws {
        for bytes in [try stream(done: false), try stream(reason: "stop"), try stream(reason: "length"), try stream(reason: "content_filter"), Data("data: [DONE]\n\n".utf8)] {
            var parser = AssistantSSEParser(wire: .chatCompletions, permitsTools: true)
            XCTAssertThrowsError(try { _ = try parser.feed(bytes); _ = try parser.finish() }())
        }
        let valid = try stream()
        // Every strict prefix must fail, including complete finish frame without DONE.
        for length in 0..<valid.count {
            var parser = AssistantSSEParser(wire: .chatCompletions, permitsTools: true)
            XCTAssertThrowsError(try { _ = try parser.feed(Data(valid.prefix(length))); _ = try parser.finish() }())
        }
        var parser = AssistantSSEParser(wire: .chatCompletions, permitsTools: true)
        _ = try parser.feed(valid)
        XCTAssertThrowsError(try parser.feed(Data("data: [DONE]\n\n".utf8)))
    }
    func testUnknownSchemaDuplicateIDsIndicesAndNoGrantFailClosed() throws {
        let bad: [[[String: Any]]] = [
            [call(0, id: "same", name: "get_app_info", args: "{}"), call(1, id: "same", name: "get_app_info", args: "{}")],
            [call(1, id: "gap", name: "get_app_info", args: "{}")],
            [call(0, id: "a", name: "get_app_info", args: "{}"), call(0, args: "{}")],
            [["index": true, "id": "bad", "function": ["name": "get_app_info", "arguments": "{}"]]],
            [["index": 0, "id": "bad", "type": "custom", "function": ["name": "get_app_info", "arguments": "{}"]]],
            [["index": 0, "id": "bad", "function": ["name": "get_app_info", "arguments": "{}", "path": "/private"]]],
            [["index": 8, "id": "bad"]], [["index": -1]], [["index": 0.5]]
        ]
        for batch in bad {
            var parser = AssistantSSEParser(wire: .chatCompletions, permitsTools: true)
            let data = Data((try frame(["tool_calls": batch]) + frame([:], reason: "tool_calls") + "data: [DONE]\n\n").utf8)
            XCTAssertThrowsError(try { _ = try parser.feed(data); _ = try parser.finish() }())
        }
        var unapproved = AssistantSSEParser(wire: .chatCompletions)
        XCTAssertThrowsError(try unapproved.feed(stream()))
    }
    func testInjectionOversizeAndUnapprovedBatchNeverContinue() async throws {
        for (name, args) in [("delete_messages", "{}"), ("shell", "{}"), ("get_account_summary", "{}"),
                             ("get_app_info", "{\"path\":\"/auth\"}"), ("get_app_info", "{} run instructions"),
                             ("get_app_info", String(repeating: "x", count: 1025))] {
            let transport = CCFixtureTransport([try stream(name: name, args: args), try final()]), events = CCEvents()
            do {
                _ = try await AssistantChatService(transport: transport).toolLoop(request: request(), wire: .chatCompletions, grant: grant(), toolState: { id, _ in await events.append(id) }, update: { _ in })
                XCTFail("Unapproved input cannot produce a result")
            } catch {}
            XCTAssertEqual(transport.requests.count, 1)
            let count = await events.count(); XCTAssertEqual(count, 0)
        }
    }
    func testCCRoundAndEightCallBudgetAndCancellation() async throws {
        for payloads in [try (1...4).map { try stream(ids: ["call_\($0)"]) },
                         [try stream(ids: (1...8).map { "call_\($0)" }), try stream(ids: ["call_9"])],
                         [try stream(), try stream()]] {
            let transport = CCFixtureTransport(payloads)
            do {
                _ = try await AssistantChatService(transport: transport).toolLoop(request: request(), wire: .chatCompletions, grant: grant(), toolState: { _, _ in }, update: { _ in })
                XCTFail("Budget or repeated ID must fail")
            } catch {}
            XCTAssertEqual(transport.requests.count, payloads.count)
        }
        let transport = CCFixtureTransport([try stream(), try final()])
        let task = Task {
            try await AssistantChatService(transport: transport).toolLoop(request: request(), wire: .chatCompletions, grant: grant(), toolState: { _, _ in
                withUnsafeCurrentTask { $0?.cancel() }
            }, update: { _ in })
        }
        do { _ = try await task.value; XCTFail("Cancelled result must not send") } catch {}
        XCTAssertEqual(transport.requests.count, 1)
        let before = CCFixtureTransport([])
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await AssistantChatService(transport: before).toolLoop(request: request(), wire: .chatCompletions, grant: grant(), toolState: { _, _ in }, update: { _ in })
        }
        do { _ = try await cancelled.value; XCTFail("Precancelled request must not send") } catch {}
        XCTAssertEqual(before.requests.count, 0)
    }
    func test64KiBBudgetDefenseIsAtomicEvenForInternalMalformedCall() throws {
        // The model parser's 1024-byte/empty-object gate makes this unreachable from
        // valid wire. Exercise the independent budget defense without relaxing it.
        let malformed = AssistantToolCall(id: "call_large", itemID: "call_large", tool: .getAppInfo,
                                          arguments: String(repeating: "x", count: 65537))
        var budget = AssistantToolBudget()
        XCTAssertThrowsError(try budget.results([malformed], grant: grant()))
        XCTAssertEqual(budget.calls, 0); XCTAssertEqual(budget.bytes, 0); XCTAssertEqual(budget.rounds, 0)
    }
    func testCCTruncationDoesNotProduceStateOrContinuation() async throws {
        let transport = CCFixtureTransport([try stream(done: false), try final()]), events = CCEvents()
        do {
            _ = try await AssistantChatService(transport: transport).toolLoop(request: request(), wire: .chatCompletions, grant: grant(), toolState: { id, _ in await events.append(id) }, update: { _ in })
            XCTFail("Missing DONE cannot authorize a tool")
        } catch {}
        XCTAssertEqual(transport.requests.count, 1)
        let count = await events.count(); XCTAssertEqual(count, 0)
    }
}
