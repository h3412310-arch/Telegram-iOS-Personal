# CC tools and controlled attachments — independent handoff

## Implemented

- Base: `118bce1c6bd3d6be78a126886ef1310208063490`; independent branch `agent/cc-tools-attachments`. No main integration tree, theme agent files, workflows, credentials or controller modifications.
- **Parent integration required for visible CC use:** baseline `AssistantChatController.confirm` still contains the former three-line CC rejection. Apply `PersonalTranslation/CC-TOOLS-CONTROLLER-ADAPTER.patch` (verified with `git apply --check`) or remove those exact three lines while merging the parent controller. Do not remove the ordinary scope preview/confirmation. Until this tiny patch is applied, the wire/service support below is implemented but the existing UI still refuses CC grants.
- Chat Completions now uses actual nested `tools[].function` schemas, not Responses schemas or translation impersonation. Immutable grants alone determine the available functions.
- `tool_calls` deltas accumulate by numeric index, including fragmented/late id, name and arguments, with eight-slot bound, id/name 128-byte bound and arguments 1024-byte bound. Booleans/fractional/negative/out-of-range indices, same-frame duplicate indices, unknown keys/types, missing function type, gaps and duplicate final IDs fail closed.
- Final tool names must match the existing three-function enum, and arguments must be exactly the empty-object lexical form after whitespace trimming. No extra JSON fields, paths, scripts, Telegram writes/deletes, payments, live reads or execution.
- `finish_reason=tool_calls` is required for nonempty call batches; `stop` is required for text-only rounds. `length`, filter refusals, truncation, post-terminal frames and absent `[DONE]` do not authorize a call. Service calls `parser.finish()` before reading `toolRound` or producing any result.
- Continuation uses one assistant message with real `tool_calls`, then `role=tool`, `tool_call_id`, and string result content. Existing Responses/Codex wire remains unchanged. Results never become user messages.
- Shared atomic batch preflight, immutable consent-scoped snapshots, three tool-result rounds, eight calls, 64 KiB cumulative tool argument/result bytes, 180-second outer deadline and cancellation checks remain. No automatic refresh/retry/provider fallback. Minis coalescer implementation is unchanged.
- No streaming tool row is created from provisional API ids: tool state callback occurs once per fully validated call only. Final continuation order is numeric tool index. This patch does not add interleaved text/tool UI blocks or reorder existing Responses rendering.

## Attachments: actual support matrix

| Local selection | Local processing in this patch | Outbound capability in this patch |
|---|---|---|
| Any ordinary file type via iOS document picker | Name, byte count, regular-file check; symlinks and directories rejected | No automatic upload |
| txt/md/csv/json/log, valid UTF-8, at most 32 KiB | Bounded text extraction; binary/control data becomes metadata-only; suspicious credential/OTP text is rejected | Explicitly approved extracted text can be rendered into bounded untrusted JSON text |
| Larger text files | Metadata-only, explicitly says text was not extracted; no silent truncation | Explicitly approved metadata only |
| PDF/images/audio/video | Metadata-only, explicitly not read | No media wire, OCR, PDF parsing, transcription or multimodal claim |
| Archives, scripts, applications, unsupported formats | Metadata-only; no execution or archive expansion | Explicitly approved metadata only |
| Credential/auth/session/token/OTP/private-key filenames, obvious sensitive text | Rejected from chat attachment staging | None; authorization import remains a separate flow |

Limits: at most four files, 8 MiB each, 16 MiB aggregate selection size, 32 KiB maximum local text extraction per file, zero archive expansion and zero recursion. The external adapter additionally enforces the existing 8 KiB user-input ceiling including its JSON wrapper. Existing full-turn/context validation must still run afterward. No automatic truncation to fit the outbound ceiling.

`AssistantAttachments.swift` is a local staging/text adapter, not a new network path. It retains no source URLs and never opens files requested by a model. Filename/obvious-secret filtering is conservative but is **not a guarantee that arbitrary prose is secret-free**. A final exact outbound preview and per-request consent remain mandatory. JSON labeling does not make prompt injection impossible: the actual authority boundary remains the fixed tool enum, empty input schema, immutable grant and no executor.

`AssistantAttachmentPicker.swift` supplies an independent `@MainActor` UIKit adapter using `UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)`, multi-selection and cancellable off-main staging. It is intentionally **not mounted in the main controller**. Do not advertise attachment support as an already-visible end-to-end feature before mounting and Apple validation.

## Conflict-minimal host wiring (not applied to controller)

1. Host retains `AssistantAttachmentPickerAdapter` for picker lifetime. Its completion receives `Result<AssistantAttachmentBatch, Error>`; show metadata, exact extraction status and local extracted text preview. Do not append directly to history or send on selection.
2. Present `adapter.makePicker()` with existing native presentation rules. Call `adapter.cancel()` on dismiss, stop, background and host teardown. The adapter itself cancels its worker and suppresses completion after cancellation.
3. Before sending, show the actual provider endpoint, selected model, each file's displayed name/size, and whether only metadata or extracted text will leave the device. Only after explicit approval construct `AssistantAttachmentConsent(endpoint:model:scopes:)`. Its UUID set must exactly match this immutable batch. No default approval, no approval inheritance to newly selected files or changed destination.
4. Call `try batch.externalText(provider: provider, consent: consent)`. Include the exact resulting text only as **untrusted user data**, not system/developer/tool schema text. Preview the exact final user turn as well. Preserve the user's normal input limits and `AssistantRequest.validate`/`confirmed` gate; do not bypass them to accommodate attachments. Unsupported extracted-text scopes throw; metadata says `metadata_only_not_read`.
5. Clear staged batches/consent when selection changes, request is canceled, account/provider changes or controller closes. No attachment data belongs in auth imports, safe diagnostics, logs or tool grant snapshots. Do not add media fields to unsupported wires.

No UI/controller wiring patch is included because host state, row ownership and consent UI are concurrently edited by the parent. The independent adapter is directly callable and has no hidden host dependencies; the five steps above are the exact remaining integration contract.

## Tests and evidence

Executed here: `python3 -m unittest discover -s Tests/AssistantChat -v`: **26 source/mutation gates passed**. `git diff --check`: passed.

Tree-sitter Swift grammar 0.7.4 / tree-sitter 0.25.2 parsed all `Assistant*.swift`; newly added sources/tests have no error nodes. The existing `AssistantStreaming.swift` has the same baseline grammar ambiguity around context-sensitive local identifier `final`; this is not presented as Apple syntax/compiler proof.

Added genuine XCTest production-parser/transport fixtures (not a Python implementation of the parser):
- CC nested schema and two parallel calls through real service loop with exact assistant/tool continuation.
- Every byte split, split UTF-8, fragmented ids/names/arguments and index order.
- Every truncated prefix, finish reason mismatch, absent DONE, duplicate DONE.
- Unknown tools/schema/types, indices, duplicate IDs, parameter injection and oversized arguments.
- No grant, budget exhaustion, repeated cross-round IDs, cancellation before send and after result, truncation causing no callback/continuation.
- Local attachment type matrix, binary text rejection, sensitive file/OTP separation, limits, destination-bound consent and untrusted text labeling.

**Not executed:** Swift XCTest, Apple SDK typecheck, UIKit picker integration, full app build, Apple/device/UI tests or a live model request. No Swift compiler/Apple SDK is installed in this Alpine environment. Parent Apple gate must run `swift test --package-path PersonalTranslation --parallel` and the existing iOS component/full-app gates. Existing test named `testCancellationAndUnsupportedWireNeverSend` now covers a malformed CC body (Responses input on CC wire), not blanket rejection of valid CC; no network is sent in that malformed-body case.

## Explicit exclusions

- No 401 real-account testing, refresh/session rotation edits, header guesses, importer version expansion, Keychain access or secrets. Kelivo stable/version parity is not evidence that upgrading fixes 401; resolution requires separately authorized live integration.
- No theme changes, Telegram mutations, shell/executable tools, attachment execution, archive recursion, media payload claims, workflow dispatch, push or IPA packaging.
