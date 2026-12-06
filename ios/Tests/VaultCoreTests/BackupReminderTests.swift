import Foundation
import XCTest
@testable import VaultCore

/// Mirrors Android's BackupReminderTest.daysSinceCountsWholeDays and DateFormatTest.
final class BackupReminderTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_793_016_000)
    private let hour = 3600.0, day = 86400.0

    func testDaysSinceCountsWholeDays() {
        XCTAssertEqual(BackupReminder.daysSince(now - 60, now: now), 0, "just now")
        XCTAssertEqual(BackupReminder.daysSince(now - 23 * hour, now: now), 0, "23 hours")
        XCTAssertEqual(BackupReminder.daysSince(now - 24 * hour, now: now), 1, "one day")
        XCTAssertEqual(BackupReminder.daysSince(now - 47 * hour, now: now), 1, "47 hours")
        XCTAssertEqual(BackupReminder.daysSince(now - 12 * day, now: now), 12, "12 days")
        XCTAssertEqual(BackupReminder.daysSince(now + 2 * day, now: now), 0, "clock set back")
    }

    /// `Date.formatted` alone follows the system locale; the reminder and settings show dates in the app's language.
    func testDatesUseTheAppLanguageNotTheSystemLocale() throws {
        let utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-06T09:30:00Z"))
        func text(_ language: AppLanguage) -> String { language.format(date, date: .abbreviated, time: .omitted, timeZone: utc) }
        XCTAssertTrue(text(.german).contains("Dez"), text(.german))
        XCTAssertTrue(text(.japanese).contains("2026年"), text(.japanese))
        XCTAssertTrue(text(.english).contains("Dec"), text(.english))
        for language in [AppLanguage.french, .spanish, .korean, .thai, .simplifiedChinese] {
            XCTAssertNotEqual(text(language), text(.english), language.rawValue)
        }
        let withTime = AppLanguage.german.format(date, date: .abbreviated, time: .shortened, timeZone: utc)
        XCTAssertTrue(withTime.contains("Dez") && withTime.contains("9:30"), withTime)
        XCTAssertEqual(AppLanguage.system.format(date, date: .abbreviated, time: .omitted, timeZone: utc),
                       date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: utc)), "System follows the device")
    }
}
