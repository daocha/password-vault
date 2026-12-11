import Foundation
import CryptoKit

/// The label of the field that holds a file encryption key (an age identity), stored in English as on Android.
public let ageKeyLabel = "age secret key"

/// File keys use the same secure-note representation and ordering as Android.
public enum FileKeys {
    static let created = "fileKeyCreated"
    // Match Android, keeping surrounding whitespace previously accepted by either app.
    private static let surroundingWhitespace = CharacterSet(charactersIn: "\t\n\u{B}\u{C}\r\u{1C}\u{1D}\u{1E}\u{1F} \u{85}\u{A0}\u{1680}\u{2028}\u{2029}\u{202F}\u{205F}\u{3000}")
        .union(CharacterSet(charactersIn: "\u{2000}"..."\u{200B}"))
    static func identity(_ record: VaultRecord) -> String? {
        guard record.isNote, let value = record.fields.first(where: { $0.kind == .password && $0.label == ageKeyLabel })?.value else { return nil }
        return normalizedIdentity(value)
    }
    public static func normalizedIdentity(_ value: String) -> String? {
        let text = value.trimmingCharacters(in: surroundingWhitespace)
        guard text.utf8.allSatisfy({ (33...126).contains($0) }), text == text.lowercased() || text == text.uppercased() else { return nil }
        let lower = text.lowercased()
        guard let split = lower.lastIndex(of: "1") else { return nil }
        let hrp = String(lower[..<split])
        guard hrp == "age-secret-key-" || hrp == "age-secret-key-pq-" else { return nil }
        let alphabet = Array("qpzry9x8gf2tvdw0s3jn54khce6mua7l".utf8)
        let encoded = Array(lower[lower.index(after: split)...].utf8)
        guard encoded.count == 58 else { return nil } // 256 bits, four zero padding bits, six checksum characters.
        let values = encoded.compactMap { alphabet.firstIndex(of: $0).map(UInt32.init) }
        guard values.count == encoded.count, values[51] & 15 == 0 else { return nil }
        let bytes = Array(hrp.utf8)
        let expanded = bytes.map { UInt32($0 >> 5) } + [0] + bytes.map { UInt32($0 & 31) }
        let generator: [UInt32] = [0x3b6a57b2, 0x26508e6d, 0x1ea119fa, 0x3d4233dd, 0x2a1462b3]
        var checksum: UInt32 = 1
        for value in expanded + values {
            let top = checksum >> 25
            checksum = ((checksum & 0x1ffffff) << 5) ^ value
            for i in 0..<5 where (top >> i) & 1 == 1 { checksum ^= generator[i] }
        }
        return checksum == 1 ? text.uppercased() : nil
    }

    public static func isPostQuantum(_ identity: String) -> Bool { identity.hasPrefix("AGE-SECRET-KEY-PQ-") }

    private static func date(_ record: VaultRecord) -> Date {
        BackupReminder.parse(record.legacy[created] ?? record.updatedAt) ?? Date(timeIntervalSince1970: 0)
    }

    public static func ordered(_ records: [VaultRecord]) -> [VaultRecord] {
        records.filter(\.isFileKey).sorted { date($0) > date($1) }
    }

    public static func forEncryption(_ records: [VaultRecord]) -> VaultRecord? {
        ordered(records).first { $0.ageIdentity.map(isPostQuantum) ?? false }
    }

    static func record(name: String, identity: String, notes: String, importing: Bool, existing: [VaultRecord], now: Date = Date()) -> VaultRecord {
        let dates = existing.filter(\.isFileKey).map(date)
        let added: Date
        if importing {
            added = dates.min()?.addingTimeInterval(-0.001) ?? now
        } else {
            added = max(now, dates.max()?.addingTimeInterval(0.001) ?? now)
        }
        var record = VaultRecord()
        record.name = name
        record.type = "note"
        record.fields = [
            VaultField(kind: .password, label: ageKeyLabel, value: identity),
            VaultField(kind: .note, label: "Notes", value: notes)
        ]
        record.updatedAt = VaultTimestamp.format(now)
        record.legacy[created] = VaultTimestamp.format(added)
        return record
    }

    public static func fingerprints(_ records: [VaultRecord]) -> Set<String> {
        Set(records.compactMap(identity).map {
            SHA256.hash(data: Data("PassVault/file-key/v1\n\($0)".utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        })
    }
    static func stamp(_ records: [VaultRecord]) -> [VaultRecord] {
        records.map { record in
            guard identity(record) != nil, record.legacy[created] == nil else { return record }
            var stamped = record; stamped.legacy[created] = record.updatedAt; return stamped
        }
    }
    static func keeping(_ before: [VaultRecord], in imported: [VaultRecord]) -> [VaultRecord] {
        let secrets = Set(imported.compactMap(identity))
        var ids = Set(imported.map(\.id)), result = imported
        for record in before {
            guard let secret = identity(record), !secrets.contains(secret) else { continue }
            var kept = record
            while ids.contains(kept.id) { kept.id = UUID().uuidString }
            ids.insert(kept.id); result.append(kept)
        }
        return result
    }
}

extension VaultRecord {
    public var isFileKey: Bool { FileKeys.identity(self) != nil }
    public var ageIdentity: String? { FileKeys.identity(self) }
}
