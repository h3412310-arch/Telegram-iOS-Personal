import XCTest
import CryptoKit
@testable import ManualAITranslation

// All archives and credentials here are synthetic, stored ZIP members, no filesystem/network.
final class KelivoManifestContractTests: XCTestCase {
    private func json(_ value: Any) throws -> Data { try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) }
    private func archive(_ files: [(String, Data)]) -> Data {
        func words(_ values: [(UInt32, Int)]) -> Data {
            Data(values.flatMap { value, width in (0..<width).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) } })
        }
        var local = Data(), central = Data()
        for (name, bytes) in files {
            let name = Data(name.utf8), offset = local.count
            var crc: UInt32 = 0xffffffff
            for byte in bytes {
                crc ^= UInt32(byte)
                for _ in 0..<8 { crc = (crc >> 1) ^ (crc & 1 == 0 ? 0 : 0xedb88320) }
            }
            crc ^= 0xffffffff
            let size = UInt32(bytes.count), length = UInt32(name.count)
            local += words([(0x04034b50,4),(20,2),(0,2),(0,2),(0,2),(0,2),(crc,4),(size,4),(size,4),(length,2),(0,2)]) + name + bytes
            central += words([(0x02014b50,4),(20,2),(20,2),(0,2),(0,2),(0,2),(0,2),(crc,4),(size,4),(size,4),(length,2),(0,2),(0,2),(0,2),(0,2),(0,4),(UInt32(offset),4)]) + name
        }
        return local + central + words([(0x06054b50,4),(0,2),(0,2),(UInt32(files.count),2),(UInt32(files.count),2),(UInt32(central.count),4),(UInt32(local.count),4),(0,2)])
    }
    private func config(_ updates: [String: Any] = [:]) -> [String: Any] {
        var raw: [String: Any] = ["providerType":"openai", "apiKey":"synthetic-key", "baseUrl":"https://synthetic.invalid/v1", "models":["synthetic-model"], "disabledModels":[String]()]
        raw.merge(updates) { _, next in next }; return raw
    }
    private func fixture(_ updates: [String: Any] = [:], remove: [String] = [], providers: [String: Any]? = nil, extra: [(String, Data)] = [], entryChanges: [String: Any] = [:]) throws -> Data {
        let settings = try json(["provider_configs_v1": String(decoding: json(providers ?? ["synthetic":config()]), as: UTF8.self)])
        let members = [("settings.json", settings)] + extra
        var entries: [String: Any] = [:]
        for (name, data) in members {
            entries[name] = ["bytes": data.count, "sha256": SHA256.hash(data: data).map { String(format:"%02x", $0) }.joined()]
        }
        var settingsEntry = entries["settings.json"] as! [String: Any]
        settingsEntry.merge(entryChanges) { _, next in next }; entries["settings.json"] = settingsEntry
        var manifest: [String: Any] = ["format":"kelivo-backup", "formatVersion":3, "minimumReadableFormatVersion":3, "payloadKind":"settings-only", "entries":entries]
        manifest.merge(updates) { _, next in next }; for key in remove { manifest.removeValue(forKey:key) }
        return archive(members + [("manifest.json", try json(manifest))])
    }
    func testV2LegacyMissingInventoryAndV3Integrity() throws {
        XCTAssertEqual(try ProviderImport.parse(fixture(), zip:true).providers.count, 1)
        XCTAssertEqual(try ProviderImport.parse(fixture(["formatVersion":2], remove:["entries", "minimumReadableFormatVersion"]), zip:true).providers.count, 1)
        XCTAssertEqual(try ProviderImport.parse(fixture(["formatVersion":2, "minimumReadableFormatVersion":2]), zip:true).providers.count, 1)
        // Missing inventory compatibility is v2 only, never partial metadata or v3.
        for data in [try fixture(remove:["entries"]), try fixture(["entries":[:]]), try fixture(["formatVersion":2, "minimumReadableFormatVersion":2, "entries":[:]])] {
            XCTAssertThrowsError(try ProviderImport.parse(data, zip:true))
        }
    }
    func testVersionsAreExplicitNotGreaterThanTwoWildcard() throws {
        XCTAssertEqual(try ProviderImport.parse(fixture(["formatVersion":4]), zip:true).providers.count, 1)
        let changes: [[String: Any]] = [["formatVersion":1],["formatVersion":true],["formatVersion":"3"],["formatVersion":3.5],["format":"other-backup"],["payloadKind":"unknown"],["formatVersion":4,"minimumReadableFormatVersion":4],["formatVersion":4,"minimumReadableFormatVersion":false],["formatVersion":4,"minimumReadableFormatVersion":0]]
        for change in changes {
            XCTAssertThrowsError(try ProviderImport.parse(fixture(change), zip:true))
        }
        XCTAssertThrowsError(try ProviderImport.parse(fixture(["formatVersion":4], remove:["minimumReadableFormatVersion"]), zip:true))
    }
    func testCRCValidButManifestTamperingIsRejected() throws {
        let changes: [[String: Any]] = [["bytes": 0], ["sha256": String(repeating:"0", count:64)]]
        for change in changes {
            XCTAssertThrowsError(try ProviderImport.parse(fixture(entryChanges: change), zip:true))
        }
        let entries: [[String: Any]] = [["bytes":1,"sha256":String(repeating:"0", count:64)], ["bytes":true,"sha256":String(repeating:"0", count:64)], ["bytes":"1","sha256":"bad"]]
        for entry in entries {
            XCTAssertThrowsError(try ProviderImport.parse(fixture(["entries":["settings.json":entry]]), zip:true))
        }
        let data = try fixture(["payloadKind":"sqlite"], extra:[("database/kelivo.db", Data("synthetic SQLite, never opened".utf8)), ("upload/synthetic.txt", Data("synthetic attachment".utf8))])
        XCTAssertEqual(Set(try BoundedKelivoZIP.files(data).keys), Set(["manifest.json", "settings.json"]))
        XCTAssertEqual(try ProviderImport.parse(data, zip:true).providers.count, 1)
    }
    func testOAuthMappingAndUnsupportedProtocolsHaveFixedReasons() throws {
        let credentials: [String: Any] = ["accessToken":"synthetic-access", "refreshToken":"synthetic-refresh", "accountId":"synthetic-account", "idToken":"must-not-send-id-token", "expiresAt":"2099-01-01T00:00:00.000Z"]
        let oauth = config(["apiKey":"", "oauthProvider":"chatgpt", "baseUrl":ProviderImport.codexBase, "oauthCredentials":credentials])
        var missing = credentials; missing.removeValue(forKey:"accountId"); missing["sub"] = "not-account"
        var bad = oauth; bad["oauthCredentials"] = missing; bad["id"] = "not-account-either"
        let providers: [String: Any] = ["oauth":oauth, "key":config(), "grok":config(["oauthProvider":"grok"]), "kimi":config(["oauthProvider":"kimi"]), "claude":config(["oauthProvider":"claude"]), "native":config(["providerType":"claude"]), "bad":bad, "typed":config(["oauthProvider":42])]
        let preview = try ProviderImport.parse(fixture(providers:providers), zip:true)
        XCTAssertEqual(preview.providers.count, 2)
        XCTAssertEqual(preview.skipped[.unknownOAuth], 3)
        XCTAssertEqual(preview.skipped[.nativeProtocol], 1)
        XCTAssertEqual(preview.skipped[.invalidEndpoint], 2)
        let accepted = try XCTUnwrap(preview.providers.first { $0.metadata.wire == .codex })
        XCTAssertEqual(accepted.secret.access,"synthetic-access")
        XCTAssertEqual(accepted.secret.refresh,"synthetic-refresh")
        XCTAssertEqual(accepted.secret.account,"synthetic-account")
        XCTAssertNotEqual(accepted.secret.access,credentials["idToken"] as? String)
        XCTAssertThrowsError(try ProviderImport.parse(json(["auth_mode":42,"OPENAI_API_KEY":"synthetic-key"]), zip:false))
    }
}
