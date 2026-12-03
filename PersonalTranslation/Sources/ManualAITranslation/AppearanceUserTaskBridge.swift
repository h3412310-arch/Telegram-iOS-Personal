import Foundation

/// Parsed ONLY from the current composer submission, never model/tool/quoted text.
/// Deliberately exact command grammar: ambiguous natural language is not authorization.
public enum AppearanceUserTask: Equatable {
    case theme(query: String, findOnly: Bool)
    case wallpaper
    case undo

    public static func parseSubmittedText(_ text: String) -> AppearanceUserTask? {
        guard !text.contains("\n"), !text.contains("\r"), text.utf8.count <= 512 else { return nil }
        if text == "/换壁纸" { return .wallpaper }
        if text == "/撤销外观" { return .undo }
        for (command, findOnly) in [("/换主题", false), ("/找主题", true)] {
            if text == command { return .theme(query: "", findOnly: findOnly) }
            if text.hasPrefix(command + " ") {
                let query = String(text.dropFirst(command.count + 1)).trimmingCharacters(in: .whitespaces)
                guard query.utf8.count <= 128, !query.contains("://"), !query.contains("/") else { return nil }
                return .theme(query: query, findOnly: findOnly)
            }
        }
        return nil
    }
}

/// Trusted local UI task runner, NOT an LLM service or a model-callable tool.
/// The UI alone calls submit after reading its current raw composer text or undo tap.
/// No API requests, paid services, or model classification are involved.
public final class AppearanceUserTaskBridge {
    public let capability: AppearanceToolCapability
    public private(set) var isRunning = false
    public init(capability: AppearanceToolCapability) { self.capability = capability }

    public func submit(_ task: AppearanceUserTask, completion: @escaping (AppearanceToolResult) -> Void) {
        precondition(Thread.isMainThread)
        guard !self.isRunning else {
            completion(AppearanceToolResult(.denied, "外观操作正在进行")); return
        }
        self.isRunning = true
        let finish: (AppearanceToolResult) -> Void = { [weak self] result in
            guard let self else { return }
            self.isRunning = false
            // Completion must run after the turn is revoked; reentrant undo is a new turn.
            self.capability.endTurn()
            completion(result)
        }
        switch task {
        case .undo:
            self.capability.beginTurn(source: .explicitUserAction(.undo))
            self.capability.call(.undo, completion: finish)
        case .wallpaper:
            self.capability.beginTurn(source: .explicitUserAction(.wallpaper))
            self.findThenApply(.findWallpapers, findOnly: false, finish: finish)
        case let .theme(query, findOnly):
            self.capability.beginTurn(source: .explicitUserAction(findOnly ? .findThemes : .theme))
            self.findThenApply(.findThemes(query: query), findOnly: findOnly, finish: finish)
        }
    }
    private func findThenApply(_ request: AppearanceToolRequest, findOnly: Bool,
                               finish: @escaping (AppearanceToolResult) -> Void) {
        self.capability.call(request) { [weak self] result in
            guard let self else { return }
            guard !findOnly, result.state == .found, let first = result.candidates.first else {
                finish(result); return
            }
            // Deterministic documented policy: first safe official candidate, no arbitrary handle.
            self.capability.call(.apply(candidate: first.id), completion: finish)
        }
    }
    public func cancel() {
        precondition(Thread.isMainThread)
        self.capability.endTurn()
    }
}
