#!/usr/bin/env python3
"""Source-only safety regression. Does not claim Swift/Apple type checking."""
import pathlib
import re
import subprocess
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
BASE = "62224befac3873f2e27aa1fcb664d36e48df9656"
NODE = "submodules/ChatListUI/Sources/Node/ChatListNode.swift"
ENTRIES = "submodules/ChatListUI/Sources/Node/ChatListNodeEntries.swift"
POLICY = "submodules/ChatListUI/Sources/Node/LocalAssistantListPolicy.swift"
ITEM = "submodules/ChatListUI/Sources/Node/ChatListLocalAssistantItem.swift"
CONTEXT = "submodules/AccountContext/Sources/AccountContext.swift"
SHARED = "submodules/TelegramUI/Sources/SharedAccountContext.swift"
FACTORY = "submodules/SettingsUI/Sources/LocalAIAssistantFactory.swift"
BRIDGE = "submodules/AccountContext/Sources/LocalAIAssistantBridge.swift"


def read(path):
    return (ROOT / path).read_text()


def old(path):
    return subprocess.check_output(["git", "show", f"{BASE}:{path}"], cwd=ROOT, text=True)


def section(text, start, end):
    return text.split(start, 1)[1].split(end, 1)[0]


class LocalAssistantSourceTests(unittest.TestCase):
    def test_ui_identity_is_account_scoped_and_not_peer_id(self):
        p = read(POLICY)
        self.assertIn('"local.ai-assistant.v1"', p)
        self.assertIn("struct LocalAssistantIdentity: Hashable", p)
        self.assertIn("let accountRecordId: Int64", p)
        self.assertNotRegex(p, r"import (Postbox|TelegramCore)")
        self.assertIn("case LocalAssistant(LocalAssistantIdentity)", read(ENTRIES))
        self.assertIn("context.account.id.int64", read(NODE))

    def test_independent_sort_rank_and_real_native_node_initializer(self):
        entries = read(ENTRIES)
        self.assertIn("case localAssistant", entries)
        self.assertIn("case .LocalAssistant:\n            return .localAssistant", entries)
        item = read(ITEM)
        self.assertIn("required init()", item)
        self.assertIn("import ItemListUI", item)  # itemListBaseFontSize is an ItemListUI extension
        self.assertIn("super.init(layerBacked: false)", item)
        self.assertIn("override func layoutForParams", item)
        self.assertNotIn("ChatList.absoluteUpperBound.predecessor", section(entries, "case .LocalAssistant:", "var stableId"))

    def test_merge_removes_duplicates_and_inserts_before_header(self):
        merge = read(ENTRIES).split("func chatListEntriesWithLocalAssistant(", 1)[1]
        self.assertIn("if case .LocalAssistant = entry { return false }", merge)
        self.assertEqual(merge.count("result.insert(.LocalAssistant("), 1)
        self.assertIn("if case .HeaderEntry = entry { return true }", merge)
        self.assertNotIn(".sort", merge)
        self.assertNotIn("pinningIndex", merge)

    def test_existing_cloud_entry_generation_is_byte_identical(self):
        start = "func chatListNodeEntriesForView("
        end = "/// The chat side list's"
        self.assertEqual(section(read(ENTRIES), start, end), section(old(ENTRIES), start, end))

    def test_existing_peer_filters_are_byte_identical(self):
        start = "var entries = rawEntries.filter"
        end = "            let processedView ="
        previous = section(old(NODE), start, end)
        current = section(read(NODE), start, "            let assistantIsRoot")
        self.assertEqual(current, previous)

    def test_full_and_folders_only_not_archive_or_picker(self):
        n = read(NODE)
        self.assertIn("location == .chatList(groupId: .root)", n)
        self.assertIn("if case .chatList = mode { assistantIsChatList = true }", n)
        self.assertIn("hasLater: update.list.hasLater", n)
        self.assertIn("isPreviewing: previewing, isInline: isInlineMode, isSideList: isSideList", n)
        self.assertIn("isRoot && isChatList && !hasLater && !isPreviewing && !isInline && !isSideList", read(POLICY))
        # The production policy deliberately does not inspect/alter folder peer filters.
        policy_call = section(n, "let assistantIsRoot", "let processedView")
        self.assertNotIn("chatListFilter", policy_call)

    def test_real_native_list_item_not_header_or_fabricated_peer(self):
        item = read(ITEM)
        self.assertIn("final class ChatListLocalAssistantItem: ListViewItem", item)
        self.assertIn("class ChatListLocalAssistantItemNode: ListViewItemNode", item)
        self.assertIn("TextNode.asyncLayout", item)
        self.assertIn("PresentationResourcesChatList.badgeBackgroundPinned", item)
        self.assertIn("theme.chatList.pinnedItemBackgroundColor", item)
        self.assertNotRegex(item, r"EnginePeer\(|TelegramUser\(|PeerId\(|ChatController\(")
        self.assertNotRegex(item, r"getPeer|peerAvatar|account\.peer|readMessage")

    def test_insert_and_update_use_same_native_row_action(self):
        n = read(NODE)
        self.assertEqual(n.count("item: ChatListLocalAssistantItem("), 2)
        self.assertEqual(n.count("nodeInteraction.openLocalAssistant?()"), 2)
        self.assertIn("if self.enabled { self.action() }", read(ITEM))
        self.assertIn("enabled: !state.editing", n)
        self.assertIn("guard let self, !self.currentState.editing", n)

    def test_tap_pushes_existing_real_controller_through_public_protocol(self):
        n = read(NODE)
        tap = section(n, "nodeInteraction.openLocalAssistant =", "let viewProcessingQueue")
        self.assertIn("self.context.sharedContext.makeLocalAIAssistantController(context: self.context)", tap)
        self.assertIn("self.push?(controller)", tap)
        self.assertIn("func makeLocalAIAssistantController(context: AccountContext) -> ViewController?", read(CONTEXT))
        self.assertIn("return makeNativeLocalAIAssistantController(context: context)", read(SHARED))
        self.assertIn("return AIAssistantNativeController(context: context)", read(FACTORY))
        self.assertNotIn("static var", read(FACTORY) + read(BRIDGE))

    def test_module_bridge_has_no_reverse_settings_dependency(self):
        self.assertNotIn("import SettingsUI", read(NODE) + read(CONTEXT) + read(BRIDGE))
        self.assertIn("import SettingsUI", read(SHARED))
        self.assertNotIn("//submodules/SettingsUI", read("submodules/ChatListUI/BUILD"))
        self.assertNotIn("//submodules/TelegramUI:TelegramUI", read("submodules/SettingsUI/BUILD"))

    def test_local_id_not_exposed_as_peer_or_bulk_selection(self):
        n = read(NODE)
        ids = section(n, "public var entryPeerIds", "public private(set) var interaction")
        self.assertIn("case .Header, .Hole, .SideListAllThreads, .LocalAssistant:", ids)
        self.assertIn("return nil", ids)

    def test_local_reorder_source_and_target_rejected_before_cloud_rpc(self):
        reorder = section(read(NODE), "self.reorderItem =", "case let .forum(peerId):")
        self.assertIn("if case .LocalAssistant = filteredEntries[filteredEntries.count - 1 - fromIndex]", reorder)
        self.assertIn("if case .LocalAssistant = filteredEntries[filteredEntries.count - 1 - toIndex]", reorder)
        guard_end = reorder.index("switch strongSelf.location")
        self.assertEqual(reorder[:guard_end].count("if case .LocalAssistant"), 2)
        self.assertLess(guard_end, reorder.index("engine.peers.getPinnedItemIds"))

    def test_no_new_cloud_rpc_postbox_writes_or_remote_peer_construction(self):
        changed = subprocess.check_output(["git", "diff", BASE, "--", NODE, ENTRIES, CONTEXT, SHARED], cwd=ROOT, text=True)
        additions = "\n".join(x[1:] for x in changed.splitlines() if x.startswith("+") and not x.startswith("+++"))
        additions += "\n" + "\n".join(read(x) for x in [POLICY, ITEM, FACTORY, BRIDGE])
        code = "\n".join(x for x in additions.splitlines() if not x.strip().startswith("//"))
        self.assertNotRegex(code, r"Api\.|\.network\.|\.postbox\.|\.engine\.|TelegramUser\(|PeerId\(|EnginePeer\(")
        self.assertNotRegex(code, r"replaceAdditionalChatListItems\(|reorderPinnedItemIds\(|toggle.*Pinned\(|enqueueMessages\(")
        self.assertNotRegex(code, r"URLSession|Keychain|UserDefaults|accessToken|apiKey")

    def test_loading_and_archive_only_overlays_do_not_cover_local_row(self):
        n = read(NODE)
        self.assertIn("if transition.chatListView.isLoading && !hasLocalAssistant", n)
        self.assertIn("onlyArchive: hasArchive && !containsChats && !hasLocalAssistant", n)
        self.assertIn("containsChats: containsChats || hasArchive", n)

    def test_protocol_default_covers_non_app_conformers_and_factory_is_public(self):
        signature = "func makeLocalAIAssistantController(context: AccountContext) -> ViewController?"
        self.assertIn(signature, read(CONTEXT))
        self.assertIn("public extension SharedAccountContext", read(BRIDGE))
        self.assertIn(signature, read(BRIDGE))
        self.assertIn("return nil", read(BRIDGE))
        self.assertIn("public " + signature, read(SHARED))
        self.assertIn("public func makeNativeLocalAIAssistantController(context: AccountContext) -> ViewController", read(FACTORY))
        # Deliberately keep the controller internal; cross-module call uses factory.
        controller = read("submodules/SettingsUI/Sources/AIAssistantNativeController.swift")
        self.assertIn("final class AIAssistantNativeController: ViewController", controller)
        self.assertIn("init(context: AccountContext)", controller)

    def test_build_globs_and_real_xctest_target_not_standalone_package(self):
        for module in ["AccountContext", "ChatListUI", "SettingsUI", "TelegramUI"]:
            self.assertIn('Sources/**/*.swift', read(f"submodules/{module}/BUILD"))
        build = read("submodules/ChatListUI/BUILD")
        self.assertIn('srcs = glob(["Tests/**/*.swift"])', build)
        self.assertIn('name = "ChatListUITests"', build)
        self.assertIn('deps = [":ChatListUITestsLib"]', build)
        for dependency in ["Display", "Postbox", "TelegramCore", "TelegramPresentationData"]:
            self.assertIn(f'"//submodules/{dependency}:{dependency}"', build)
        xctest = read("submodules/ChatListUI/Tests/LocalAssistantListTests.swift")
        self.assertIn("@testable import ChatListUI", xctest)
        self.assertEqual(len(re.findall(r"func test\w+\(", xctest)), 9)
        preflight = read("ci/assistant-component-preflight.sh")
        self.assertIn("python3 Tests/LocalAssistantList/test_local_assistant_source.py", preflight)
        self.assertIn("NOT ChatListUITests execution, TG typecheck", preflight)

    def test_search_is_explicitly_unsupported_not_fake_indexed(self):
        self.assertIn("Search has a separate entry model", read(POLICY))
        self.assertIn("NOT indexed", read(POLICY))


if __name__ == "__main__":
    unittest.main(verbosity=2)
