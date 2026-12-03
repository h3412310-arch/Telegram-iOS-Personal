import XCTest
import ChatGPTTranslation
@testable import ManualAITranslation

private final class ImportedMock: TranslationTransport {
    var requests: [URLRequest] = []
    var status = 200
    var payload = Data()
    func send(_ request: URLRequest, maximumBytes: Int) async throws -> (Data, Int) {
        requests.append(request); return (payload, status)
    }
}
// Synthetic transport: immediate by default; an onSend hook holds one response
// until resume(), so stale-session and single-flight checks are deterministic.
private final class RaceMock: TranslationTransport {
    var payload = Data()
    var onSend: (() -> Void)?
    private let lock = NSLock()
    private var pending: CheckedContinuation<Void, Never>?
    func send(_ request: URLRequest, maximumBytes: Int) async throws -> (Data, Int) {
        let response = payload
        if let onSend = onSend {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                lock.lock(); pending = continuation; lock.unlock()
                onSend()
            }
        }
        return (response, 200)
    }
    func resume() {
        lock.lock(); let continuation = pending; pending = nil; lock.unlock()
        continuation?.resume()
    }
}
final class ProviderImportTests: XCTestCase {
    #if os(iOS)
    func testNativeCopyReaderSyntheticJSONAndZIPWithoutSecurityScope() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let auth = directory.appendingPathComponent("SENSITIVE-local-file.JSON")
        try json(["auth_mode": "apikey", "OPENAI_API_KEY": "synthetic-copy-key"]).write(to: auth)
        let preview = try ProviderImportFileReader.readPreview(auth).get()
        XCTAssertEqual(preview.providers.count, 1)
        XCTAssertEqual(preview.providers[0].secret.access, "synthetic-copy-key")
        let zip = directory.appendingPathComponent("SENSITIVE-backup.zip")
        try XCTUnwrap(Data(base64Encoded: SyntheticImportFixtures.good)).write(to: zip)
        XCTAssertEqual(try ProviderImportFileReader.readPreview(zip).get().providers.count, 3)
        let diagnostics = ChatGPTServices.authorization.diagnostics.snapshot()
        for forbidden in ["SENSITIVE-local-file", "SENSITIVE-backup", "synthetic-copy-key", directory.path] {
            XCTAssertFalse(diagnostics.contains(forbidden))
        }
        for stage in ["providerImportReadStart", "providerImportReadSucceeded", "providerImportParseStart"] {
            XCTAssertTrue(diagnostics.contains(stage))
        }
    }
    func testNativeReaderFailureCategoriesAndBoundedRead() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        func failure(_ name: String, _ data: Data?, _ expected: SIWCProviderImportFailure) throws {
            let url = directory.appendingPathComponent(name)
            if let data = data { try data.write(to: url) }
            switch ProviderImportFileReader.readPreview(url) {
            case .failure(let error): XCTAssertEqual(error, expected)
            case .success: XCTFail("Must reject the synthetic invalid input")
            }
        }
        try failure("not-a-backup.ipa", Data([1]), .selection)
        try failure("missing.json", nil, .read)
        try failure("empty.json", Data(), .size)
        try failure("large.zip", Data(repeating: 0, count: BoundedKelivoZIP.maximum + 1), .size)
        try failure("corrupt.zip", Data([1, 2, 3]), .archive)
        try failure("invalid.json", Data("not JSON".utf8), .schema)
        try failure("unknown.json", json(["auth_mode": "unknown"]), .unsupported)
    }
    #endif

    private func json(_ object: Any) throws -> Data { try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) }
    private func provider(_ wire: ImportedProtocol = .codex) -> ImportedProvider {
        let p = ImportedProvider(id: UUID().uuidString, name: "合成供应商", endpoint: wire == .codex ? ProviderImport.codexBase : "https://synthetic.invalid/v1/responses", wire: wire, models: ["synthetic-model"], selectedModel: "synthetic-model")
        ImportedCredentialRegistry.activate(p)
        return p
    }
    private var secret: ImportedSecret { ImportedSecret(access: "synthetic-access-token", refresh: "synthetic-refresh-token", account: "synthetic-account") }
    func testCodexAuthModesAndUnknownAuthoritiesFailClosed() throws {
        let tokens: [String: Any] = ["id_token": "synthetic-id", "access_token": "synthetic-access", "refresh_token": "synthetic-refresh", "account_id": "synthetic-account"]
        let preview = try ProviderImport.parse(json(["auth_mode": "chatgpt", "tokens": tokens]), zip: false)
        XCTAssertEqual(preview.providers.count, 1); XCTAssertEqual(preview.providers[0].metadata.wire, .codex)
        XCTAssertTrue(preview.providers[0].metadata.models.isEmpty)
        for mode in ["chatgptAuthTokens", "headers", "agentIdentity", "personalAccessToken", "unknown"] {
            XCTAssertThrowsError(try ProviderImport.parse(json(["auth_mode": mode, "tokens": tokens]), zip: false))
        }
        var other = tokens; other["oauth_provenance"] = ["issuer": "https://other.invalid", "client_id": CodexImportedClient.clientID]
        XCTAssertThrowsError(try ProviderImport.parse(json(["tokens": other]), zip: false))
        var invalid = tokens; invalid["access_token"] = "synthetic\r\nheader"
        XCTAssertThrowsError(try ProviderImport.parse(json(["tokens": invalid]), zip: false))
    }
    func testAPIKeyModeSeparateFromCodex() throws {
        let p = try ProviderImport.parse(json(["auth_mode": "apikey", "OPENAI_API_KEY": "synthetic-key"]), zip: false)
        XCTAssertEqual(p.providers[0].metadata.wire, .chatCompletions)
        XCTAssertNil(p.providers[0].secret.refresh)
        let metadata = String(decoding: try JSONEncoder().encode(p.providers[0].metadata), as: UTF8.self)
        XCTAssertFalse(metadata.contains("synthetic-key")); XCTAssertFalse(metadata.contains("access"))
    }
    func testArchiveSafetyAndKelivoClassification() throws {
        let bytes = try XCTUnwrap(Data(base64Encoded: SyntheticImportFixtures.good))
        let p = try ProviderImport.parse(bytes, zip: true)
        XCTAssertEqual(p.providers.count, 3)
        XCTAssertEqual(p.providers.map(\.metadata.wire), [.chatCompletions, .responses, .codex])
        XCTAssertEqual(p.providers[0].metadata.models, ["synthetic-a"])
        XCTAssertEqual(p.providers[1].metadata.endpoint, "https://relay.invalid/v1/responses")
        XCTAssertEqual(p.skipped[.unknownOAuth], 1); XCTAssertEqual(p.skipped[.nativeProtocol], 1)
        XCTAssertEqual(p.skipped[.customRouting], 1)
        for bad in [SyntheticImportFixtures.duplicate, SyntheticImportFixtures.traversal, SyntheticImportFixtures.bomb] {
            XCTAssertThrowsError(try BoundedKelivoZIP.files(XCTUnwrap(Data(base64Encoded: bad))))
        }
        var corrupt = bytes; corrupt[40] ^= 1
        XCTAssertThrowsError(try BoundedKelivoZIP.files(corrupt))
        XCTAssertThrowsError(try BoundedKelivoZIP.files(Data(repeating: 0, count: 2_097_153)))
        XCTAssertThrowsError(try BoundedKelivoZIP.files(bytes.dropLast()))
    }
    func testKelivoSavedEndpointsAndModelRoutingContracts() throws {
        let bytes = try XCTUnwrap(Data(base64Encoded: SyntheticImportFixtures.reuseContracts))
        let p = try ProviderImport.parse(bytes, zip: true)
        XCTAssertEqual(p.providers.count, 6)
        XCTAssertEqual(p.providers.map(\.metadata.endpoint), [
            "https://synthetic.invalid/chat/completions",
            "https://synthetic.invalid/responses",
            "https://synthetic.invalid/v1/chat/completions",
            "https://synthetic.invalid/proxy/v7/chat/completions",
            "https://synthetic.invalid/chat/completions",
            "https://synthetic.invalid/chat/completions"
        ])
        XCTAssertEqual(p.skipped[.modelRouting], 4) // alias, headers, body, protocol: never silently discarded
        XCTAssertEqual(p.skipped[.invalidEndpoint], 1) // malformed active override
        XCTAssertEqual(p.providers.last?.metadata.models, ["synthetic-model"]) // disabled alias is not sent
        XCTAssertEqual(p.providers[1].metadata.wire, .responses)
        XCTAssertEqual(p.providers[4].metadata.selectedModel, "synthetic-model") // harmless presentation remains usable
    }
    func testDescriptor45AndExtraEntriesAreSafeKelivoVariants() throws {
        for encoded in [SyntheticImportFixtures.descriptor45, SyntheticImportFixtures.extendedZIP] {
            let bytes = try XCTUnwrap(Data(base64Encoded: encoded))
            XCTAssertEqual(try BoundedKelivoZIP.files(bytes).count, 2)
            XCTAssertEqual(try ProviderImport.parse(bytes, zip: true).providers.count, 3)
        }
        for (encoded, reason) in [(SyntheticImportFixtures.badDescriptor, SIWCArchiveFailure.descriptor),
                                  (SyntheticImportFixtures.badCRC, .crc), (SyntheticImportFixtures.zip64Sentinel, .zip64)] {
            XCTAssertThrowsError(try BoundedKelivoZIP.files(XCTUnwrap(Data(base64Encoded: encoded)))) {
                XCTAssertEqual(($0 as? KelivoArchiveError)?.reason, reason)
            }
        }
    }
    func testKnownExpiredAccessSendsNothingButExplicitRefreshCanRecover() async throws {
        let p = provider(), mock = ImportedMock(); defer { try? ImportedVault.item(p).clear() }
        var old = secret; old.expiresAt = Date(timeIntervalSince1970: 1)
        try ImportedVault.save(old, provider: p)
        let client = CodexImportedClient(transport: mock)
        do { _ = try await client.models(p, confirmed: true); XCTFail("expired") }
        catch { XCTAssertEqual(error as? TranslationFailure, .credentialExpired) }
        XCTAssertTrue(mock.requests.isEmpty)
        mock.status = 401; mock.payload = Data("synthetic-private-error".utf8)
        do { try await client.refresh(p, confirmed: true); XCTFail("401") }
        catch { XCTAssertEqual(error as? TranslationFailure, .unauthorized) }
        XCTAssertEqual(mock.requests.count, 1)
        XCTAssertEqual(try ImportedVault.read(p).access, old.access)
        XCTAssertEqual(try ImportedVault.read(p).expiresAt, old.expiresAt)
        mock.status = 200
        mock.payload = try json(["access_token": "synthetic-new-access", "expires_in": 3600, "token_type": "Bearer"])
        try await client.refresh(p, confirmed: true)
        XCTAssertTrue(try XCTUnwrap(ImportedVault.read(p).expiresAt) > Date())
        XCTAssertEqual(try ImportedVault.read(p).refresh, old.refresh)
        let logs = ChatGPTServices.authorization.diagnostics.snapshot()
        XCTAssertTrue(logs.contains("endpoint_class=oauth_refresh"))
        XCTAssertTrue(logs.contains("auth_kind=oauth_refresh_grant"))
        XCTAssertTrue(logs.contains("safe_error=authentication_required"))
        for value in [old.access, "synthetic-private-error", "synthetic-new-access"] { XCTAssertFalse(logs.contains(value)) }
    }
    func testExplicitRefreshRotatesPairTogetherWithoutIDTokenIdentity() async throws {
        let p = provider(), mock = ImportedMock(); defer { try? ImportedVault.item(p).clear() }
        try ImportedVault.save(secret, provider: p)
        let client = CodexImportedClient(transport: mock)
        mock.payload = try json(["access_token": "synthetic-rotated-access", "refresh_token": "synthetic-rotated-refresh", "id_token": "synthetic-not-identity", "token_type": "Bearer", "expires_in": 3600])
        try await client.refresh(p, confirmed: true)
        let rotated = try ImportedVault.read(p)
        XCTAssertEqual(rotated.access, "synthetic-rotated-access")
        XCTAssertEqual(rotated.refresh, "synthetic-rotated-refresh")
        XCTAssertEqual(rotated.account, secret.account)
        mock.payload = try json(["access_token": "synthetic-partial-access", "refresh_token": 42])
        do { try await client.refresh(p, confirmed: true); XCTFail("Malformed rotation must not partially save") }
        catch { XCTAssertEqual(error as? TranslationFailure, .invalidResponse) }
        XCTAssertEqual(try ImportedVault.read(p).access, rotated.access)
        XCTAssertEqual(try ImportedVault.read(p).refresh, rotated.refresh)
        XCTAssertEqual(mock.requests.count, 2)
    }
    func testMissingAccountIsNotSentAndHTTPClassesDoNotCollapse() async throws {
        let p = provider(), mock = ImportedMock(); defer { try? ImportedVault.item(p).clear() }
        var missing = secret; missing.account = nil
        try ImportedVault.save(missing, provider: p)
        let client = CodexImportedClient(transport: mock)
        do { _ = try await client.models(p, confirmed: true); XCTFail("missing account") }
        catch { XCTAssertEqual(error as? TranslationFailure, .missingKey) }
        XCTAssertTrue(mock.requests.isEmpty)
        try ImportedVault.save(secret, provider: p)
        for (status, expected) in [(401, TranslationFailure.unauthorized), (403, .forbidden), (404, .endpointUnsupported), (429, .rateLimited), (503, .server)] {
            mock.status = status
            do { _ = try await client.models(p, confirmed: true); XCTFail("HTTP class") }
            catch { XCTAssertEqual(error as? TranslationFailure, expected) }
        }
        XCTAssertEqual(mock.requests.count, 5) // one attempt each, never replay/fallback
        XCTAssertEqual(mock.requests[0].value(forHTTPHeaderField: "Authorization"), "Bearer synthetic-access-token")
    }
    func testVaultIsolationIncludesProviderAndEndpoint() throws {
        let a = provider(), b = provider()
        defer { try? ImportedVault.item(a).clear(); try? ImportedVault.item(b).clear() }
        try ImportedVault.save(secret, provider: a)
        XCTAssertEqual(try ImportedVault.read(a).access, secret.access)
        XCTAssertThrowsError(try ImportedVault.read(b))
        let moved = ImportedProvider(id: a.id, name: a.name, endpoint: "https://evil.invalid", wire: .codex, models: [], selectedModel: "")
        XCTAssertThrowsError(try ImportedVault.read(moved))
        let large = ImportedSecret(access: String(repeating: "a", count: 16000), refresh: String(repeating: "b", count: 16000), account: "synthetic")
        try ImportedVault.save(large, provider: a)
        XCTAssertEqual(try ImportedVault.read(a).access.count, 16000)
    }
    func testCodexModelsRequestUsesOnlyFixedHostAndSupportedSchema() async throws {
        let p = provider(), mock = ImportedMock(); defer { try? ImportedVault.item(p).clear() }
        try ImportedVault.save(secret, provider: p)
        mock.payload = try json(["models": [["slug": "synthetic-model", "visibility": "list"], ["slug": "hidden", "visibility": "hide"]]])
        let client = CodexImportedClient(transport: mock)
        let models = try await client.models(p, confirmed: true)
        XCTAssertEqual(models, ["synthetic-model"])
        XCTAssertEqual(mock.requests.count, 1)
        let r = try XCTUnwrap(mock.requests.first)
        XCTAssertEqual(r.url?.absoluteString, ProviderImport.codexBase+"/models?client_version="+CodexImportedClient.clientVersion)
        XCTAssertEqual(r.value(forHTTPHeaderField: "ChatGPT-Account-Id"), "synthetic-account")
        mock.payload = try json(["data": [["id": "not-plan-proof"]]])
        do { _ = try await client.models(p, confirmed: true); XCTFail("must reject") } catch {}
        XCTAssertEqual(mock.requests.count, 2)
    }
    func testConsentProtectionAndCodex401NeverReplayOrFallback() async throws {
        let p = provider(), mock = ImportedMock(), client = CodexImportedClient(transport: ImportedMock())
        let selection = TranslationSelection(text: "synthetic text", isSecretChat: false, isProtected: false, isEphemeral: false)
        do { _ = try await client.translate(p, selection: selection, target: "中文", confirmed: false); XCTFail("consent") } catch {}
        XCTAssertTrue(mock.requests.isEmpty)
        try ImportedVault.save(secret, provider: p); defer { try? ImportedVault.item(p).clear() }
        let tested = CodexImportedClient(transport: mock)
        let protected = TranslationSelection(text: "synthetic protected", isSecretChat: false, isProtected: true, isEphemeral: false)
        do { _ = try await tested.translate(p, selection: protected, target: "中文", confirmed: true); XCTFail("privacy") } catch {}
        XCTAssertTrue(mock.requests.isEmpty)
        mock.status = 401; mock.payload = Data("synthetic-secret-error-text".utf8)
        do { _ = try await tested.translate(p, selection: selection, target: "中文", confirmed: true); XCTFail("401") }
        catch { XCTAssertEqual(error as? TranslationFailure, .unauthorized) }
        XCTAssertEqual(mock.requests.count, 1)
        XCTAssertEqual(mock.requests[0].url?.absoluteString, ProviderImport.codexBase+"/responses")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(mock.requests[0].httpBody)) as? [String: Any])
        XCTAssertEqual(body["store"] as? Bool, false); XCTAssertEqual(body["stream"] as? Bool, true)
        XCTAssertEqual(body["model"] as? String, "synthetic-model")
        let logs = ChatGPTServices.authorization.diagnostics.snapshot()
        for sensitive in ["synthetic-access-token", "synthetic-account", "synthetic text", "synthetic-secret-error-text", "https://"] { XCTAssertFalse(logs.contains(sensitive)) }
        XCTAssertTrue(logs.contains("api_error=unauthorized"))
    }
    func testManualRefreshUsesOfficialJSONGrantAndPersistsRotationOnce() async throws {
        let p = provider(), mock = ImportedMock(); defer { try? ImportedVault.item(p).clear() }
        try ImportedVault.save(secret, provider: p)
        mock.payload = try json(["access_token": "synthetic-next-access", "refresh_token": "synthetic-next-refresh", "id_token": "not-trusted-as-identity"])
        let client = CodexImportedClient(transport: mock)
        try await client.refresh(p, confirmed: true)
        XCTAssertEqual(mock.requests.count, 1)
        XCTAssertEqual(mock.requests[0].url?.absoluteString, "https://auth.openai.com/oauth/token")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(mock.requests[0].httpBody)) as? [String: String])
        XCTAssertEqual(body, ["grant_type": "refresh_token", "client_id": CodexImportedClient.clientID, "refresh_token": "synthetic-refresh-token"])
        XCTAssertNil(mock.requests[0].value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(try ImportedVault.read(p).refresh, "synthetic-next-refresh")
        XCTAssertEqual(try ImportedVault.read(p).account, "synthetic-account")
        mock.status = 401
        do { try await client.refresh(p, confirmed: true); XCTFail("reject") } catch {}
        XCTAssertEqual(mock.requests.count, 2)
        XCTAssertEqual(try ImportedVault.read(p).refresh, "synthetic-next-refresh")
    }
    func testRefreshWrongTokenKindDoesNotReplaceStoredCredentials() async throws {
        let p = provider(), mock = ImportedMock(); defer { try? ImportedVault.item(p).clear() }
        try ImportedVault.save(secret, provider: p)
        mock.payload = try json(["access_token": "synthetic-id-token-not-access", "refresh_token": "synthetic-rotated", "token_type": "id_token"])
        do { try await CodexImportedClient(transport: mock).refresh(p, confirmed: true); XCTFail("wrong token type") }
        catch { XCTAssertEqual(error as? TranslationFailure, .invalidResponse) }
        XCTAssertEqual(mock.requests.count, 1)
        XCTAssertEqual(try ImportedVault.read(p).access, secret.access)
        XCTAssertEqual(try ImportedVault.read(p).refresh, secret.refresh)
        XCTAssertFalse(ChatGPTServices.authorization.diagnostics.snapshot().contains("synthetic-id-token-not-access"))
    }
    func testCrossClientRefreshRequiresSameSessionAndRevision() async throws {
        let p = provider(), first = RaceMock(), second = RaceMock()
        defer { try? ImportedVault.item(p).clear() }
        try ImportedVault.save(secret, provider: p)
        first.payload = try json(["access_token": "synthetic-old-refresh-access", "refresh_token": "synthetic-old-refresh-token", "token_type": "Bearer"])
        second.payload = try json(["access_token": "synthetic-new-session-access", "refresh_token": "synthetic-new-session-token", "token_type": "Bearer"])
        let oldClient = CodexImportedClient(transport: first), newClient = CodexImportedClient(transport: second)
        let started = expectation(description: "old refresh suspended")
        first.onSend = { started.fulfill() }
        let old = Task { try await oldClient.refresh(p, confirmed: true) }
        await fulfillment(of: [started], timeout: 2)
        ImportedCredentialRegistry.invalidate(p)
        try ImportedVault.item(p).clear()
        ImportedCredentialRegistry.activate(p)
        var replacement = secret; replacement.access = "synthetic-replacement-access"; replacement.refresh = "synthetic-replacement-refresh"
        try ImportedVault.save(replacement, provider: p)
        first.resume()
        do { try await old.value; XCTFail("deleted session must not commit") }
        catch { XCTAssertEqual(error as? ImportedCredentialFailure, .staleSession) }
        XCTAssertEqual(try ImportedVault.read(p).access, replacement.access)
        XCTAssertEqual(try ImportedVault.read(p).refresh, replacement.refresh)
        try await newClient.refresh(p, confirmed: true)
        XCTAssertEqual(try ImportedVault.read(p).access, "synthetic-new-session-access")
        XCTAssertEqual(try ImportedVault.read(p).refresh, "synthetic-new-session-token")
        second.payload = try json(["access_token": "synthetic-must-not-replace", "token_type": "Bearer"])
        let overlap = expectation(description: "second refresh suspended")
        second.onSend = { overlap.fulfill() }
        let held = Task { try await newClient.refresh(p, confirmed: true) }
        await fulfillment(of: [overlap], timeout: 2)
        do { try await CodexImportedClient(transport: second).refresh(p, confirmed: true); XCTFail("same incarnation cannot refresh twice") }
        catch { XCTAssertEqual(error as? ImportedCredentialFailure, .refreshInProgress) }
        second.resume()
        try await held.value
        XCTAssertEqual(try ImportedVault.read(p).access, "synthetic-must-not-replace")
        let logs = ChatGPTServices.authorization.diagnostics.snapshot()
        for secretValue in ["synthetic-old-refresh-access", "synthetic-new-session-token", "synthetic-replacement-refresh", "synthetic-must-not-replace"] {
            XCTAssertFalse(logs.contains(secretValue))
        }
    }
    func testResponsesCompletionAndTruncationAreNotConfused() throws {
        let valid: [String: Any] = ["status": "completed", "output": [["type": "message", "content": [["type": "output_text", "text": "合成译文"]]]]]
        XCTAssertEqual(try CodexImportedClient.responseText(json(valid)), "合成译文")
        var partial = valid; partial["status"] = "incomplete"
        XCTAssertThrowsError(try CodexImportedClient.responseText(json(partial)))
        let sse = Data("data: {\"type\":\"response.output_text.delta\",\"delta\":\"合成译文\"}\n\ndata: {\"type\":\"response.completed\",\"response\":{\"status\":\"completed\"}}\n\n".utf8)
        XCTAssertEqual(try ResponsesSSE.translation(sse), "合成译文")
        XCTAssertThrowsError(try ResponsesSSE.translation(sse.dropLast()))
    }
}
