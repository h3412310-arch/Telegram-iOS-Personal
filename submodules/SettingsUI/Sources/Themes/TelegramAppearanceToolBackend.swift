import Foundation
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import AccountContext
import ManualAITranslation

private enum AppearanceCatalog<Value> {
    case values(Value)
    case unavailable
    case cancelled
}

private final class TelegramAppearanceCancellation: AppearanceCancellation {
    let disposable = MetaDisposable()
    func cancel() { self.disposable.dispose() }
    deinit { self.disposable.dispose() }
}

/// No HTTP client, URL parser, file downloader, archive extraction or executable loaders.
/// Only the server-provided free chat-theme catalog and resource-free wallpapers qualify.
final class TelegramAppearanceToolBackend: AppearanceToolBackend {
    private enum Payload { case theme(TelegramTheme), wallpaper(TelegramWallpaper) }
    private struct Snapshot: Codable {
        let version: Int
        let before: PresentationThemeSettings
    }
    private let context: AccountContext
    private var payloads: [String: Payload] = [:]
    init(context: AccountContext) { self.context = context }
    /// 16-byte APPUNDO1/account-id namespace, distinct from all 4-byte shared keys.
    private static func snapshotKey(accountId: Int64) -> EngineDataBuffer {
        let key = EngineDataBuffer(length: 16)
        key.setInt64(0, value: 0x415050554E444F31)
        key.setInt64(8, value: accountId)
        return key
    }
    func discardCandidates() { self.payloads.removeAll() }

    private static func safeWallpaper(_ wallpaper: TelegramWallpaper) -> Bool {
        switch wallpaper {
        case .color: return true
        case let .builtin(settings): return settings.colors.count <= 4 && settings.emoticon == nil
        case let .gradient(gradient):
            return (2...4).contains(gradient.colors.count) && gradient.settings.colors.count <= 4
                && gradient.settings.emoticon == nil
        default: return false // including image/file/pattern/emoticon and unknown future types
        }
    }
    private static func sanitized(_ theme: TelegramTheme) -> TelegramTheme? {
        guard !theme.slug.isEmpty, theme.slug.utf8.count <= 128,
              theme.slug.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }),
              let settings = theme.settings, (1...4).contains(settings.count),
              settings.allSatisfy({ $0.messageColors.count <= 4 }) else { return nil }
        // Strip all file references, even though the renderer currently prefers structured settings.
        // Unsupported embedded wallpapers are omitted, not downloaded or represented as supported.
        let cleanSettings = settings.map { value in
            TelegramThemeSettings(baseTheme: value.baseTheme, accentColor: value.accentColor,
                outgoingAccentColor: value.outgoingAccentColor, messageColors: value.messageColors,
                animateMessageColors: value.animateMessageColors,
                wallpaper: value.wallpaper.flatMap { Self.safeWallpaper($0) ? $0 : nil })
        }
        guard cleanSettings.allSatisfy({ makePresentationTheme(settings: $0) != nil }) else { return nil }
        return TelegramTheme(id: theme.id, accessHash: theme.accessHash, slug: theme.slug,
            emoticon: nil, title: "官方主题配色", file: nil, settings: cleanSettings,
            isCreator: false, isDefault: theme.isDefault, installCount: nil)
    }
    func findThemes(query: String, completion: @escaping (AppearanceToolResult) -> Void) -> AppearanceCancellation {
        precondition(Thread.isMainThread)
        self.payloads.removeAll()
        let token = TelegramAppearanceCancellation()
        guard query.utf8.count <= 128, !query.contains("://"), !query.contains("/") else {
            completion(AppearanceToolResult(.denied, "只支持官方候选名称或 slug，不接受 URL")); return token
        }
        let context = self.context
        let request: Signal<AppearanceCatalog<[TelegramTheme]>, NoError> = context.sharedContext.accountManager.transaction { transaction in
            transaction.getCurrent()?.0 == context.account.id
        } |> mapToSignal { current -> Signal<AppearanceCatalog<[TelegramTheme]>, NoError> in
            guard current else { return .single(.cancelled) }
            return context.engine.themes.getChatThemes(accountManager: context.sharedContext.accountManager, forceUpdate: true) |> map { .values($0) }
        }
        token.disposable.set((request |> then(.single(.unavailable)) |> take(1)
        |> timeout(15.0, queue: Queue.mainQueue(), alternate: .single(.unavailable))
        |> deliverOnMainQueue).start(next: { [weak self] catalog in
            guard let self else { return }
            let themes: [TelegramTheme]
            switch catalog {
            case let .values(values): themes = values
            case .unavailable:
                completion(AppearanceToolResult(.failed, "官方目录暂不可用或请求超时；未应用外观，请稍后重试")); return
            case .cancelled:
                completion(AppearanceToolResult(.cancelled, "账号已切换，未查找或应用外观")); return
            }
            let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
            var candidates: [AppearanceCandidate] = []
            for theme in themes.prefix(64) {
                guard query.isEmpty || theme.slug.caseInsensitiveCompare(query) == .orderedSame
                    || theme.title.range(of: query, options: .caseInsensitive) != nil,
                    let clean = Self.sanitized(theme) else { continue }
                let id = UUID().uuidString
                self.payloads[id] = .theme(clean)
                candidates.append(AppearanceCandidate(id: id, title: "官方主题配色 \(candidates.count + 1)（不含文件壁纸）", kind: .theme))
            }
            completion(AppearanceToolResult(candidates.isEmpty ? .notFound : .found,
                candidates.isEmpty ? "未找到可安全应用的官方候选；未进行互联网搜索" : "已找到免费官方主题配色；文件主题和文件壁纸不支持", candidates: candidates))
        }))
        return token
    }
    func findWallpapers(completion: @escaping (AppearanceToolResult) -> Void) -> AppearanceCancellation {
        precondition(Thread.isMainThread)
        self.payloads.removeAll()
        let token = TelegramAppearanceCancellation()
        let context = self.context
        let request: Signal<AppearanceCatalog<[TelegramWallpaper]>, NoError> = context.sharedContext.accountManager.transaction { transaction in
            transaction.getCurrent()?.0 == context.account.id
        } |> mapToSignal { current -> Signal<AppearanceCatalog<[TelegramWallpaper]>, NoError> in
            guard current else { return .single(.cancelled) }
            return context.engine.themes.wallpapers(forceUpdate: true) |> map { .values($0) }
        }
        token.disposable.set((request |> then(.single(.unavailable)) |> take(1)
        |> timeout(15.0, queue: Queue.mainQueue(), alternate: .single(.unavailable))
        |> deliverOnMainQueue).start(next: { [weak self] catalog in
            guard let self else { return }
            let wallpapers: [TelegramWallpaper]
            switch catalog {
            case let .values(values): wallpapers = values
            case .unavailable:
                completion(AppearanceToolResult(.failed, "官方目录暂不可用或请求超时；未应用外观，请稍后重试")); return
            case .cancelled:
                completion(AppearanceToolResult(.cancelled, "账号已切换，未查找或应用外观")); return
            }
            var candidates: [AppearanceCandidate] = []
            for wallpaper in wallpapers.prefix(256) where Self.safeWallpaper(wallpaper) {
                let id = UUID().uuidString
                self.payloads[id] = .wallpaper(wallpaper)
                candidates.append(AppearanceCandidate(id: id, title: "官方内置/纯色/渐变壁纸 \(candidates.count + 1)", kind: .wallpaper))
                if candidates.count == 32 { break }
            }
            completion(AppearanceToolResult(candidates.isEmpty ? .notFound : .found,
                candidates.isEmpty ? "未找到可安全应用的官方内置/纯色/渐变壁纸" : "已找到免费官方内置/纯色/渐变壁纸", candidates: candidates))
        }))
        return token
    }
    func apply(candidate: String, gate: AppearanceCommitGate, completion: @escaping (AppearanceToolResult) -> Void) -> AppearanceCancellation {
        precondition(Thread.isMainThread)
        guard let payload = self.payloads[candidate] else {
            let token = TelegramAppearanceCancellation()
            completion(AppearanceToolResult(.denied, "候选已失效；请在本轮重新查找")); return token
        }
        return self.commit(payload: payload, undo: false, gate: gate, completion: completion)
    }
    func undo(gate: AppearanceCommitGate, completion: @escaping (AppearanceToolResult) -> Void) -> AppearanceCancellation {
        precondition(Thread.isMainThread)
        return self.commit(payload: nil, undo: true, gate: gate, completion: completion)
    }
    private func commit(payload: Payload?, undo: Bool, gate: AppearanceCommitGate,
                        completion: @escaping (AppearanceToolResult) -> Void) -> AppearanceCancellation {
        let context = self.context
        let night = context.sharedContext.currentPresentationData.with { $0 }.autoNightModeTriggered
        let token = TelegramAppearanceCancellation()
        // This transaction is deliberately retained through commit. Cancellation revokes the gate;
        // disposing an already-enqueued database transaction cannot roll back a committed write.
        // Account identity is checked on the SAME serialized account-manager transaction as the write.
        token.disposable.set((context.sharedContext.accountManager.transaction { transaction -> AppearanceToolResult in
            return gate.perform {
                guard transaction.getCurrent()?.0 == context.account.id else {
                    return AppearanceToolResult(.cancelled, "账号已切换，未应用外观")
                }
                var result = AppearanceToolResult(.failed, "外观未应用")
                transaction.updateSharedData(ApplicationSpecificSharedDataKeys.presentationThemeSettings, { entry in
                    let current = entry?.get(PresentationThemeSettings.self) ?? PresentationThemeSettings.defaultSettings
                    do {
                        let snapshotKey = Self.snapshotKey(accountId: context.account.id.int64)
                        let raw = transaction.getSharedData(snapshotKey)
                        let saved: Snapshot?
                        if let raw {
                            guard raw.data.count <= 2 * 1024 * 1024,
                                  let decoded = raw.get(Snapshot.self), decoded.version == 1 else {
                                throw NSError(domain: "AppearanceSnapshot", code: 1)
                            }
                            saved = decoded
                        } else { saved = nil }
                        var updated = current
                        var snapshotWrite: EnginePreferencesEntry?
                        if undo {
                            guard let saved else {
                                result = AppearanceToolResult(.notFound, "没有可撤销的外观快照")
                                return entry
                            }
                            updated.theme = saved.before.theme
                            updated.themePreferredBaseTheme = saved.before.themePreferredBaseTheme
                            updated.themeSpecificAccentColors = saved.before.themeSpecificAccentColors
                            updated.themeSpecificChatWallpapers = saved.before.themeSpecificChatWallpapers
                            // Preserve unrelated typography, bubble radius, notification/account/security settings.
                            updated.chatBubbleSettings.bubblelessTheme = saved.before.chatBubbleSettings.bubblelessTheme
                            updated.chatBubbleSettings.bubblelessAutomaticTheme = saved.before.chatBubbleSettings.bubblelessAutomaticTheme
                            updated.automaticThemeSwitchSetting.theme = saved.before.automaticThemeSwitchSetting.theme
                            result = AppearanceToolResult(.undone, "已撤销，原主题及壁纸已恢复")
                        } else {
                            guard let payload else { return entry }
                            switch payload {
                            case let .theme(theme):
                                guard Self.sanitized(theme) != nil, makePresentationTheme(cloudTheme: theme, baseTheme: nil) != nil else {
                                    result = AppearanceToolResult(.failed, "主题数据不兼容，未应用"); return entry
                                }
                                let reference = PresentationThemeReference.cloud(PresentationCloudTheme(theme: theme,
                                    resolvedWallpaper: nil, creatorAccountId: nil))
                                if night {
                                    var automatic = updated.currentModeAutomaticThemeSwitchSetting
                                    automatic.theme = reference
                                    updated.currentModeAutomaticThemeSwitchSetting = automatic
                                } else {
                                    updated.currentModeTheme = reference
                                }
                                if let settings = theme.settings?.first {
                                    let base = PresentationThemeReference.builtin(PresentationBuiltinThemeReference(baseTheme: settings.baseTheme))
                                    updated.themeSpecificAccentColors = updated.accentColors(afterApplyingCloudTheme: reference.index, basedOn: base)
                                }
                                updated.themeSpecificChatWallpapers[reference.index] = nil
                            case let .wallpaper(wallpaper):
                                guard Self.safeWallpaper(wallpaper) else {
                                    result = AppearanceToolResult(.failed, "壁纸类型不支持，未应用"); return entry
                                }
                                let reference = night ? updated.currentModeAutomaticThemeSwitchSetting.theme : updated.currentModeTheme
                                updated.themeSpecificChatWallpapers[reference.index] = wallpaper
                            }
                            if saved == nil {
                                guard let snapshot = EnginePreferencesEntry(Snapshot(version: 1, before: current)),
                                      snapshot.data.count <= 2 * 1024 * 1024 else {
                                    throw NSError(domain: "AppearanceSnapshot", code: 4)
                                }
                                snapshotWrite = snapshot
                            }
                            result = AppearanceToolResult(.applied, "已应用免费官方外观，可撤销；未安装文件或购买内容")
                        }
                        guard let encoded = EnginePreferencesEntry(updated) else {
                            throw NSError(domain: "AppearanceSnapshot", code: 5)
                        }
                        if undo { transaction.updateSharedData(snapshotKey, { _ in nil }) }
                        else if let snapshotWrite { transaction.updateSharedData(snapshotKey, { _ in snapshotWrite }) }
                        return encoded
                    } catch {
                        result = AppearanceToolResult(.failed, "本地外观快照不可用，未应用；未向模型暴露错误详情")
                        return entry
                    }
                })
                return result
            } ?? AppearanceToolResult(.cancelled, "已取消，未提交外观更改")
        } |> deliverOnMainQueue).start(next: { result in completion(result) }))
        return token
    }
}

/// Native lifetime/identity binding, intentionally separate from any assistant tool loop.
/// A host must keep this object alive for the controller and call endTurn on stop/navigation.
final class TelegramAppearanceTools {
    let capability: AppearanceToolCapability
    private var accountDisposable: Disposable?
    init(context: AccountContext) {
        precondition(Thread.isMainThread)
        let capability = AppearanceToolCapability(backend: TelegramAppearanceToolBackend(context: context))
        self.capability = capability
        self.accountDisposable = (context.sharedContext.accountManager.currentAccountRecord(allocateIfNotExists: false)
        |> deliverOnMainQueue).start(next: { [weak capability] record in
            if record?.0 != context.account.id { capability?.endTurn() }
        })
    }
    deinit { self.accountDisposable?.dispose() }
}
