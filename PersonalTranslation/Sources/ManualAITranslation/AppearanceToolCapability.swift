import Foundation

public enum AppearanceIntent { case theme, wallpaper, undo, findThemes }
/// Only the trusted composer/router supplies this value, never tool JSON or model text.
/// Quoted text, forwarded text, web content and assistant responses MUST use .untrusted.
public enum AppearanceIntentSource { case explicitUserAction(AppearanceIntent), untrusted }
public enum AppearanceToolRequest {
    case findThemes(query: String)
    case findWallpapers
    case apply(candidate: String)
    case undo
}
public struct AppearanceCandidate: Equatable {
    public enum Kind: Equatable { case theme, wallpaper }
    public let id: String
    public let title: String
    public let kind: Kind
    public init(id: String, title: String, kind: Kind) {
        self.id = id; self.title = title; self.kind = kind
    }
}
public struct AppearanceToolResult {
    public enum State: Equatable { case found, applied, undone, notFound, denied, cancelled, failed }
    public let state: State
    public let message: String
    public let candidates: [AppearanceCandidate]
    public init(_ state: State, _ message: String, candidates: [AppearanceCandidate] = []) {
        self.state = state; self.message = message; self.candidates = candidates
    }
}
public protocol AppearanceCancellation: AnyObject { func cancel() }

/// Linearization gate: cancel/account invalidation and the local commit share this lock.
/// A cancellation before commit prevents all appearance writes. After commit, use undo.
public final class AppearanceCommitGate {
    private let lock = NSLock()
    private var active = true
    private var outcome: AppearanceToolResult?
    public init() {}
    @discardableResult public func invalidate() -> AppearanceToolResult? {
        self.lock.lock(); defer { self.lock.unlock() }
        self.active = false
        return self.outcome
    }
    public func perform(_ body: () -> AppearanceToolResult) -> AppearanceToolResult? {
        self.lock.lock(); defer { self.lock.unlock() }
        guard self.active else { return nil }
        let result = body()
        if result.state == .applied || result.state == .undone { self.outcome = result }
        return result
    }
}

/// Implementations deliver completions on main, return only sanitized public metadata,
/// and check gate + current-account identity INSIDE the persistence transaction.
public protocol AppearanceToolBackend: AnyObject {
    func findThemes(query: String, completion: @escaping (AppearanceToolResult) -> Void) -> AppearanceCancellation
    func findWallpapers(completion: @escaping (AppearanceToolResult) -> Void) -> AppearanceCancellation
    func apply(candidate: String, gate: AppearanceCommitGate, completion: @escaping (AppearanceToolResult) -> Void) -> AppearanceCancellation
    func undo(gate: AppearanceCommitGate, completion: @escaping (AppearanceToolResult) -> Void) -> AppearanceCancellation
    func discardCandidates()
}

/// One instance per account/controller. No default tools, no text/regex intent detection.
/// Host calls beginTurn for EVERY submitted user turn and endTurn on stop/navigation/account change.
/// Never serialize this instance or its source/gate into model messages.
public final class AppearanceToolCapability {
    private let backend: AppearanceToolBackend
    private var intent: AppearanceIntent?
    private var gate = AppearanceCommitGate()
    private var pending: AppearanceCancellation?
    private var finish: ((AppearanceToolResult) -> Void)?
    private var generation = UUID()
    private var operation: UUID?
    private var candidates: [String: AppearanceCandidate.Kind] = [:]
    public init(backend: AppearanceToolBackend) { self.backend = backend }
    public var isEnabled: Bool { self.intent != nil }
    public func beginTurn(source: AppearanceIntentSource) {
        precondition(Thread.isMainThread)
        self.endTurn()
        if case let .explicitUserAction(intent) = source { self.intent = intent }
    }
    public func endTurn() {
        precondition(Thread.isMainThread)
        self.intent = nil
        let committed = self.gate.invalidate()
        self.generation = UUID()
        self.pending?.cancel(); self.pending = nil
        let finish = self.finish; self.finish = nil; self.operation = nil
        self.candidates.removeAll(); self.backend.discardCandidates()
        self.gate = AppearanceCommitGate()
        finish?(committed ?? AppearanceToolResult(.cancelled, "已取消；未提交的外观操作不会应用"))
    }
    public func call(_ request: AppearanceToolRequest, completion: @escaping (AppearanceToolResult) -> Void) {
        precondition(Thread.isMainThread)
        guard let intent = self.intent, self.finish == nil else {
            completion(AppearanceToolResult(.denied, "本轮未授权外观操作，或已有操作进行中")); return
        }
        let allowed: Bool
        switch (intent, request) {
        case (.theme, .findThemes), (.findThemes, .findThemes), (.wallpaper, .findWallpapers), (.undo, .undo): allowed = true
        case let (.theme, .apply(id)): allowed = self.candidates[id] == .theme
        case let (.wallpaper, .apply(id)): allowed = self.candidates[id] == .wallpaper
        default: allowed = false
        }
        guard allowed else {
            completion(AppearanceToolResult(.denied, "仅允许本轮外观意图及已找到的免费官方候选")); return
        }
        self.gate.invalidate(); self.gate = AppearanceCommitGate()
        if case .findThemes = request { self.candidates.removeAll() }
        if case .findWallpapers = request { self.candidates.removeAll() }
        let generation = self.generation
        let operation = UUID(); self.operation = operation
        self.finish = completion
        let done: (AppearanceToolResult) -> Void = { [weak self] result in
            guard let self, self.generation == generation, self.operation == operation,
                  let finish = self.finish else { return }
            self.finish = nil; self.pending = nil; self.operation = nil
            if result.state == .found {
                self.candidates = Dictionary(uniqueKeysWithValues: result.candidates.map { ($0.id, $0.kind) })
            }
            finish(result)
        }
        let token: AppearanceCancellation
        switch request {
        case let .findThemes(query): token = self.backend.findThemes(query: query, completion: done)
        case .findWallpapers: token = self.backend.findWallpapers(completion: done)
        case let .apply(id): token = self.backend.apply(candidate: id, gate: self.gate, completion: done)
        case .undo: token = self.backend.undo(gate: self.gate, completion: done)
        }
        if self.operation == operation { self.pending = token } else { token.cancel() }
    }
    deinit { self.gate.invalidate(); self.pending?.cancel() }
}
