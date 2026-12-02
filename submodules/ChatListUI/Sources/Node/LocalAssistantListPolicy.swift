import Foundation

/// UI-only namespace, deliberately NOT a PeerId, MessageId or Postbox record.
/// AccountRecordId.int64 is used only to keep native diff identities account-scoped.
struct LocalAssistantIdentity: Hashable {
    let accountRecordId: Int64
    static let namespace = "local.ai-assistant.v1"
}

enum LocalAssistantListPolicy {
    static let title = "AI 助手"
    static let subtitle = "本机入口 · 对话不写入 Telegram"

    // All Chats and ordinary folders share the root chat-list location. Never insert
    // into Archive, forum topics, Saved Messages, peer pickers, previews or side lists.
    // Search has a separate entry model and is intentionally NOT indexed in this patch.
    static func isVisible(isRoot: Bool, isChatList: Bool, hasLater: Bool,
                          isPreviewing: Bool, isInline: Bool, isSideList: Bool) -> Bool {
        return isRoot && isChatList && !hasLater && !isPreviewing && !isInline && !isSideList
    }
}
