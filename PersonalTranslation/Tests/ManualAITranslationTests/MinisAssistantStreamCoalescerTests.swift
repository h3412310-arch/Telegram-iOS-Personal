import XCTest
@testable import ManualAITranslation

private struct MinisSyntheticTransport: AssistantStreamingTransport {
    let chunks: [AssistantNetworkChunk]
    func stream(_ request: URLRequest) -> AsyncThrowingStream<AssistantNetworkChunk, Error> {
        AsyncThrowingStream { continuation in
            for chunk in chunks { continuation.yield(chunk) }
            continuation.finish()
        }
    }
}
private actor MinisSnapshotRecorder {
    private var texts: [String] = []
    func append(_ text: String) { texts.append(text) }
    func all() -> [String] { texts }
}

private final class MinisSteppedClock: @unchecked Sendable {
    private let lock = NSLock()
    private var tick = 0
    func next() -> TimeInterval {
        lock.lock(); defer { lock.unlock() }
        defer { tick += 1 }
        return Double(tick) * 0.0625
    }
}

final class MinisAssistantStreamCoalescerTests: XCTestCase {
    func testExactUpstreamTiersAndBoundaryValues() {
        let cases: [(Int, Double)] = [(0, 0.2), (499, 0.2), (500, 0.3), (1999, 0.3),
            (2000, 0.5), (31999, 0.5), (32000, 1), (63999, 1), (64000, 1.5),
            (127999, 1.5), (128000, 2)]
        for (length, interval) in cases {
            XCTAssertEqual(MinisAssistantStreamCoalescer.interval(forLength: length), interval)
        }
    }
    func testCoalescesButAlwaysFlushesValidatedTailOnce() {
        var gate = MinisAssistantStreamCoalescer()
        XCTAssertEqual(gate.offer("a", deltaContainsNewline: false, now: 0), "a")
        XCTAssertNil(gate.offer("ab", deltaContainsNewline: false, now: 0.05))
        XCTAssertEqual(gate.offer("abc", deltaContainsNewline: false, now: 0.2), "abc")
        XCTAssertNil(gate.offer("abcdef", deltaContainsNewline: false, now: 0.21))
        XCTAssertEqual(gate.finish(validatedText: "abcdef"), "abcdef")
        XCTAssertNil(gate.finish(validatedText: "abcdef"))
        XCTAssertNil(gate.offer("late", deltaContainsNewline: true, now: 100))
    }
    func testNewlineShortcutCannotOverrunLongTableThrottle() {
        var short = MinisAssistantStreamCoalescer()
        _ = short.offer("x", deltaContainsNewline: false, now: 0)
        XCTAssertNil(short.offer(String(repeating: "x", count: 50), deltaContainsNewline: true, now: 0.01))
        XCTAssertNotNil(short.offer(String(repeating: "x", count: 51), deltaContainsNewline: true, now: 0.01))
        var long = MinisAssistantStreamCoalescer()
        _ = long.offer(String(repeating: "x", count: 4999), deltaContainsNewline: false, now: 0)
        XCTAssertNil(long.offer(String(repeating: "x", count: 5050), deltaContainsNewline: true, now: 0.01))
        XCTAssertNotNil(long.offer(String(repeating: "x", count: 5050), deltaContainsNewline: true, now: 0.5))
    }
    func testUnicodeUsesSwiftCharactersAndEmptySnapshotsAreIgnored() {
        var gate = MinisAssistantStreamCoalescer()
        XCTAssertNil(gate.offer("", deltaContainsNewline: false, now: 0))
        let text = String(repeating: "👨‍👩‍👧‍👦", count: 499)
        XCTAssertEqual(text.count, 499)
        XCTAssertNotNil(gate.offer(text, deltaContainsNewline: false, now: 0))
        XCTAssertNil(gate.offer(text, deltaContainsNewline: true, now: 10))
    }
    private func event(_ object: [String: Any]) throws -> AssistantNetworkChunk {
        let json = try JSONSerialization.data(withJSONObject: object)
        return .data(Data(("data: " + String(decoding: json, as: UTF8.self) + "\n\n").utf8))
    }
    func testProductionConsumeCallsGateAndFinalFlushWithoutClockAdvance() async throws {
        var chunks: [AssistantNetworkChunk] = [.response(200)]
        for _ in 0..<100 {
            chunks.append(try event(["choices": [["index": 0, "delta": ["content": "x"], "finish_reason": NSNull()]]]))
        }
        chunks.append(try event(["choices": [["index": 0, "delta": [:], "finish_reason": "stop"]]]))
        chunks.append(.data(Data("data: [DONE]\n\n".utf8)))
        let recorder = MinisSnapshotRecorder()
        let service = AssistantChatService(transport: MinisSyntheticTransport(chunks: chunks), clock: { 0 })
        let result = try await service.consume(request: URLRequest(url: URL(string: "https://synthetic.invalid")!), wire: .chatCompletions) {
            await recorder.append($0)
        }
        let snapshots = await recorder.all()
        XCTAssertEqual(result, String(repeating: "x", count: 100))
        XCTAssertEqual(snapshots, ["x", result]) // 100 deltas -> 1 incremental + lossless final.
        // Same exact consumer at 62.5ms/delta: old 50ms gate would publish all
        // 100 increments plus final; Minis' 200ms short-text tier publishes 25+1.
        let steppedClock = MinisSteppedClock()
        let steppedRecorder = MinisSnapshotRecorder()
        let paced = AssistantChatService(transport: MinisSyntheticTransport(chunks: chunks), clock: { steppedClock.next() })
        let pacedResult = try await paced.consume(request: URLRequest(url: URL(string: "https://synthetic.invalid")!), wire: .chatCompletions) {
            await steppedRecorder.append($0)
        }
        let pacedSnapshots = await steppedRecorder.all()
        XCTAssertEqual(pacedResult, result)
        XCTAssertEqual(pacedSnapshots.count, 26)
        XCTAssertEqual(pacedSnapshots.last, result)
    }
    func testCancellationDuringIncrementalCallbackNeverFlushesFinal() async throws {
        let delta = try event(["choices": [["index": 0, "delta": ["content": "partial"], "finish_reason": NSNull()]]])
        let stop = try event(["choices": [["index": 0, "delta": [:], "finish_reason": "stop"]]])
        let recorder = MinisSnapshotRecorder()
        let service = AssistantChatService(transport: MinisSyntheticTransport(chunks: [.response(200), delta, stop, .data(Data("data: [DONE]\n\n".utf8))]), clock: { 0 })
        let task = Task {
            try await service.consume(request: URLRequest(url: URL(string: "https://synthetic.invalid")!), wire: .chatCompletions) {
                await recorder.append($0)
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        do { _ = try await task.value; XCTFail("cancelled consumer must fail") }
        catch { XCTAssertEqual(error is CancellationError, true) }
        let snapshots = await recorder.all()
        XCTAssertEqual(snapshots, ["partial"])
    }
    func testIncompleteAnd401NeverPublishValidatedFinal() async throws {
        for status in [200, 401] {
            let partial = try event(["choices": [["index": 0, "delta": ["content": "partial"], "finish_reason": NSNull()]]])
            let recorder = MinisSnapshotRecorder()
            let service = AssistantChatService(transport: MinisSyntheticTransport(chunks: [.response(status), partial]), clock: { 0 })
            do {
                _ = try await service.consume(request: URLRequest(url: URL(string: "https://synthetic.invalid")!), wire: .chatCompletions) { await recorder.append($0) }
                XCTFail("must fail closed")
            } catch {
                XCTAssertEqual(error as? AssistantFailure, status == 200 ? .incomplete : nil)
                if status == 401 { XCTAssertEqual(error as? TranslationFailure, .unauthorized) }
            }
            let snapshots = await recorder.all()
            XCTAssertEqual(snapshots, status == 200 ? ["partial"] : [])
        }
    }
}
