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

    /// The public key as the file encryption screen shows it, on one line as on Android: its first 24 and last 8 characters. Copy and
    /// Share give the whole key.
    public static func abbreviatedRecipient(_ recipient: String) -> String {
        recipient.count > 33 ? String(recipient.prefix(24)) + "…" + String(recipient.suffix(8)) : recipient
    }

    /// When a key was added, to the nanosecond, as Android's `Instant` keeps it. ISO8601DateFormatter keeps only milliseconds,
    /// so two keys added within one millisecond (from two vaults merged by an import, say) looked equal here while Android told
    /// them apart.
    public struct Stamp: Comparable, Sendable {
        static let epoch = Stamp(seconds: 0, nanos: 0)
        // Instant.MIN and Instant.MAX.
        private static let secondsRange: ClosedRange<Int64> = -31_557_014_167_219_200...31_556_889_864_403_199
        private static let pattern = try! NSRegularExpression(pattern:
            #"^([0-9]{4}|-[0-9]{4,10}|\+[0-9]{5,10})-([0-9]{2})-([0-9]{2})[Tt]([0-9]{2}):([0-9]{2}):([0-9]{2})(?:\.([0-9]{0,9}))?(?:[Zz]|([+-])([0-9]{2}):([0-9]{2})(?::([0-9]{2}))?)\z"#)
        public let seconds: Int64
        /// 0 ..< 1_000_000_000.
        public let nanos: Int64

        init(seconds: Int64, nanos: Int64) {
            let carry = nanos >= 0 ? nanos / 1_000_000_000 : (nanos - 999_999_999) / 1_000_000_000
            self.seconds = seconds + carry
            self.nanos = nanos - carry * 1_000_000_000
        }

        /// To the millisecond, the precision of the system clock here.
        init(_ date: Date) {
            let millis = Int64((date.timeIntervalSince1970 * 1000).rounded(.down))
            self.init(seconds: millis / 1000, nanos: millis % 1000 * 1_000_000)
        }

        /// The shared ISO instant format uses ASCII digits, up to nine fraction digits and `Z` or a numeric offset.
        /// Read `T` and `Z` in either case, `24:00:00` as the next day and `23:59:60` as `23:59:59`, as Android does.
        public init?(_ text: String) {
            guard let match = Self.pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
            func group(_ index: Int) -> Substring? { Range(match.range(at: index), in: text).map { text[$0] } }
            func number(_ index: Int) -> Int64? { group(index).flatMap { Int64($0) } }
            guard let year = number(1), let month = number(2), let day = number(3),
                  var hour = number(4), let minute = number(5), var second = number(6) else { return nil }
            let digits = group(7) ?? ""
            guard let fraction = Int64(digits.isEmpty ? "0" : digits) else { return nil }
            let nanos = fraction * Int64(pow(10, Double(9 - digits.count)))
            guard year != 0 || !text.hasPrefix("-") else { return nil }
            guard (1...12).contains(month), (1...Self.daysIn(month: month, year: year)).contains(day), minute <= 59 else { return nil }
            var extraDay: Int64 = 0
            if hour == 24 {
                guard minute == 0, second == 0, nanos == 0 else { return nil }
                hour = 0; extraDay = 1
            } else if second == 60 {
                guard hour == 23, minute == 59 else { return nil }
                second = 59
            }
            guard hour <= 23, second <= 59 else { return nil }
            var offset: Int64 = 0
            if let sign = group(8) {
                guard let hours = number(9), let minutes = number(10), let seconds = Int64(group(11) ?? "0"),
                      hours <= 18, minutes <= 59, seconds <= 59 else { return nil }
                offset = (hours * 3600 + minutes * 60 + seconds) * (sign == "-" ? -1 : 1)
                guard abs(offset) <= 18 * 3600 else { return nil }
            }
            let days = Self.days(year: year, month: month, day: day) + extraDay
            let seconds = days * 86400 + hour * 3600 + minute * 60 + second - offset
            guard Self.secondsRange.contains(seconds) else { return nil }
            self.init(seconds: seconds, nanos: nanos)
        }

        func adding(milliseconds: Int64) -> Stamp? {
            let result = Stamp(seconds: seconds, nanos: nanos + milliseconds * 1_000_000)
            return Self.secondsRange.contains(result.seconds) ? result : nil
        }

        /// UTC as Android's `Instant.toString` writes it, but always with a fraction: three, six or nine digits.
        public var text: String {
            let days = seconds >= 0 ? seconds / 86400 : (seconds - 86399) / 86400
            let time = seconds - days * 86400
            let (year, month, day) = Self.civil(days: days)
            let yearText = abs(year) > 9999 ? (year > 0 ? "+" : "-") + String(abs(year))
                : (year < 0 ? "-" : "") + String(format: "%04lld", abs(year))
            let digits = nanos % 1_000_000 == 0 ? 3 : nanos % 1_000 == 0 ? 6 : 9
            let fraction = String(String(format: "%09lld", nanos).prefix(digits))
            return yearText + String(format: "-%02lld-%02lldT%02lld:%02lld:%02lld.", month, day, time / 3600, time / 60 % 60, time % 60)
                + fraction + "Z"
        }

        private static func daysIn(month: Int64, year: Int64) -> Int64 {
            switch month {
            case 2: return year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28
            case 4, 6, 9, 11: return 30
            default: return 31
            }
        }

        /// Days since 1970-01-01 in the proleptic Gregorian calendar, as java.time counts them (Howard Hinnant's algorithm).
        private static func days(year: Int64, month: Int64, day: Int64) -> Int64 {
            let y = month <= 2 ? year - 1 : year
            let era = (y >= 0 ? y : y - 399) / 400
            let yearOfEra = y - era * 400
            let dayOfYear = (153 * ((month + 9) % 12) + 2) / 5 + day - 1
            let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
            return era * 146_097 + dayOfEra - 719_468
        }

        private static func civil(days: Int64) -> (year: Int64, month: Int64, day: Int64) {
            let z = days + 719_468
            let era = (z >= 0 ? z : z - 146_096) / 146_097
            let dayOfEra = z - era * 146_097
            let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 - dayOfEra / 146_096) / 365
            let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
            let mp = (5 * dayOfYear + 2) / 153
            let month = mp < 10 ? mp + 3 : mp - 9
            return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, dayOfYear - (153 * mp + 2) / 5 + 1)
        }

        public static func < (a: Stamp, b: Stamp) -> Bool { (a.seconds, a.nanos) < (b.seconds, b.nanos) }
    }

    static func addedAt(_ record: VaultRecord) -> Stamp {
        Stamp(record.legacy[created] ?? record.updatedAt) ?? .epoch
    }

    /// Newest first. Keys added at the same instant keep their order in the vault, as Android's stable sort does.
    public static func ordered(_ records: [VaultRecord]) -> [VaultRecord] {
        records.filter(\.isFileKey).enumerated()
            .map { (index: $0.offset, stamp: addedAt($0.element), record: $0.element) }
            .sorted { $0.stamp != $1.stamp ? $0.stamp > $1.stamp : $0.index < $1.index }
            .map(\.record)
    }

    public static func forEncryption(_ records: [VaultRecord]) -> VaultRecord? {
        ordered(records).first { $0.ageIdentity.map(isPostQuantum) ?? false }
    }

    /// As Android's `FileKeys.newKey` and `FileKeys.imported`: a created key goes 1 ms after the newest key (or now, if later), an
    /// imported one 1 ms before the oldest, counted from the full stamps.
    static func record(name: String, identity: String, notes: String, importing: Bool, existing: [VaultRecord], now: Date = Date()) -> VaultRecord? {
        let stamps = existing.filter(\.isFileKey).map(addedAt)
        let current = Stamp(now)
        let added: Stamp
        if let boundary = importing ? stamps.min() : stamps.max() {
            guard let shifted = boundary.adding(milliseconds: importing ? -1 : 1) else { return nil }
            added = importing ? shifted : max(current, shifted)
        } else {
            added = current
        }
        var record = VaultRecord()
        record.name = name
        record.type = "note"
        record.fields = [
            VaultField(kind: .password, label: ageKeyLabel, value: identity),
            VaultField(kind: .note, label: "Notes", value: notes)
        ]
        record.updatedAt = VaultTimestamp.format(now)
        record.legacy[created] = added.text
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
