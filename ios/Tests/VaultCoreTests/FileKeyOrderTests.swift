import Foundation
import XCTest
@testable import VaultCore

/// Which key encrypts new files must be the one Android picks. Android compares creation stamps to the nanosecond and keeps vault
/// order for equal ones; iOS compared them to the millisecond with an unstable sort.
final class FileKeyOrderTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../..").standardized
    private func line(_ path: String, _ index: Int) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8).components(separatedBy: .newlines)[index]
    }
    private func key(_ identity: String, added: String) -> VaultRecord {
        var record = VaultRecord()
        record.type = "note"; record.name = "File key"
        record.fields = [VaultField(kind: .password, label: ageKeyLabel, value: identity)]
        record.updatedAt = "2020-01-01T00:00:00Z"
        record.legacy["fileKeyCreated"] = added
        return record
    }
    private var first: String { get throws { try line("fixtures/age-spec/hybrid-key.txt", 0) } }
    private var second: String { get throws { try line("fixtures/age-before-go/keys.txt", 0) } }

    func testTheNewerKeyEncryptsEvenWithinOneMillisecondAndListedSecond() throws {
        let older = key(try first, added: "2026-01-01T00:00:00.000500Z")
        let newer = key(try second, added: "2026-01-01T00:00:00.000900Z")
        XCTAssertEqual(FileKeys.forEncryption([older, newer])?.id, newer.id)
        XCTAssertEqual(FileKeys.ordered([older, newer]).map(\.id), [newer.id, older.id])
        XCTAssertEqual(FileKeys.forEncryption([newer, older])?.id, newer.id)
    }

    func testKeysAddedAtTheSameInstantKeepTheirVaultOrder() throws {
        // The same instant written two ways, as Android's stable sort sees it.
        let a = key(try first, added: "2026-01-01T00:00:00.5Z"), b = key(try second, added: "2026-01-01T00:00:00.500000Z")
        XCTAssertEqual(FileKeys.forEncryption([a, b])?.id, a.id)
        XCTAssertEqual(FileKeys.forEncryption([b, a])?.id, b.id)
    }

    func testStampsReadEveryFractionDigitAndWriteThemBack() throws {
        let stamp = { (text: String) in try XCTUnwrap(FileKeys.Stamp(text), text) }
        XCTAssertGreaterThan(try stamp("2026-01-01T00:00:00.000000001Z"), try stamp("2026-01-01T00:00:00Z"))
        XCTAssertEqual(try stamp("2026-01-01T00:00:00Z"), try stamp("2026-01-01T00:00:00.000Z"))
        XCTAssertEqual(try stamp("2026-01-01T08:00:00.25+08:00"), try stamp("2026-01-01T00:00:00.250Z"))
        XCTAssertNil(FileKeys.Stamp("2026-01-01T00:00:00.0000000001Z"), "Android reads at most nine digits")
        XCTAssertNil(FileKeys.Stamp("not a date"))
        for text in ["2026-01-01T00:00:00.000Z", "2026-01-01T00:00:00.001Z", "2026-01-01T00:00:00.000900Z", "2026-01-01T00:00:00.000000001Z"] {
            XCTAssertEqual(try stamp(text).text, text)
        }
        XCTAssertEqual(FileKeys.Stamp(Date(timeIntervalSince1970: 1_767_225_600.25)).text, "2026-01-01T00:00:00.250Z")
        XCTAssertEqual(try stamp("2026-01-01T00:00:00.000Z").adding(milliseconds: -1).text, "2025-12-31T23:59:59.999Z")
    }

    func testCreatedKeysGoAfterAndImportedKeysBeforeSubMillisecondStamps() throws {
        let existing = [key(try first, added: "2999-01-01T00:00:00.000000500Z")]
        let now = Date(timeIntervalSince1970: 1_767_225_600)
        let created = FileKeys.record(name: "New", identity: try second, notes: "", importing: false, existing: existing, now: now)
        XCTAssertEqual(created.legacy["fileKeyCreated"], "2999-01-01T00:00:00.001000500Z", "1 ms after a key stamped in the future")
        XCTAssertEqual(FileKeys.forEncryption(existing + [created])?.id, created.id)
        let imported = FileKeys.record(name: "Old", identity: try second, notes: "", importing: true, existing: existing, now: now)
        XCTAssertEqual(imported.legacy["fileKeyCreated"], "2998-12-31T23:59:59.999000500Z", "1 ms before the oldest key")
        XCTAssertEqual(FileKeys.forEncryption(existing + [imported])?.id, existing[0].id)
        let later = Date(timeIntervalSince1970: 33_000_000_000.25) // 3015, after the existing key
        XCTAssertEqual(FileKeys.record(name: "New", identity: try second, notes: "", importing: false, existing: existing, now: later)
            .legacy["fileKeyCreated"], FileKeys.Stamp(later).text, "now, when that is later")
    }

    func testAnUnreadableStampCountsAsTheOldest() throws {
        let broken = key(try first, added: "yesterday"), dated = key(try second, added: "1970-01-01T00:00:00.000000001Z")
        XCTAssertEqual(FileKeys.forEncryption([broken, dated])?.id, dated.id)
    }
}
