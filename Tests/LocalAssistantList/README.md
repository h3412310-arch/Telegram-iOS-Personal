# Local assistant chat-list row (source integration; not build acceptance)

Base: `62224befac3873f2e27aa1fcb664d36e48df9656`.

## Design and behavior

- A dedicated `ChatListNodeEntry.LocalAssistant` maps through BOTH insert/update paths to a real `ListViewItem` / `ListViewItemNode`. Native `TextNode.asyncLayout`, ChatList presentation colors, separator and `PresentationResourcesChatList.badgeBackgroundPinned` are reused. This is a conversation-shaped list row, not a header button. It does **not** claim to reuse peer-backed `ChatListItem` or the full Telegram ChatController.
- Identity: UI-only enum case + `LocalAssistantIdentity(accountRecordId: AccountRecordId.int64)`, namespace `local.ai-assistant.v1`. The independent `.localAssistant` sort rank owns NO PeerId, MessageId, EngineChatList index, Postbox record or cloud pin slot. The account record ID never leaves the device.
- All Chats and ordinary root-location folders: one fixed-first row under the native header, above Archive and cloud pins, whenever the top list slice is loaded. It scrolls with the list, like pinned chats; it is not a sticky toolbar. Older paginated slices do not duplicate it.
- Archive, forum, Saved Messages, side/inline lists, previews and peer pickers: excluded. **Search is intentionally not indexed in this minimum patch** (including a matching name query); this is the explicitly permitted full-list discoverability fallback, not claimed search support.
- Existing cloud entry generation and peer filtering are byte-identical to the base. The merge only removes stale assistant rows and inserts one local row; it never sorts/mutates real rows or their pin order. Local row is excluded from peer ID projection, cloud counts and source/target cloud pin reordering. Loading/empty/only-Archive overlays do not cover the local entry.
- Editing disables local-row taps. Normal taps call the existing node `push` closure, already wired through ChatListControllerNode to ChatListControllerImpl navigation.
- Bridge: ChatListUI -> AccountContext protocol requirement -> TelegramUI SharedAccountContextImpl -> public SettingsUI factory -> actual existing `AIAssistantNativeController(context:)`. No reverse SettingsUI import in ChatListUI/AccountContext and no new BUILD dependency. Non-app preview/test contexts have a nil default destination.
- A fresh account-bound controller is created per open. Existing chat history remains instance-local/in-memory; existing native container cancellation lifecycle is unchanged. Shared transport has no history cache. No preference/database migration is needed: immutable entrance metadata is reconstructed on launch. No token, prompt, reply, avatar or Telegram message is read/written by this entrance. Original geometric cat artwork is drawn locally.

## Official selection / license record

Inspected official Telegram-iOS source at fixed upstream commit:
`https://github.com/TelegramMessenger/Telegram-iOS/tree/4334a025cfdfcbf10ed5d98d5f07914797e7c19f`

1. `submodules/Postbox/Sources/AdditionalChatListItemsTable.swift`
   SHA-256 `de6987a709a974ba5e9a760ade6d9e64f07ab69e24e415b926f929645b266929`.
   Its protocol REQUIRES `peerId`; existing promo items are peer-backed. Rejected for this local entrance rather than fabricating a cloud peer or competing with managed promo replacement.
2. `submodules/ChatListUI/Sources/Node/ChatListNodeEntries.swift`
   SHA-256 `bcd0ed8f366797240e0f4c4b208a65d35849895d4f581a807dc68886cdee5741`.
   The mature non-peer `ArchiveIntro` / header entry pattern demonstrates native local entries with distinct stable IDs.
3. `submodules/ChatListUI/Sources/Node/ChatListArchiveInfoItem.swift`
   SHA-256 `f680a2fb231ef4abc3b98c6e4ce0ab30bb935ef4f4c3a51391e1227b1767b9bc`.
   Reference for ListView item/node asynchronous configure/update, `required init()` / `super.init(layerBacked: false)`, and TextNode layout.

License: **GNU GPL v2 or later**, explicitly identified for Telegram for iOS at `https://telegram.org/apps#telegram-for-ios`. The pinned upstream README requires publication of derivative source. Existing Telegram source/components are used within the same derivative application; no third-party client or Minis code was copied into this patch. Preserve existing notices and provide corresponding source with distribution. Cat artwork and local entrance logic are original additions.

## Validation and merge gates

Executed locally: `python3 Tests/LocalAssistantList/test_local_assistant_source.py` — **15/15 PASS**; `git diff --check` — PASS. Covers stable account-scoped ID, native row/action wiring, real factory/push API, independent UI sorting, exact preservation of cloud generator/filter, uniqueness, explicit search exclusion, empty-state protection, no reverse dependency, exclusion from peer/bulk projection, rejection before cloud pin RPC, no new network/Postbox writes/peer construction.

Added 9 native XCTest cases in `submodules/ChatListUI/Tests/LocalAssistantListTests.swift`: stable identity, display policy/exclusions, idempotent merge/order, empty list, stale-account duplicates, presentation/edit changes, independent strict sort order, and real native-item selection callback. Existing BUILD test glob includes this file. **Not executed here**: no Swift/Xcode is installed. No syntax parse, Apple type-check, simulator/device validation, build or IPA is claimed.

Parent must run the existing unified component/production validation after merging all worktrees. In particular type-check AccountContext + ChatListUI + SettingsUI + TelegramUI together; execute the ChatListUITests target; verify blank/offline account, only-Archive account, normal folders, pin limit/reorder, editing, account switch, repeated opening, back/background cancellation, themes, rotation/iPad, and the explicitly absent search entry.

Merge the dedicated commit, not a worktree copy. No CI/audit/hash-gate files or existing assistant implementation files were modified. New Swift files are included by existing source globs. The four existing modified files are AccountContext.swift, SharedAccountContext.swift, ChatListNode.swift and ChatListNodeEntries.swift. Preserve the other agent's native container/menu changes; the new public factory instantiates that controller without copying it. Parent updates reviewed source hashes and the frozen acceptance matrix only after combined review. Do not mark this feature device/compile accepted based on source tests alone; no partial IPA or independent workflow should be started.

## Combined integration follow-up

Merged once after the three-patch integration; the existing native controller was not modified. Source regression now has **17 passing cases**, adding the public default protocol witness/factory and actual BUILD/XCTest target/preflight contracts to the original 15. The public default nil method satisfies non-app conformers; the production `SharedAccountContextImpl` supplies a real destination through the public SettingsUI factory. AccountContext already imports Display in its existing source and uses its existing transitive module graph; no reverse SettingsUI dependency was introduced.

`ci/assistant-component-preflight.sh` now runs this source regression and syntax-parses the bridge/row/call sites/native XCTest along with existing integration files. This is **not** a typecheck. Neither `swift test` package includes ChatListUI; the nine native cases require the existing Bazel `//submodules/ChatListUI:ChatListUITests` Apple/TG graph. They have not run here. Even that target does not replace compiling the production TelegramUI→SettingsUI bridge. No Apple or device acceptance is claimed. Search remains explicitly NOT indexed; the whole-list/folder row is the declared discoverability fallback.
