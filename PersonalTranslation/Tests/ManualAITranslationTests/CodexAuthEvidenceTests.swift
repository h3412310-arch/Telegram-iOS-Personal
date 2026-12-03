import XCTest
import ChatGPTTranslation
@testable import ManualAITranslation

private final class AuthEvidenceMock: TranslationTransport {
    var requests: [URLRequest] = []
    var status = 200
    var payload = Data()
    func send(_ request: URLRequest, maximumBytes: Int) async throws -> (Data, Int) {
        requests.append(request); return (payload, status)
    }
}
final class CodexAuthEvidenceTests: XCTestCase {
    private func json(_ value: Any) throws -> Data { try JSONSerialization.data(withJSONObject: value) }
    private func jwt(_ claims: [String: Any]) throws -> String {
        let body = try json(claims).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        return "synthetic.\(body).signature"
    }
    private func provider() -> ImportedProvider {
        let p = ImportedProvider(id: UUID().uuidString, name: "合成", endpoint: ProviderImport.codexBase, wire: .codex, models: ["synthetic-model"], selectedModel: "synthetic-model")
        ImportedCredentialRegistry.activate(p)
        return p
    }
    func testUnverifiedExpiryOnlyRestrictsAndNeverInfersIdentity() throws {
        let now = Date(timeIntervalSince1970: 1000)
        let stale = try jwt(["exp": 900, "sub": "must-not-route", "https://api.openai.com/auth": ["chatgpt_account_id": "must-not-use"]])
        let old = ImportedSecret(access: stale, refresh: "synthetic-refresh", account: "explicit-account", expiresAt: Date(timeIntervalSince1970: 9000))
        XCTAssertEqual(old.effectiveExpiry, Date(timeIntervalSince1970: 900))
        XCTAssertThrowsError(try old.validateAccess(now: now))
        XCTAssertEqual(old.account, "explicit-account")
        XCTAssertEqual(old.refresh, "synthetic-refresh")
        let earlier = ImportedSecret(access: try jwt(["exp": 9000]), expiresAt: Date(timeIntervalSince1970: 900))
        XCTAssertThrowsError(try earlier.validateAccess(now: now))
        let invalidClaims: [[String: Any]] = [["exp": true], ["exp": "900"], ["exp": -1], ["exp": 253402300800.0], ["sub": "not-an-expiry"]]
        for claims in invalidClaims {
            XCTAssertNil(ImportedSecret.accessExpiry(try jwt(claims)))
        }
        for value in ["opaque-synthetic", "a.%%%.b", "a..b", String(repeating: "a", count: 32769)] {
            XCTAssertNil(ImportedSecret.accessExpiry(value))
        }
    }
    func testAlreadySavedAuthJSONWithoutExpiresAtCannotSendExpiredAccess() async throws {
        let p = provider(), mock = AuthEvidenceMock()
        defer { try? ImportedVault.item(p).clear() }
        // Simulates the old Keychain schema, without source or expiresAt.
        let stale = ImportedSecret(access: try jwt(["exp": 1]), refresh: "synthetic-refresh", account: "synthetic-account")
        try ImportedVault.save(stale, provider: p)
        let client = CodexImportedClient(transport: mock)
        let selection = TranslationSelection(text: "synthetic text", isSecretChat: false, isProtected: false, isEphemeral: false)
        do { _ = try await client.translate(p, selection: selection, target: "中文", confirmed: true); XCTFail("must block") }
        catch { XCTAssertEqual(error as? TranslationFailure, .credentialExpired) }
        XCTAssertTrue(mock.requests.isEmpty)
    }
    func testRefreshWithoutExpiresInStillGuardsReplacementJWTExpiry() async throws {
        let p = provider(), mock = AuthEvidenceMock()
        defer { try? ImportedVault.item(p).clear() }
        try ImportedVault.save(ImportedSecret(access: "synthetic-old", refresh: "synthetic-refresh", account: "synthetic-account", credentialSource: .authJSON), provider: p)
        mock.payload = try json(["access_token": jwt(["exp": 1]), "refresh_token": "synthetic-rotation"])
        let client = CodexImportedClient(transport: mock)
        try await client.refresh(p, confirmed: true)
        XCTAssertEqual(try ImportedVault.read(p).expiryState(), .expired)
        XCTAssertEqual(try ImportedVault.read(p).credentialSource, .authJSON)
        XCTAssertEqual(try ImportedVault.read(p).refresh, "synthetic-rotation")
        do { _ = try await client.models(p, confirmed: true); XCTFail("must block stale replacement") }
        catch { XCTAssertEqual(error as? TranslationFailure, .credentialExpired) }
        XCTAssertEqual(mock.requests.count, 1) // only the explicitly confirmed refresh
    }
    func testFixed401AndRefresh400CodesAreSafeWithoutReplay() async throws {
        let p = provider(), mock = AuthEvidenceMock()
        defer { try? ImportedVault.item(p).clear(); SIWCImportedAuthDiagnostics.shared.clear() }
        let access = "synthetic-private-access", refresh = "synthetic-private-refresh", account = "synthetic-private-account"
        try ImportedVault.save(ImportedSecret(access: access, refresh: refresh, account: account, credentialSource: .kelivo), provider: p)
        let client = CodexImportedClient(transport: mock)
        mock.status = 401
        mock.payload = try json(["error": ["code": "token_expired", "message": "private-server-message"]])
        do { _ = try await client.models(p, confirmed: true); XCTFail("401") }
        catch let failure as CodexAuthorizationFailure {
            XCTAssertEqual(failure.code, .tokenExpired)
            XCTAssertTrue(failure.guidance.contains("手动刷新一次"))
        }
        XCTAssertEqual(mock.requests.count, 1)
        mock.status = 400
        mock.payload = try json(["error": "invalid_grant", "error_description": "private-server-message"])
        do { try await client.refresh(p, confirmed: true); XCTFail("400") }
        catch let failure as CodexAuthorizationFailure {
            XCTAssertEqual(failure.code, .invalidGrant)
            XCTAssertTrue(failure.guidance.contains("重新登录"))
        }
        XCTAssertEqual(mock.requests.count, 2)
        XCTAssertEqual(try ImportedVault.read(p).access, access)
        XCTAssertEqual(try ImportedVault.read(p).refresh, refresh)
        let report = SIWCImportedAuthDiagnostics.shared.snapshot()
        for forbidden in [access, refresh, account, "private-server-message", "https://", "Bearer"] { XCTAssertFalse(report.contains(forbidden)) }
        for expected in ["source=kelivo", "binding=provider_endpoint", "endpoint=oauth_refresh", "code=invalid_grant", "code=token_expired"] { XCTAssertTrue(report.contains(expected)) }
    }
    func testAuthCodeWhitelistNeverUsesMessageOrUnknownCode() throws {
        for code in SIWCAuthCode.allCases {
            XCTAssertEqual(SIWCAuthCode.classify(try json(["error": ["code": code.rawValue]])), code)
        }
        for body in [["error": ["code": "private-user-token", "message": "token_expired"]], ["message": "refresh_token_reused"]] as [[String: Any]] {
            XCTAssertEqual(SIWCAuthCode.classify(try json(body)), .unknown)
        }
        XCTAssertEqual(SIWCAuthCode.classify(Data(repeating: 1, count: 16385)), .unknown)
        let diagnostics = SIWCImportedAuthDiagnostics()
        for _ in 0..<40 { diagnostics.record(.rejected, endpoint: .codexResponses, source: .legacy, expiry: .unknown, refreshPresent: true) }
        XCTAssertEqual(diagnostics.snapshot().components(separatedBy: "\n").count, 33)
        diagnostics.clear()
        XCTAssertFalse(diagnostics.snapshot().contains("auth phase="))
    }
}
