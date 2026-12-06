import Foundation
import XCTest
@testable import VaultCore

final class AppearancePreferencesTests: XCTestCase {
    private var iosRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }
    private var appResources: URL { iosRoot.appendingPathComponent("PassVault") }
    private var localizedLanguages: [AppLanguage] { AppLanguage.allCases.filter { $0 != .system && $0 != .english } }

    func testDefaultsAndUnknownSavedValuesFollowSystem() throws {
        let name = "PassVault.appearance-tests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let preferences = AppearancePreferences(defaults: defaults)
        XCTAssertEqual(preferences.theme, .system)
        XCTAssertEqual(preferences.language, .system)
        defaults.set("retired-theme", forKey: "theme")
        defaults.set("unsupported-language", forKey: "language")
        XCTAssertEqual(preferences.theme, .system)
        XCTAssertEqual(preferences.language, .system)
    }

    func testChoicesSurviveReloadWithoutChangingOtherPreferences() throws {
        let name = "PassVault.appearance-tests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(300, forKey: "autoLockDelay")
        let preferences = AppearancePreferences(defaults: defaults)
        for theme in AppTheme.allCases {
            for language in AppLanguage.allCases {
                preferences.theme = theme
                preferences.language = language
                let reloaded = AppearancePreferences(defaults: defaults)
                XCTAssertEqual(reloaded.theme, theme)
                XCTAssertEqual(reloaded.language, language)
                XCTAssertEqual(defaults.integer(forKey: "autoLockDelay"), 300)
            }
        }
    }

    func testTranslationsHaveMatchingKeysAndFormatArguments() throws {
        func table(_ language: AppLanguage, in target: String) throws -> [String: String] {
            let data = try Data(contentsOf: iosRoot.appendingPathComponent("\(target)/\(language.rawValue).lproj/Localizable.strings"))
            let text = try XCTUnwrap(String(data: data, encoding: .utf8))
            let keyPattern = try NSRegularExpression(pattern: #"(?m)^"((?:\\.|[^"\\])*)"\s*="#)
            let keys = keyPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { String(text[Range($0.range(at: 1), in: text)!]) }
            XCTAssertEqual(keys.count, Set(keys).count, "\(target) / \(language.rawValue): duplicate localization keys")
            return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
        }
        let english = try table(.english, in: "PassVault")
        for key in ["main_settings", "main_theme", "main_language", "app_label_seed", "main_private_key", "app_label_passphrase", "backup_today", "backup_yesterday",
                    "backup_days_ago", "backup_last_value"] {
            XCTAssertNotNil(english[key], "Missing interface key: \(key)")
        }
        let placeholders = try NSRegularExpression(pattern: "%([0-9]+\\$)?(lld|ld|d|@|s)")
        func arguments(_ text: String) -> [String] {
            placeholders.matches(in: text, range: NSRange(text.startIndex..., in: text)).enumerated().map { index, match in
                let type = String(text[Range(match.range(at: 2), in: text)!])
                let position = Range(match.range(at: 1), in: text).map { String(text[$0].dropLast()) } ?? String(index + 1)
                return "\(position):\(type)"
            }.sorted()
        }
        for target in ["PassVault", "AutoFill"] {
            let source = try table(.english, in: target)
            for language in localizedLanguages {
                let translated = try table(language, in: target)
                let context = "\(target) / \(language.rawValue)"
                XCTAssertEqual(Set(source.keys), Set(translated.keys), context)
                for (key, value) in translated {
                    XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(context): \(key)")
                    XCTAssertEqual(arguments(source[key] ?? ""), arguments(value), "\(context): \(key)")
                }
                let labels = target == "PassVault" ? ["main_settings", "main_theme", "main_language"] : ["main_unlock_vault", "main_show_password", "autofill_all_logins"]
                for key in labels {
                    XCTAssertNotEqual(translated[key], source[key], "\(context): \(key)")
                }
            }
        }
    }

    func testPermissionPromptsAreTranslatedInEveryLanguage() throws {
        let project = try String(contentsOf: iosRoot.appendingPathComponent("project.yml"), encoding: .utf8)
        let prompts = ["PassVault": ["NSFaceIDUsageDescription", "NSCameraUsageDescription"], "AutoFill": ["NSFaceIDUsageDescription"]]
        for (target, keys) in prompts {
            for key in keys { XCTAssertTrue(project.contains("INFOPLIST_KEY_\(key): "), "\(target): English \(key) is in project.yml") }
            for language in localizedLanguages {
                let data = try Data(contentsOf: iosRoot.appendingPathComponent("\(target)/\(language.rawValue).lproj/InfoPlist.strings"))
                let table = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
                XCTAssertEqual(Set(table.keys), Set(keys), "\(target) / \(language.rawValue)")
                for (key, value) in table {
                    XCTAssertFalse(value.trimmingCharacters(in: .whitespaces).isEmpty, "\(target) / \(language.rawValue): \(key)")
                    XCTAssertFalse(project.contains("INFOPLIST_KEY_\(key): \(value)\n"), "\(target) / \(language.rawValue): \(key) is still English")
                }
            }
        }
    }

    func testExplicitLanguageLoadsItsResourceBundleAndSystemUsesTheOriginalBundle() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).bundle")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let info = ["CFBundleIdentifier": "app.passvault.localization-tests", "CFBundleDevelopmentRegion": "en"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: folder.appendingPathComponent("Info.plist"))
        let labels: [(AppLanguage, String)] = [
            (.english, "Settings"), (.simplifiedChinese, "设置"), (.traditionalChinese, "設定"),
            (.japanese, "設定"), (.korean, "설정"), (.thai, "การตั้งค่า"),
            (.french, "Paramètres"), (.spanish, "Configuración"), (.german, "Einstellungen"),
        ]
        for (language, _) in labels {
            let localization = "\(language.rawValue).lproj"
            try FileManager.default.copyItem(at: appResources.appendingPathComponent(localization), to: folder.appendingPathComponent(localization))
        }
        let bundle = try XCTUnwrap(Bundle(url: folder))
        for (language, expected) in labels {
            XCTAssertEqual(language.bundle(in: bundle).localizedString(forKey: "main_settings", value: nil, table: nil), expected)
        }
        XCTAssertEqual(AppLanguage.system.bundle(in: bundle), bundle)
    }
}
