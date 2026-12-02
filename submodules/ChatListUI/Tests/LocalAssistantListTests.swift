import XCTest
import Display
import Postbox
import TelegramCore
import TelegramPresentationData
@testable import ChatListUI

final class LocalAssistantListTests: XCTestCase {
    private func data() -> ChatListPresentationData {
        let d = defaultPresentationData()
        return ChatListPresentationData(theme: d.theme, fontSize: d.listsFontSize, strings: d.strings,
            dateTimeFormat: d.dateTimeFormat, nameSortOrder: d.nameSortOrder,
            nameDisplayOrder: d.nameDisplayOrder, disableAnimations: true)
    }

    func testIdentityIsStableAndAccountScopedWithoutPeerNamespace() {
        let a = LocalAssistantIdentity(accountRecordId: 100)
        XCTAssertEqual(a, LocalAssistantIdentity(accountRecordId: 100))
        XCTAssertNotEqual(a, LocalAssistantIdentity(accountRecordId: 101))
        XCTAssertEqual(LocalAssistantIdentity.namespace, "local.ai-assistant.v1")
        XCTAssertNotEqual(ChatListNodeEntryId.LocalAssistant(a), ChatListNodeEntryId.PeerId(100))
    }

    func testVisibilityAllChatsAndOrdinaryFolders() {
        // Folders use the same root location; no folder/cloud pin filter is mutated.
        XCTAssertTrue(LocalAssistantListPolicy.isVisible(isRoot: true, isChatList: true,
            hasLater: false, isPreviewing: false, isInline: false, isSideList: false))
    }

    func testArchivePickersOlderSlicesAndPreviewsAreExcluded() {
        for flags in [(false, true, false, false, false, false),
                      (true, false, false, false, false, false),
                      (true, true, true, false, false, false),
                      (true, true, false, true, false, false),
                      (true, true, false, false, true, false),
                      (true, true, false, false, false, true)] {
            XCTAssertFalse(LocalAssistantListPolicy.isVisible(isRoot: flags.0, isChatList: flags.1,
                hasLater: flags.2, isPreviewing: flags.3, isInline: flags.4, isSideList: flags.5))
        }
    }

    func testUniqueRowAndIdempotentMergePreserveExistingOrder() {
        let d = self.data()
        let id = LocalAssistantIdentity(accountRecordId: 1)
        let original: [ChatListNodeEntry] = [.HoleEntry(MessageIndex.absoluteLowerBound(), theme: d.theme), .HeaderEntry]
        let once = chatListEntriesWithLocalAssistant(original, identity: id, presentationData: d, visible: true, enabled: true)
        let twice = chatListEntriesWithLocalAssistant(once, identity: id, presentationData: d, visible: true, enabled: true)
        XCTAssertEqual(once.map(\.stableId), twice.map(\.stableId))
        XCTAssertEqual(twice.map(\.stableId), [.Hole(0), .LocalAssistant(id), .Header])
        XCTAssertEqual(Array(twice.reversed().map(\.stableId).prefix(2)), [.Header, .LocalAssistant(id)])
        let restored = chatListEntriesWithLocalAssistant(twice, identity: id, presentationData: d, visible: false, enabled: false)
        XCTAssertEqual(restored.map(\.stableId), original.map(\.stableId))
    }

    func testEmptyListStillHasExactlyOneDiscoverableRow() {
        let d = self.data()
        let id = LocalAssistantIdentity(accountRecordId: 1)
        let result = chatListEntriesWithLocalAssistant([.HeaderEntry], identity: id, presentationData: d, visible: true, enabled: true)
        XCTAssertEqual(result.map(\.stableId), [.LocalAssistant(id), .Header])
    }

    func testAccountSwitchRemovesStaleAndDuplicateAssistantEntries() {
        let d = self.data()
        let old = ChatListNodeEntry.LocalAssistant(identity: LocalAssistantIdentity(accountRecordId: 1), presentationData: d, enabled: true)
        let newId = LocalAssistantIdentity(accountRecordId: 2)
        let result = chatListEntriesWithLocalAssistant([old, old, .HeaderEntry], identity: newId, presentationData: d, visible: true, enabled: true)
        XCTAssertEqual(result.map(\.stableId), [.LocalAssistant(newId), .Header])
    }

    func testPresentationAndEditingChangesInvalidateRowEquality() {
        let d = self.data()
        let id = LocalAssistantIdentity(accountRecordId: 1)
        let enabled = ChatListNodeEntry.LocalAssistant(identity: id, presentationData: d, enabled: true)
        let disabled = ChatListNodeEntry.LocalAssistant(identity: id, presentationData: d, enabled: false)
        let themed = ChatListNodeEntry.LocalAssistant(identity: id, presentationData: self.data(), enabled: true)
        XCTAssertNotEqual(enabled, disabled)
        XCTAssertNotEqual(enabled, themed)
        XCTAssertEqual(enabled.stableId, disabled.stableId)
        XCTAssertLessThan(enabled.sortIndex, ChatListNodeEntry.HeaderEntry.sortIndex)
        XCTAssertGreaterThan(enabled.sortIndex, ChatListNodeEntrySortIndex.index(.chatList(.absoluteLowerBound)))
    }

    func testLocalSortRankIsIndependentAndStrictlyOrdered() {
        let ranks: [ChatListNodeEntrySortIndex] = [
            .additionalCategory(0), .topPeer(0),
            .index(.chatList(.absoluteLowerBound)), .index(.chatList(.pinnedLowerBound)),
            .localAssistant, .index(.chatList(.absoluteUpperBound)), .sectionHeader
        ]
        XCTAssertEqual(ranks.sorted(), ranks)
        for i in ranks.indices {
            XCTAssertFalse(ranks[i] < ranks[i])
            for j in ranks.indices where i < j {
                XCTAssertLessThan(ranks[i], ranks[j])
                XCTAssertFalse(ranks[j] < ranks[i])
            }
        }
        if case .index = ChatListNodeEntrySortIndex.localAssistant {
            XCTFail("The local row must not own a cloud chat-list index or pin slot")
        }
    }

    func testRealNativeItemSelectionInvokesActionOnlyWhenEnabled() {
        var taps = 0
        let d = self.data()
        let item = ChatListLocalAssistantItem(presentationData: d, enabled: true, action: { taps += 1 })
        XCTAssertTrue(item.selectable)
        item.selected(listView: ListView())
        XCTAssertEqual(taps, 1)
        let disabled = ChatListLocalAssistantItem(presentationData: d, enabled: false, action: { taps += 1 })
        XCTAssertFalse(disabled.selectable)
        disabled.selected(listView: ListView())
        XCTAssertEqual(taps, 1)
    }
}
