import Foundation
import XCTest
@testable import VaultCore

/// Mirrors Android's BackupReminderTest.daysSinceCountsWholeDays and DateFormatTest.
final class BackupReminderTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_793_016_000)
    private let hour = 3600.0, day = 86400.0

    /// Calendar days in the phone's time zone, matching the date shown beside them. Mirrors Android's daysSinceCountsCalendarDays.
    func testDaysSinceCountsCalendarDays() throws {
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        func at(_ text: String) throws -> Date { try XCTUnwrap(ISO8601DateFormatter().date(from: text + ":00+09:00")) }
        let afterMidnight = try at("2026-12-06T00:05")
        XCTAssertEqual(BackupReminder.daysSince(try at("2026-12-05T23:55"), now: afterMidnight, calendar: tokyo), 1, "23:55 the evening before")
        XCTAssertEqual(BackupReminder.daysSince(try at("2026-12-06T00:01"), now: afterMidnight, calendar: tokyo), 0, "just after midnight")
        let evening = try at("2026-12-06T23:55")
        XCTAssertEqual(BackupReminder.daysSince(try at("2026-12-06T00:55"), now: evening, calendar: tokyo), 0, "23 hours, same day")
        XCTAssertEqual(BackupReminder.daysSince(try at("2026-12-05T00:55"), now: evening, calendar: tokyo), 1, "47 hours, the day before")
        XCTAssertEqual(BackupReminder.daysSince(try at("2026-11-24T12:00"), now: try at("2026-12-06T09:00"), calendar: tokyo), 12, "12 days")
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        XCTAssertEqual(BackupReminder.daysSince(try at("2026-12-06T13:00"), now: try at("2026-12-07T13:00"), calendar: newYork), 1,
                       "the same instant is yesterday in New York")
        XCTAssertEqual(BackupReminder.daysSince(evening + 2 * day, now: evening, calendar: tokyo), 0, "clock set back")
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
