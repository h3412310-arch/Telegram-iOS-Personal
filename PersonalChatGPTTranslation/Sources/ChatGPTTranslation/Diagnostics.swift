import Foundation

// Shared for both independent providers and all platforms, without reading credentials.
public enum ChatGPTServices {
    public static let authorization = ChatGPTAuthorization()
}


// Deliberately no String payload API: URLs, bodies, headers, identity and NSError descriptions
// must never enter this memory-only ring buffer. Export is an explicit settings-page action.
public enum SIWCWalletFailure: String { case unavailable, network, timeout, invalidData = "invalid_data", engine, http }

public enum SIWCAPITranslationFailure: String {
    case cancelled, blocked, consent, missingKey = "missing_key", unauthorized, expiredCredential = "expired_credential", forbidden, endpointUnsupported = "endpoint_unsupported", server, rateLimited = "rate_limited", tooLarge = "too_large", schema, networkOrConfiguration = "network_or_configuration"
}

public enum SIWCProviderImportFailure: String, Error {
    case selection, read, size, archive, schema, unsupported, storage
}

public enum SIWCArchiveFailure: String { case member, version, zip64, flags, compression, size, structure, descriptor, crc }
public enum SIWCImportedProtocol: String { case codex, responses, chatCompletions = "chat_completions" }
public enum SIWCImportedAuth: String { case oauthBearer = "oauth_bearer", oauthRefreshGrant = "oauth_refresh_grant", apiKeyBearer = "api_key_bearer" }
public enum SIWCImportedEndpoint: String { case codexModels = "codex_models", codexResponses = "codex_responses", oauthRefresh = "oauth_refresh", compatibleChat = "compatible_chat", compatibleResponses = "compatible_responses" }
public enum SIWCImportSkipReason: String { case nativeProtocol = "native_protocol", unknownOAuth = "unknown_oauth", customRouting = "custom_routing", invalidEndpoint = "invalid_endpoint", disabled, modelRouting = "model_routing" }

public enum SIWCDeletionEntrySource: Int { case messageDeleteMenu = 1 }

public enum SIWCAssistantMenu: String { case tools, provider, model, consent, management, copy }
public enum SIWCAssistantTool: String { case account, app, diagnostics }
public enum SIWCAssistantUIState: String { case visible, detached, busy, background, cancelled, left }

public enum SIWCDiagnosticEvent: String {
    case assistantOpen = "assistant_open", assistantViewReady = "assistant_view_ready"
    case assistantMenuOpen = "assistant_menu_open", assistantMenuDismiss = "assistant_menu_dismiss"
    case assistantReadonlyToolStart = "assistant_readonly_tool_start", assistantReadonlyToolFinish = "assistant_readonly_tool_finish"
    case assistantReadonlyToolCancel = "assistant_readonly_tool_cancel", assistantReadonlyToolError = "assistant_readonly_tool_error"
    case assistantPresentationRejected = "assistant_presentation_rejected"
    case providerImportPickerPresented, providerImportSelected, providerImportCancelled
    case providerImportReadStart, providerImportReadSucceeded, providerImportParseStart, providerImportCopyCleanupFailed
    case providerImportPreview, providerImportSaved, providerImportSaveFailed, providerImportRejected, providerImportSkipped, importedRequest
    case importedModelsStart, importedModelsParsed, importedRefreshStart, importedRefreshSaved, importedOperationFailed
    case walletBalanceUnknown, walletBalanceLoading, walletBalanceAvailable, walletBalanceStale
    case accountDisconnected, accountIdentityOnly, accountPlanPermission, accountReadFailed
    case authorizationStart, authorizationReady, authorizationBrowserPresented
    case authorizationCallbackReceived, authorizationCallbackValidated, authorizationSucceeded, authorizationFailed
    case authorizationCancelledUser, authorizationCancelledBackground, authorizationCancelledTask, authorizationCancelledView
    case groupEntryMenu, groupEntry, groupCapability, groupScanPage, groupPreview, groupConfirmationPrompt
    case groupConfirmation, groupConfirmationCancelled, groupRevalidate, groupSubmit, groupAcknowledged
    case groupScan, groupReady, groupBatch, groupWaiting, groupResumed, groupFinished, groupCancelled
    case groupFailurePermission, groupFailureAccess, groupFailureRateLimit, groupFailureNetwork, groupFailureSafety
    case credentialValid, credentialNearExpiry, credentialExpired, refreshPolicyBlocked, refreshStart, permissionGranted
    case tokenHTTP, refreshHTTP, modelsStart, modelsHTTP, modelsParsed, modelsFailed
    case translationStart, translationSucceeded, translationFailed
    case apiTranslationStart, apiTranslationHTTP, apiTranslationSucceeded, apiTranslationFailed
    case modelsUnsupportedSchema, responsesHTTP, permissionMissing
    case modelsCancelledBackground, modelsCancelledView, translationCancelledBackground
}

public final class SIWCDiagnostics {
    private let lock = NSLock()
    private var rows: [String] = []
    private var sequence = 0
    private var errorRows: [String] = []
    private let run = UUID().uuidString
    private func buildValue(_ key: String) -> String {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.isEmpty, value.utf8.count <= 40,
              value.utf8.allSatisfy({ (48...57).contains($0) || $0 == 46 || $0 == 45 }) else { return "unknown" }
        return value
    }
    static let capacity = 160
    public init() {}

    public func record(_ event: SIWCDiagnosticEvent, error: Error? = nil,
                       http: Int? = nil, received: Int? = nil, accepted: Int? = nil,
                       processed: Int? = nil, total: Int? = nil, skipped: Int? = nil, pending: Int? = nil, batches: Int? = nil,
                       metadata: SIWCResponseMetadata? = nil, pages: Int? = nil, chatType: Int? = nil, deleteMode: Int? = nil,
                       excluded: Int? = nil, examined: Int? = nil,
                       excludedAuthor: Int? = nil, excludedIncoming: Int? = nil, excludedSpecial: Int? = nil,
                       entrySource: SIWCDeletionEntrySource? = nil, apiFailure: SIWCAPITranslationFailure? = nil, walletFailure: SIWCWalletFailure? = nil, importFailure: SIWCProviderImportFailure? = nil,
                       archiveFailure: SIWCArchiveFailure? = nil, importedProtocol: SIWCImportedProtocol? = nil,
                       authKind: SIWCImportedAuth? = nil, endpointClass: SIWCImportedEndpoint? = nil,
                       skipReason: SIWCImportSkipReason? = nil, authorizationPresent: Bool? = nil, accountPresent: Bool? = nil,
                       assistantMenu: SIWCAssistantMenu? = nil, assistantTool: SIWCAssistantTool? = nil,
                       assistantState: SIWCAssistantUIState? = nil) {
        // No arbitrary error string, domain, userInfo or server message is ever formatted.
        let time = ISO8601DateFormatter().string(from: Date())
        var fields = [time, event.rawValue]
        if let assistantMenu { fields.append("assistant_menu=\(assistantMenu.rawValue)") }
        if let assistantTool { fields.append("assistant_tool=\(assistantTool.rawValue)") }
        if let assistantState { fields.append("assistant_state=\(assistantState.rawValue)") }
        if let http = http, (100...599).contains(http) { fields.append("http=\(http)") }
        if let error = error {
            // Cross-module typed API failures must not degrade to NSError/unclassified_failure.
            let safe = apiFailure.map { failure -> String in
                switch failure {
                case .unauthorized: return "authentication_required"
                case .forbidden: return "permission_or_eligibility_denied"
                case .endpointUnsupported: return "endpoint_unsupported"
                case .server: return "server_failure"
                default: return failure.rawValue
                }
            } ?? Self.safeError(error)
            fields.append("safe_error=\(safe)")
        }
        if let archiveFailure { fields.append("archive_reason=\(archiveFailure.rawValue)") }
        if let importedProtocol { fields.append("protocol=\(importedProtocol.rawValue)") }
        if let authKind { fields.append("auth_kind=\(authKind.rawValue)") }
        if let endpointClass { fields.append("endpoint_class=\(endpointClass.rawValue)") }
        if let skipReason { fields.append("skip_reason=\(skipReason.rawValue)") }
        if let authorizationPresent { fields.append("authorization_present=\(authorizationPresent ? 1 : 0)") }
        if let accountPresent { fields.append("account_present=\(accountPresent ? 1 : 0)") }
        if let limit = error as? SIWCResponseLimitError {
            // All fields are numeric or closed enums; never stringify a header or the error.
            if (100...599).contains(limit.http) { fields.append("response_http=\(limit.http)") }
            fields.append("content_type=\(limit.content.rawValue)")
            fields.append("limit_phase=\(limit.phase.rawValue)")
            fields.append("declared_bytes=\(limit.declared)")
            fields.append("received_bytes=\(limit.received)")
            fields.append("cap_bytes=\(limit.cap)")
        }
        if let metadata = metadata {
            fields.append("http_phase=\(metadata.completed ? "completed" : "headers")")
            fields.append("content_type=\(metadata.content.rawValue)")
            fields.append("declared_bytes=\(metadata.declared)")
            fields.append("received_bytes=\(metadata.received)")
            fields.append("cap_bytes=\(metadata.cap)")
        }
        if let received = received, (0...1024).contains(received) { fields.append("received=\(received)") }
        if let accepted = accepted, (0...1024).contains(accepted) { fields.append("accepted=\(accepted)") }
        for (key, value) in [("processed", processed), ("total", total), ("skipped", skipped), ("pending", pending), ("batches", batches)] {
            if let value = value, (0...10_000_000).contains(value) { fields.append("\(key)=\(value)") }
        }
        if let pages = pages, (0...10_000).contains(pages) { fields.append("pages=\(pages)") }
        if let chatType = chatType, (0...3).contains(chatType) { fields.append("chat_type=\(chatType)") }
        if let deleteMode = deleteMode, (0...1).contains(deleteMode) { fields.append("delete_mode=\(deleteMode)") }
        if let excluded = excluded, (0...1_000_000).contains(excluded) { fields.append("excluded=\(excluded)") }
        for (key, value) in [("examined", examined), ("excluded_author", excludedAuthor), ("excluded_incoming", excludedIncoming), ("excluded_special", excludedSpecial)] {
            if let value, (0...1_000_000).contains(value) { fields.append("\(key)=\(value)") }
        }
        if let entrySource { fields.append("entry_source=\(entrySource.rawValue)") }
        lock.lock(); defer { lock.unlock() }
        sequence += 1
        if let apiFailure { fields.append("api_error=\(apiFailure.rawValue)") }
        if let walletFailure { fields.append("wallet_error=\(walletFailure.rawValue)") }
        if let importFailure { fields.append("import_error=\(importFailure.rawValue)") }
        let important = error != nil || apiFailure != nil || walletFailure != nil || importFailure != nil || event.rawValue.hasPrefix("groupFailure") || event == .assistantReadonlyToolError
        fields.append("level=\(important ? "error" : (event == .groupWaiting ? "warning" : "info"))")
        let row = "\(sequence) " + fields.joined(separator: " ")
        rows.append(row)
        if important {
            errorRows.append(row)
            if errorRows.count > 24 { errorRows.removeFirst(errorRows.count - 24) }
        }
        if rows.count > Self.capacity { rows.removeFirst(rows.count - Self.capacity) }
    }
    public func snapshot() -> String {
        // Copy the bounded ring under lock; formatting/Bundle reads never hold it.
        lock.lock()
        let rows = self.rows
        let errorRows = self.errorRows
        let sequence = self.sequence
        lock.unlock()
        return """
        ChatGPT translation / own-group-deletion safe diagnostics v2
        Local memory only; last 160 events plus 24 retained error summaries; cleared on app restart or manual clear.
        version=\(buildValue("CFBundleShortVersionString")) build=\(buildValue("CFBundleVersion")) run=\(run)
        Controlled app modules only; no raw Telegram/system logs. Crashes are NOT guaranteed captured.
        No automatic upload or cross-restart persistence. Export uses a user-selected Files destination.
        Earlier events overwritten: \(max(0, sequence - rows.count)).
        No OAuth code/token/cookie/API key, callback URL, identity, body or chat text.
        Routes: legacy OAuth models/responses are separate from imported Codex and compatible providers.
        Imported requests use finite protocol/auth_kind/endpoint_class plus header-presence flags; URLs are never logged.
        oauth_refresh_grant uses a refresh-token body, not Authorization or account headers.
        Import/schema/local expiry checks never establish remote identity or service eligibility.
        HTTP 401: authentication; 403: permission/eligibility; 404/405/501: endpoint unsupported; 429: limit.
        These statuses do not prove subscription eligibility. No private-cookie or paid-key fallback.
        accountPlanPermission/permissionGranted only confirm local scope names, never endpoint eligibility.
        HTTP metadata: finite content_type class; declared_bytes=-1 means unknown; received_bytes is observed, not total.
        limit_phase=declared_length rejects before receipt; received_bytes overflow observes cap+1, never returns partial data.
        refreshPolicyBlocked is a local expired-token safeguard; unknown refresh timing is never guessed.
        modelsUnsupportedSchema: catalog is not the supported plan-model schema; fail closed.
        Chat types: 0=unsupported, 1=supergroup, 2=basic group, 3=ordinary private cloud chat.
        Delete modes: 0=only current account, 1=everyone/both; supergroups accept only mode 1.
        excluded=scan records not selected; skipped=deletion-time revalidation skips; pages=completed author-filtered search pages (server search, not all history).
        Group counts: processed=acknowledged IDs (scan/metadata: examined), total=candidates, skipped=revalidation skips.
        batches=acknowledged delete RPC batches, NOT exact deleted-message count.
        Exclusion priority: author (missing/conflicting/non-user), incoming (own but not out), special (nonordinary).
        entry_source=1: native message delete menu. groupResumed=successful read after server wait.
        groupWaiting pending=server wait seconds; groupCancelled/groupFailure pending=possibly-in-flight IDs.
        ---
        """ + "\n" + (rows.isEmpty ? "No events in this app session." : rows.joined(separator: "\n")) + "\nRetained error summaries (up to 24, may duplicate recent events):\n" + errorRows.joined(separator: "\n")
    }
    public func clear() { lock.lock(); defer { lock.unlock() }; rows.removeAll(); errorRows.removeAll(); sequence = 0 }

    static func safeError(_ error: Error) -> String {
        if error is SIWCResponseLimitError { return "response_too_large" }
        if error is CancellationError { return "task_cancelled" }
        if error is DecodingError { return "decode_failed" }
        if let e = error as? SIWCError {
            switch e {
            case .cancelled: return "cancelled"
            case .backgroundCancelled: return "background_cancelled"
            case .authorizationUserCancelled: return "authorization_user_cancelled"
            case .busy: return "busy"
            case .invalidCallback: return "invalid_callback"
            case .denied: return "authorization_denied"
            case .invalidToken: return "invalid_token"
            case .invalidScopes: return "invalid_scopes"
            case .keychain: return "keychain"
            case .network: return "network_security_policy"
            case .http(let status):
                switch status {
                case 401: return "authentication_required"
                case 403: return "permission_or_eligibility_denied"
                case 404, 405, 501: return "endpoint_unsupported"
                case 429: return "rate_or_usage_limit"
                default: return "http_failure"
                }
            case .tooLarge: return "response_too_large"
            case .protocolViolation: return "unsupported_or_invalid_schema"
            case .identityChanged: return "identity_changed"
            case .signedOut: return "signed_out"
            case .planPermissionRequired: return "plan_permission_missing"
            case .invalidModel: return "invalid_model"
            case .consentRequired: return "confirmation_required"
            case .blockedText: return "protected_input_blocked"
            case .failed: return "response_failed"
            case .incomplete: return "response_incomplete"
            case .interrupted: return "response_interrupted"
            case .loopbackUnavailable: return "loopback_unavailable"
            case .browserUnavailable: return "foreground_or_presenter_unavailable"
            case .refreshPolicyUnknown: return "refresh_policy_unknown"
            }
        }
        let e = error as NSError
        if e.domain == NSURLErrorDomain {
            switch e.code {
            case -999: return "url_cancelled"
            case -1001: return "network_timeout"
            case -1009: return "network_offline"
            case -1003: return "dns_failed"
            case -1004: return "connection_failed"
            case -1206 ... -1200: return "tls_security_failed"
            default: return "network_failure"
            }
        }
        return "unclassified_failure"
    }
}
