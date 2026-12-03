import Foundation
import CoreFoundation
import Combine
import Security
import ChatGPTTranslation

public enum ImportFailure: Error { case archive, schema, unsupported, storage }
public enum ImportedProtocol: String, Codable { case chatCompletions, responses, codex }
public enum ImportSkip: String, CaseIterable {
    case nativeProtocol = "原生协议未实现（Anthropic / Gemini / Vertex）"
    case unknownOAuth = "未知或未支持的 OAuth，未当作 Codex"
    case customRouting = "自定义头、请求体、代理或多密钥配置暂不支持"
    case invalidEndpoint = "地址、凭据或字段结构不受支持"
    case disabled = "供应商已停用"
    case modelRouting = "模型别名、协议或自定义请求覆盖暂不支持"
    var diagnostic: SIWCImportSkipReason {
        switch self {
        case .nativeProtocol: return .nativeProtocol
        case .unknownOAuth: return .unknownOAuth
        case .customRouting: return .customRouting
        case .invalidEndpoint: return .invalidEndpoint
        case .disabled: return .disabled
        case .modelRouting: return .modelRouting
        }
    }
}
public struct ImportedProvider: Codable, Identifiable, Equatable {
    public let id: String
    public let name: String
    public let endpoint: String
    public let wire: ImportedProtocol
    public var models: [String]
    public var selectedModel: String
}
// Credentials never enter UserDefaults, preview text or Codable provider metadata.
struct ImportedSecret: Codable {
    var access: String
    var refresh: String?
    var account: String?
    // Local expiry metadata is only a conservative no-send safeguard, never identity/eligibility proof.
    var expiresAt: Date? = nil
    var credentialSource: SIWCAuthCredentialSource? = nil
    // Unverified exp is used ONLY to refuse a stale access token, never to infer
    // identity, plan, account routing, refresh authority or remote eligibility.
    // Official Codex proactively checks access-token exp; auth.json and refresh
    // responses need not contain expires_in. Also repairs already-saved imports.
    static func accessExpiry(_ access: String) -> Date? {
        guard access.utf8.count <= 32768 else { return nil }
        let parts = access.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, !parts[0].isEmpty, !parts[2].isEmpty, parts[1].utf8.count <= 16384,
              parts[1].utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95 }) else { return nil }
        var payload = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.utf8.count % 4) % 4)
        guard let bytes = Data(base64Encoded: payload), bytes.count <= 12288,
              let object = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let number = object["exp"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let seconds = number.doubleValue
        guard seconds.isFinite, seconds > 0, seconds <= 253402300799 else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }
    var effectiveExpiry: Date? {
        switch (expiresAt, Self.accessExpiry(access)) {
        case let (a?, b?): return min(a, b)
        case let (a?, nil): return a
        case let (nil, b?): return b
        default: return nil
        }
    }
    func expiryState(now: Date = Date()) -> SIWCAuthExpiry {
        guard let expiry = effectiveExpiry else { return .unknown }
        return expiry <= now.addingTimeInterval(30) ? .expired : .usable
    }
    func validateAccess(now: Date = Date()) throws {
        if expiryState(now: now) == .expired { throw TranslationFailure.credentialExpired }
    }
}
struct PendingProvider {
    let metadata: ImportedProvider
    let secret: ImportedSecret
}
struct ImportPreview {
    var providers: [PendingProvider] = []
    var skipped: [ImportSkip: Int] = [:]
    var modelCount: Int { providers.reduce(0) { $0 + $1.metadata.models.count } }
}

enum ProviderImport {
    static let codexBase = "https://chatgpt.com/backend-api/codex"
    static func printable(_ s: String, maximum: Int = 32768) -> Bool {
        !s.isEmpty && s.utf8.count <= maximum && s.unicodeScalars.allSatisfy { (33...126).contains($0.value) }
    }
    static func model(_ s: String) -> Bool { printable(s, maximum: 128) }
    static func parse(_ data: Data, zip: Bool) throws -> ImportPreview {
        guard data.count <= BoundedKelivoZIP.maximum else { throw ImportFailure.schema }
        if zip {
            let files = try BoundedKelivoZIP.files(data)
            guard let manifest = files["manifest.json"],
                  (try JSONSerialization.jsonObject(with: manifest)) is [String: Any],
                  let settings = files["settings.json"],
                  let root = try JSONSerialization.jsonObject(with: settings) as? [String: Any],
                  let encoded = root["provider_configs_v1"] as? String,
                  let bytes = encoded.data(using: .utf8), bytes.count <= BoundedKelivoZIP.maximum,
                  let configs = try JSONSerialization.jsonObject(with: bytes) as? [String: Any], configs.count <= 64
            else { throw ImportFailure.schema }
            var preview = ImportPreview()
            // Honor ordering only when it is a bounded list of provider IDs; never use names as credential keys.
            var order = root["providers_order_v1"] as? [String] ?? []
            if let encodedOrder = root["providers_order_v1"] as? String,
               let orderData = encodedOrder.data(using: .utf8),
               let decoded = try? JSONSerialization.jsonObject(with: orderData) as? [String] { order = decoded }
            guard order.count <= 64 else { throw ImportFailure.schema }
            var seen = Set<String>()
            for id in order + configs.keys.sorted() where seen.insert(id).inserted {
                guard let raw = configs[id] as? [String: Any] else { throw ImportFailure.schema }
                do { preview.providers.append(try kelivo(raw, ordinal: preview.providers.count+1)) }
                catch let reason as ImportSkipError { preview.skipped[reason.reason, default: 0] += 1 }
            }
            return preview
        }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ImportFailure.schema }
        if let value = root["auth_mode"], !(value is NSNull), !(value is String) { throw ImportFailure.schema }
        let mode = root["auth_mode"] as? String
        if mode == "apikey" || (mode == nil && root["tokens"] == nil && root["OPENAI_API_KEY"] is String) {
            guard let key = root["OPENAI_API_KEY"] as? String, printable(key, maximum: 4096) else { throw ImportFailure.schema }
            return ImportPreview(providers: [pending(name: "OpenAI API（导入）", endpoint: "https://api.openai.com/v1/chat/completions", wire: .chatCompletions, models: [], secret: ImportedSecret(access: key))])
        }
        guard mode == nil || mode == "chatgpt", let tokens = root["tokens"] as? [String: Any],
              let access = tokens["access_token"] as? String, printable(access),
              let refresh = tokens["refresh_token"] as? String, printable(refresh),
              let account = tokens["account_id"] as? String, printable(account, maximum: 256),
              let idToken = tokens["id_token"] as? String, printable(idToken) else { throw ImportFailure.unsupported }
        if let provenance = tokens["oauth_provenance"] as? [String: Any] {
            guard provenance["issuer"] as? String == "https://auth.openai.com",
                  provenance["client_id"] as? String == CodexImportedClient.clientID else { throw ImportFailure.unsupported }
        }
        return ImportPreview(providers: [pending(name: "Codex 官方授权（导入）", endpoint: codexBase, wire: .codex, models: [], secret: ImportedSecret(access: access, refresh: refresh, account: account, credentialSource: .authJSON))])
    }
    private struct ImportSkipError: Error { let reason: ImportSkip }
    private static func reject(_ reason: ImportSkip) throws -> Never { throw ImportSkipError(reason: reason) }
    private static func pending(name: String, endpoint: String, wire: ImportedProtocol, models: [String], secret: ImportedSecret) -> PendingProvider {
        PendingProvider(metadata: ImportedProvider(id: UUID().uuidString, name: name, endpoint: endpoint, wire: wire, models: models, selectedModel: models.first ?? ""), secret: secret)
    }
    private static func kelivo(_ raw: [String: Any], ordinal: Int) throws -> PendingProvider {
        if raw["enabled"] as? Bool == false { try reject(.disabled) }
        guard let type = raw["providerType"] as? String else { try reject(.invalidEndpoint) }
        if let value = raw["oauthProvider"], !(value is NSNull), !(value is String) { try reject(.invalidEndpoint) }
        let oauth = raw["oauthProvider"] as? String ?? ""
        if !oauth.isEmpty && oauth != "chatgpt" { try reject(.unknownOAuth) }
        if type != "openai" { try reject(.nativeProtocol) }
        func nonemptyValue(_ value: Any?) -> Bool {
            guard let v = value, !(v is NSNull) else { return false }
            if let s = v as? String { return !s.isEmpty }
            if let a = v as? [Any] { return !a.isEmpty }
            if let d = v as? [String: Any] { return !d.isEmpty }
            return true
        }
        func nonempty(_ key: String) -> Bool { nonemptyValue(raw[key]) }
        if raw["proxyEnabled"] as? Bool == true || raw["multiKeyEnabled"] as? Bool == true ||
            raw["vertexAI"] as? Bool == true || nonempty("customHeaders") || nonempty("customBody") ||
            nonempty("apiKeys") || nonempty("serviceAccountJson") { try reject(.customRouting) }
        guard let base = raw["baseUrl"] as? String,
              let inputModels = raw["models"] as? [String], inputModels.count <= 1024,
              inputModels.allSatisfy(model),
              let disabled = raw["disabledModels"] as? [String], disabled.count <= 1024 else { try reject(.invalidEndpoint) }
        let disabledSet = Set(disabled)
        var seen = Set<String>()
        let models = inputModels.filter { !disabledSet.contains($0) && seen.insert($0).inserted }
        // Kelivo f622e5f: modelOverrides.apiModelId and headers/body affect the wire request,
        // not just presentation. Never silently send a logical alias or discard required headers.
        if let value = raw["modelOverrides"], !(value is NSNull) {
            guard let overrides = value as? [String: Any], overrides.count <= 1024 else { try reject(.invalidEndpoint) }
            for id in models {
                guard let value = overrides[id], !(value is NSNull) else { continue }
                guard let modelOverride = value as? [String: Any] else { try reject(.invalidEndpoint) }
                if let alias = modelOverride["apiModelId"], !(alias is NSNull) {
                    guard let alias = alias as? String else { try reject(.invalidEndpoint) }
                    if !alias.isEmpty && alias != id { try reject(.modelRouting) }
                }
                if nonemptyValue(modelOverride["headers"]) || nonemptyValue(modelOverride["body"]) ||
                    nonemptyValue(modelOverride["oauthProtocol"]) { try reject(.modelRouting) }
            }
        }
        // Imported labels/model presentation overrides may contain identity-like text: use a generated local label.
        if oauth == "chatgpt" {
            guard base == codexBase || base == codexBase+"/",
                  let credentials = raw["oauthCredentials"] as? [String: Any],
                  credentials["requiresLogin"] as? Bool != true,
                  let access = credentials["accessToken"] as? String, printable(access),
                  let refresh = credentials["refreshToken"] as? String, printable(refresh),
                  let account = credentials["accountId"] as? String, printable(account, maximum: 256)
            else { try reject(.invalidEndpoint) }
            var expiry: Date?
            if let value = credentials["expiresAt"] {
                guard let string = value as? String else { try reject(.invalidEndpoint) }
                let formatter = ISO8601DateFormatter()
                formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                expiry = formatter.date(from: string)
                if expiry == nil { formatter.formatOptions = [.withInternetDateTime]; expiry = formatter.date(from: string) }
                guard expiry != nil else { try reject(.invalidEndpoint) }
            }
            return pending(name: "供应商 \(ordinal) · Codex", endpoint: codexBase, wire: .codex, models: models,
                           secret: ImportedSecret(access: access, refresh: refresh, account: account, expiresAt: expiry, credentialSource: .kelivo))
        }
        // An unlabelled OAuth credential is not an API key and must not be guessed.
        if nonempty("oauthCredentials") { try reject(.unknownOAuth) }
        guard let key = raw["apiKey"] as? String, printable(key, maximum: 4096) else { try reject(.invalidEndpoint) }
        let responseAPI = raw["useResponseApi"] as? Bool == true
        let chatPath = (raw["chatPath"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "/chat/completions"
        guard chatPath == "/chat/completions" || chatPath == "/responses" else { try reject(.customRouting) }
        // Kelivo's useResponseApi chooses Responses independently of the stored chatPath.
        let path = responseAPI ? "/responses" : chatPath
        guard responseAPI || path == "/chat/completions" else { try reject(.customRouting) }
        // Kelivo core/utils/provider_url.dart concatenates the SAVED base and path.
        // Its editor-only /v1 normalization must not be reapplied as an import migration.
        let savedBase = base.hasSuffix("/") ? String(base.dropLast()) : base
        let config: ProviderConfiguration
        do { config = try ProviderConfiguration(endpoint: savedBase + path, model: "import-validation", targetLanguage: "简体中文") }
        catch { try reject(.invalidEndpoint) }
        let endpoint = config.endpoint
        // Never send generic keys to the ChatGPT/Codex host.
        guard endpoint.host?.lowercased() != "chatgpt.com", endpoint.host?.lowercased() != "auth.openai.com" else { try reject(.invalidEndpoint) }
        return pending(name: "供应商 \(ordinal) · OpenAI兼容", endpoint: endpoint.absoluteString,
                       wire: responseAPI ? .responses : .chatCompletions, models: models, secret: ImportedSecret(access: key))
    }
}

// One Keychain record per random provider ID AND exact endpoint. No cloud sync, no secret in list metadata.
enum ImportedVault {
    static func item(_ p: ImportedProvider) -> TranslationKeychain {
        TranslationKeychain(service: "org.personal.imported-provider."+p.id, endpoint: URL(string: p.endpoint), maximumBytes: 131072)
    }
    static func read(_ p: ImportedProvider) throws -> ImportedSecret {
        guard let encoded = try item(p).read(), let data = Data(base64Encoded: encoded) else { throw ImportFailure.storage }
        return try JSONDecoder().decode(ImportedSecret.self, from: data)
    }
    struct Snapshot {
        let secret: ImportedSecret
        let revision: Data
    }
    private static func query(_ p: ImportedProvider) throws -> [String: Any] {
        guard let endpoint = URL(string: p.endpoint) else { throw ImportFailure.storage }
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "org.personal.imported-provider." + p.id,
                kSecAttrAccount as String: TranslationKeychain.boundAccount(endpoint),
                kSecAttrSynchronizable as String: false]
    }
    static func snapshot(_ p: ImportedProvider) throws -> Snapshot {
        var q = try query(p)
        q[kSecReturnData as String] = true; q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess,
              let attributes = result as? [String: Any],
              let value = attributes[kSecValueData as String] as? Data,
              value.count <= 131072,
              let data = Data(base64Encoded: value) else { throw ImportFailure.storage }
        // Pre-revision records use the empty generic attribute. A platform that
        // cannot match that legacy attribute fails closed (re-import), never upserts.
        return Snapshot(secret: try JSONDecoder().decode(ImportedSecret.self, from: data),
                        revision: attributes[kSecAttrGeneric as String] as? Data ?? Data())
    }
    private static func attributes(_ secret: ImportedSecret) throws -> [String: Any] {
        let value = try JSONEncoder().encode(secret).base64EncodedString()
        guard value.utf8.count <= 131072 else { throw ImportFailure.storage }
        return [kSecValueData as String: Data(value.utf8),
                kSecAttrGeneric as String: Data(UUID().uuidString.utf8),
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
    }
    static func save(_ secret: ImportedSecret, provider: ImportedProvider) throws {
        let q = try query(provider), attrs = try attributes(secret)
        let status = SecItemUpdate(q as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var addition = q; attrs.forEach { addition[$0.key] = $0.value }
            guard SecItemAdd(addition as CFDictionary, nil) == errSecSuccess else { throw ImportFailure.storage }
        } else if status != errSecSuccess { throw ImportFailure.storage }
        // Renew only after the write succeeds. A failed save must leave the old
        // session and revision eligible for a later explicit retry.
        if (try? snapshot(provider)) != nil { ImportedCredentialRegistry.renew(provider) }
    }
    static func commit(_ secret: ImportedSecret, provider: ImportedProvider, snapshot: Snapshot) throws {
        var q = try query(provider)
        q[kSecAttrGeneric as String] = snapshot.revision
        // CAS: searchable opaque revision and full token tuple update in ONE
        // Keychain operation. NEVER SecItemAdd here, including on not-found.
        let status = SecItemUpdate(q as CFDictionary, try attributes(secret) as CFDictionary)
        if status == errSecItemNotFound { throw ImportedCredentialFailure.staleSession }
        guard status == errSecSuccess else { throw ImportFailure.storage }
    }
}

@MainActor final class ImportedProviderStore: ObservableObject {
    @Published private(set) var providers: [ImportedProvider] = []
    static let key = "personalAI.importedProviders.v1"
    init() { reload() }
    func reload() {
        providers = []
        if let data = UserDefaults.standard.data(forKey: Self.key), data.count <= 524288,
           let saved = try? JSONDecoder().decode([ImportedProvider].self, from: data), saved.count <= 64 { providers = saved }
        ImportedCredentialRegistry.reconcile(providers)
    }
    func accept(_ preview: ImportPreview) throws {
        let combined = providers + preview.providers.map(\.metadata)
        guard Set(combined.map(\.id)).count == combined.count,
              combined.count <= 64, combined.reduce(0, { $0 + $1.models.count }) <= 2048,
              try JSONEncoder().encode(combined).count <= 524288 else { throw ImportFailure.storage }
        var saved: [ImportedProvider] = []
        do {
            for entry in preview.providers { try ImportedVault.save(entry.secret, provider: entry.metadata); saved.append(entry.metadata) }
        } catch {
            for entry in saved { try? ImportedVault.item(entry).clear() }
            throw ImportFailure.storage
        }
        providers += saved; persist()
        for entry in saved { ImportedCredentialRegistry.activate(entry) }
    }
    func update(_ provider: ImportedProvider) {
        guard let i = providers.firstIndex(where: { $0.id == provider.id }) else { return }
        let old = providers[i]
        if old.endpoint != provider.endpoint || old.wire != provider.wire {
            // Clear old binding before activating another endpoint. Even if the
            // device is locked, the old registry incarnation stays invalidated.
            try? ImportedVault.item(old).clear()
            ImportedCredentialRegistry.invalidate(old)
        }
        providers[i] = provider; persist()
        ImportedCredentialRegistry.activate(provider)
    }
    func remove(_ provider: ImportedProvider) throws {
        guard let current = providers.first(where: { $0.id == provider.id }),
              current.endpoint == provider.endpoint, current.wire == provider.wire else { return }
        try ImportedVault.item(current).clear()
        ImportedCredentialRegistry.invalidate(current)
        providers.removeAll { $0.id == current.id }; persist()
    }
    private func persist() { if let data = try? JSONEncoder().encode(providers) { UserDefaults.standard.set(data, forKey: Self.key) } }
}
