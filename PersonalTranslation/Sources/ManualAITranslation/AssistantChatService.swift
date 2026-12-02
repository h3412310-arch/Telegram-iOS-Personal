import Foundation

actor AssistantChatService {
    static let shared = AssistantChatService()
    private let transport: AssistantStreamingTransport
    private var inFlight = false
    private let clock: @Sendable () -> TimeInterval
    init(transport: AssistantStreamingTransport = AssistantURLTransport(),
         clock: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.transport = transport
        self.clock = clock
    }

    func reply(provider: ImportedProvider, turns: [AssistantTurn], confirmed: Bool,
               update: @escaping @Sendable (String) async -> Void) async throws -> String {
        guard !inFlight else { throw AssistantFailure.busy }
        inFlight = true; defer { inFlight = false }
        try Task.checkCancellation()
        let request = try AssistantRequest.make(provider: provider, turns: turns, confirmed: confirmed)
        return try await consume(request: request, wire: provider.wire, update: update)
    }

    // Exact production consumer, also exercised with synthetic transport; no retries or fallbacks.
    func consume(request: URLRequest, wire: ImportedProtocol,
                 update: @escaping @Sendable (String) async -> Void) async throws -> String {
        try Task.checkCancellation()
        var parser = AssistantSSEParser(wire: wire)
        var receivedHeader = false
        var coalescer = MinisAssistantStreamCoalescer()
        for try await chunk in transport.stream(request) {
            try Task.checkCancellation()
            switch chunk {
            case let .response(status):
                guard !receivedHeader else { throw AssistantFailure.protocolViolation }
                try TranslationFailure.checkHTTP(status); receivedHeader = true
            case let .data(data):
                guard receivedHeader else { throw AssistantFailure.protocolViolation }
                let deltas = try parser.feed(data)
                if !deltas.isEmpty,
                   let snapshot = coalescer.offer(parser.text,
                       deltaContainsNewline: deltas.contains(where: { $0.contains("\n") }), now: clock()) {
                    await update(snapshot)
                }
            }
        }
        try Task.checkCancellation()
        guard receivedHeader else { throw AssistantFailure.incomplete }
        let result = try parser.finish()
        try Task.checkCancellation()
        if let final = coalescer.finish(validatedText: result) { await update(final) }
        return result
    }

    nonisolated static func safeFailure(_ error: Error) -> String {
        switch error {
        case is CancellationError: return "已停止；部分内容未加入后续上下文。"
        case let failure as CodexAuthorizationFailure: return failure.guidance
        case TranslationFailure.unauthorized: return "HTTP 401：授权请求被拒绝；未自动刷新、重放或切换供应商。请到“AI助手 → 授权”核对原供应商；Codex 可明确确认手动刷新一次，或重新登录后导入最新授权。仅凭此状态无法确定原因。"
        case TranslationFailure.credentialExpired: return "本机记录的访问授权已过期或即将到期，未发送请求。请到“AI助手 → 授权”选中原供应商，明确确认手动刷新一次，或重新导入最新授权。"
        case TranslationFailure.forbidden: return "HTTP 403：权限或资格不足。"
        case TranslationFailure.rateLimited: return "HTTP 429：频率或额度受限；未自动重试。"
        case TranslationFailure.missingKey: return "缺少本机凭据。"
        case AssistantFailure.input: return "输入为空、过长或含疑似凭据；未发送。不要粘贴验证码、令牌或私钥。"
        case AssistantFailure.contextLimit: return "上下文超出上限（最多16条、32 KiB）；请清空对话后重试。"
        case AssistantFailure.consent: return "尚未同意本次外发范围。"
        case AssistantFailure.busy: return "另一条助手请求尚未结束。"
        default: return "请求失败或流未完整结束；部分内容未加入后续上下文。未自动重试或收费兜底。"
        }
    }
}
