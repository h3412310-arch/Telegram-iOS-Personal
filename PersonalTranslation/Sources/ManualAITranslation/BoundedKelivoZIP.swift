import Foundation
import CoreFoundation
import zlib
import CryptoKit
import ChatGPTTranslation

struct KelivoArchiveError: Error { let reason: SIWCArchiveFailure }

// Bounded in-memory reader. No extraction, symlinks, ZIP64, encryption or multi-disk.
// Central/local agreement, CRC, raw deflate EOS and exact sizes remain mandatory.
enum BoundedKelivoZIP {
    static let maximum = 2_097_152
    static func files(_ input: Data) throws -> [String: Data] {
        guard input.count >= 22, input.count <= maximum else { throw KelivoArchiveError(reason: .size) }
        let b = [UInt8](input)
        func u16(_ p: Int) -> Int {
            guard p >= 0, p + 2 <= b.count else { return -1 }
            return Int(b[p]) | Int(b[p+1]) << 8
        }
        func u32(_ p: Int) -> Int {
            guard p >= 0, p + 4 <= b.count else { return -1 }
            return Int(b[p]) | Int(b[p+1]) << 8 | Int(b[p+2]) << 16 | Int(b[p+3]) << 24
        }
        func fail(_ reason: SIWCArchiveFailure) throws -> Never { throw KelivoArchiveError(reason: reason) }
        // A ZIP comment is bounded by the format; its contents are never logged.
        guard let end = stride(from: b.count - 22, through: max(0, b.count - 22 - 65535), by: -1).first(where: {
            u32($0) == 0x06054b50 && $0 + 22 + u16($0+20) == b.count
        }) else { try fail(.structure) }
        guard u16(end+4) == 0, u16(end+6) == 0, u16(end+8) == u16(end+10) else { try fail(.structure) }
        let count = u16(end+10)
        guard count != 0xffff, u32(end+16) != 0xffffffff, u32(end+12) != 0xffffffff else { try fail(.zip64) }
        guard (2...64).contains(count) else { try fail(.member) }
        let central = u32(end+16), centralSize = u32(end+12)
        guard central >= 0, central + centralSize == end else { try fail(.structure) }
        // Ignore well-formed non-ZIP64 extra fields (timestamps, Unicode hints, etc.).
        func checkExtra(_ start: Int, _ length: Int, _ limit: Int) throws {
            guard length <= 4096, start >= 0, start+length <= limit else { try fail(.structure) }
            var at = start
            while at < start+length {
                guard at+4 <= start+length else { try fail(.structure) }
                if u16(at) == 1 { try fail(.zip64) }
                let next = at+4+u16(at+2)
                guard next <= start+length else { try fail(.structure) }
                at = next
            }
        }
        var inventory: [String: (bytes: Int, sha256: String)] = [:]
        var p = central, result: [String: Data] = [:], names = Set<String>(), regions: [(Int, Int)] = [], total = 0
        for _ in 0..<count {
            guard p + 46 <= end, u32(p) == 0x02014b50, u16(p+34) == 0 else { try fail(.structure) }
            let flags = u16(p+8), method = u16(p+10), crc = u32(p+16)
            let packed = u32(p+20), size = u32(p+24), nameSize = u16(p+28)
            let extra = u16(p+30), comment = u16(p+32), local = u32(p+42)
            guard packed != 0xffffffff, size != 0xffffffff, local != 0xffffffff else { try fail(.zip64) }
            // Kelivo exports version 45 with ordinary 32-bit signed descriptors (no ZIP64).
            guard (10...45).contains(u16(p+6)) else { try fail(.version) }
            guard flags & ~0x808 == 0 else { try fail(.flags) }
            guard method == 0 || (method == 8 && packed > 0) else { try fail(.compression) }
            guard size >= 0, size <= maximum, packed >= 0, size <= max(1, packed) * 100 else { try fail(.size) }
            guard (1...256).contains(nameSize), p+46+nameSize+extra+comment <= end else { try fail(.structure) }
            try checkExtra(p+46+nameSize, extra, end)
            guard let name = String(bytes: b[(p+46)..<(p+46+nameSize)], encoding: .utf8),
                  !name.hasPrefix("/"), !name.contains("\\"), !name.contains(":"),
                  !name.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }),
                  !name.split(separator: "/", omittingEmptySubsequences: false).contains(".."),
                  !name.split(separator: "/").contains("."), names.insert(name).inserted,
                  (u32(p+38) >> 16) & 0xf000 != 0xa000 else { try fail(.member) }
            let directory = name.hasSuffix("/")
            guard !directory || (size == 0 && packed == 0 && method == 0) else { try fail(.member) }
            guard local >= 0, local+30 <= central, u32(local) == 0x04034b50, u16(local+6) == flags, u16(local+8) == method,
                  u16(local+26) == nameSize else { try fail(.structure) }
            let descriptor = flags & 8 != 0
            if descriptor {
                guard (u32(local+14) == 0 || u32(local+14) == crc),
                      (u32(local+18) == 0 || u32(local+18) == packed),
                      (u32(local+22) == 0 || u32(local+22) == size) else { try fail(.structure) }
            } else {
                guard u32(local+14) == crc, u32(local+18) == packed, u32(local+22) == size else { try fail(.structure) }
            }
            let localExtra = u16(local+28), start = local+30+nameSize+localExtra
            try checkExtra(local+30+nameSize, localExtra, central)
            guard u16(local+4) == u16(p+6), start <= central, start+packed <= central,
                  Array(b[(local+30)..<(local+30+nameSize)]) == Array(name.utf8) else { try fail(.structure) }
            var stop = start+packed
            if descriptor {
                // Both signed and unsigned 32-bit descriptors; CRC can itself equal the signature.
                let signed = stop+16 <= central && u32(stop) == 0x08074b50 && u32(stop+4) == crc && u32(stop+8) == packed && u32(stop+12) == size
                let unsigned = stop+12 <= central && u32(stop) == crc && u32(stop+4) == packed && u32(stop+8) == size
                guard signed || unsigned else { try fail(.descriptor) }
                stop += signed ? 16 : 12
            }
            guard !regions.contains(where: { local < $0.1 && stop > $0.0 }) else { try fail(.structure) }
            regions.append((local,stop)); total += size
            guard total <= maximum else { try fail(.size) }
            let compressed = Array(b[start..<(start+packed)])
            let output: [UInt8]
            if method == 0 {
                guard packed == size else { try fail(.compression) }; output = compressed
            } else {
                var stream = z_stream(), buffer = [UInt8](repeating: 0, count: size+1)
                guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { try fail(.compression) }
                defer { inflateEnd(&stream) }
                let status = compressed.withUnsafeBytes { source in
                    buffer.withUnsafeMutableBytes { target -> Int32 in
                        stream.next_in = UnsafeMutablePointer<Bytef>(mutating: source.bindMemory(to: Bytef.self).baseAddress!)
                        stream.avail_in = uInt(packed)
                        stream.next_out = target.bindMemory(to: Bytef.self).baseAddress!
                        stream.avail_out = uInt(size+1)
                        return inflate(&stream, Z_FINISH)
                    }
                }
                guard status == Z_STREAM_END, Int(stream.total_out) == size, Int(stream.total_in) == packed else { try fail(.compression) }
                output = Array(buffer.prefix(size))
            }
            let actualCRC = output.withUnsafeBytes { crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt(size)) }
            guard Int(actualCRC) == crc else { try fail(.crc) }
            if !directory && name != "manifest.json" {
                inventory[name] = (size, SHA256.hash(data: Data(output)).map { String(format: "%02x", $0) }.joined())
            }
            if ["settings.json", "manifest.json"].contains(name) {
                guard !directory, result[name] == nil else { try fail(.member) }
                result[name] = Data(output)
            }
            p += 46+nameSize+extra+comment
        }
        let sorted = regions.sorted { $0.0 < $1.0 }
        guard p == end, sorted.first?.0 == 0, sorted.last?.1 == central,
              zip(sorted, sorted.dropFirst()).allSatisfy({ $0.0.1 == $0.1.0 }) else { try fail(.structure) }
        guard result.count == 2 else { try fail(.member) }
        try validateManifest(result["manifest.json"]!, inventory: inventory)
        return result
    }

    // Independent Swift contract implementation, not a port of Kelivo's restore engine.
    // v2 compatibility is deliberately limited: an absent inventory is legacy-allowed;
    // a present inventory must be complete and valid. v3+ always binds every file.
    // Only settings/manifest are returned; SQLite, chats and attachments are never restored.
    private static func validateManifest(_ data: Data, inventory: [String: (bytes: Int, sha256: String)]) throws {
        func integer(_ value: Any?) -> Int? {
            guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
                  String(cString: n.objCType) != "d", String(cString: n.objCType) != "f" else { return nil }
            return Int(n.stringValue)
        }
        guard let manifest = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              manifest["format"] as? String == "kelivo-backup",
              let version = integer(manifest["formatVersion"]), version >= 2,
              let kind = manifest["payloadKind"] as? String,
              kind == "settings-only" || kind == "sqlite" else { throw ImportFailure.schema }
        let minimum = integer(manifest["minimumReadableFormatVersion"])
        if manifest["minimumReadableFormatVersion"] != nil {
            guard let minimum = minimum, (1...min(version, 3)).contains(minimum) else { throw ImportFailure.unsupported }
        }
        // Unknown formats must explicitly vouch for this v3 reader AND still satisfy
        // the actual settings/inventory schema; never accept merely version >= 2.
        if version > 3 && minimum == nil { throw ImportFailure.unsupported }
        if version == 2 && manifest["entries"] == nil { return }
        guard let entries = manifest["entries"] as? [String: Any],
              Set(entries.keys) == Set(inventory.keys) else { throw ImportFailure.schema }
        for (name, actual) in inventory {
            guard let entry = entries[name] as? [String: Any],
                  integer(entry["bytes"]) == actual.bytes,
                  let digest = entry["sha256"] as? String, digest == actual.sha256 else { throw ImportFailure.schema }
        }
    }
}
