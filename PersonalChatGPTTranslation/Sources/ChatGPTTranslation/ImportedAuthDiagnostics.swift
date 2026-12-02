import Foundation

// Separate finite-schema ring so auth evidence can be exported without touching
// the shared assistant/deletion diagnostic event implementation.
public enum SIWCAuthCredentialSource: String, Codable { case authJSON = "auth_json", kelivo, legacy = "legacy_unknown" }
public enum SIWCAuthExpiry: String { case unknown, usable, expired }
public enum SIWCAuthCode: String, CaseIterable {
    case unknown, invalidAPIKey = "invalid_api_key", invalidToken = "invalid_token", tokenExpired = "token_expired"
    case invalidGrant = "invalid_grant", refreshExpired = "refresh_token_expired", refreshReused = "refresh_token_reused"
    case refreshInvalidated = "refresh_token_invalidated", refreshInvalid = "refresh_token_invalid"
    public static func classify(_ data: Data) -> Self {
        guard data.count <= 16_384,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .unknown }
        let nested = root["error"] as? [String: Any]
        let code = nested?["code"] as? String ?? root["code"] as? String ?? root["error"] as? String
        guard let code, code.utf8.count <= 64 else { return .unknown }
        return Self(rawValue: code.lowercased()) ?? .unknown
    }
}
public enum SIWCAuthPhase: String { case request, rejected, locallyBlocked = "locally_blocked", refreshSaved = "refresh_saved" }
public final class SIWCImportedAuthDiagnostics {
    public static let shared = SIWCImportedAuthDiagnostics()
    private let lock = NSLock()
    private var rows: [String] = []
    public init() {}
    // All parameters are closed enums/booleans, never server strings, IDs or JWTs.
    public func record(_ phase: SIWCAuthPhase, endpoint: SIWCImportedEndpoint, source: SIWCAuthCredentialSource,
                       expiry: SIWCAuthExpiry, refreshPresent: Bool, authorizationPresent: Bool = false,
                       accountPresent: Bool = false, code: SIWCAuthCode = .unknown) {
        let row = "auth phase=\(phase.rawValue) endpoint=\(endpoint.rawValue) source=\(source.rawValue) binding=provider_endpoint expiry=\(expiry.rawValue) refresh_present=\(refreshPresent ? 1 : 0) authorization_present=\(authorizationPresent ? 1 : 0) account_present=\(accountPresent ? 1 : 0) code=\(code.rawValue)"
        lock.lock(); defer { lock.unlock() }
        rows.append(row)
        if rows.count > 32 { rows.removeFirst(rows.count - 32) }
    }
    public func snapshot() -> String {
        lock.lock(); defer { lock.unlock() }
        return "Imported auth evidence (last 32, memory only). Unknown code is not proof of credential failure. Expiry is a local no-send hint, not verified identity. No automatic refresh/replay/fallback.\n" + rows.joined(separator: "\n")
    }
    public func clear() { lock.lock(); defer { lock.unlock() }; rows.removeAll() }
}
