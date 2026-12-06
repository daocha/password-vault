import Foundation
import VaultCore

/// Every language translates the system permission prompts, and every string table has the same keys as English.
func localizationChecks() throws {
    let ios = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let project = try String(contentsOf: ios.appendingPathComponent("project.yml"), encoding: .utf8)
    func table(_ path: String) throws -> [String: String] {
        try PropertyListSerialization.propertyList(from: Data(contentsOf: ios.appendingPathComponent(path)), format: nil) as! [String: String]
    }
    let languages = AppLanguage.allCases.filter { $0 != .system && $0 != .english }.map(\.rawValue)
    for (target, keys) in [("PassVault", ["NSFaceIDUsageDescription", "NSCameraUsageDescription"]), ("AutoFill", ["NSFaceIDUsageDescription"])] {
        let english = try table("\(target)/en.lproj/Localizable.strings")
        for language in languages {
            let prompts = try table("\(target)/\(language).lproj/InfoPlist.strings")
            try check(Set(prompts.keys) == Set(keys), "\(target) translates its permission prompts (\(language))")
            try check(prompts.values.allSatisfy { !$0.isEmpty && !project.contains(": \($0)\n") }, "\(target) permission prompts are not left in English (\(language))")
            try check(Set(try table("\(target)/\(language).lproj/Localizable.strings").keys) == Set(english.keys), "\(target) has every string in \(language)")
        }
    }
    // The backup reminder words its age as Android does, in the app's language.
    let english = try table("PassVault/en.lproj/Localizable.strings")
    try check(["backup_today", "backup_yesterday", "backup_days_ago", "backup_last_value"].allSatisfy { english[$0] != nil }, "backup age strings are in the catalog")
    for language in languages {
        let translated = try table("PassVault/\(language).lproj/Localizable.strings")
        try check(translated["backup_days_ago"]?.contains("%lld") == true && translated["backup_today"] != english["backup_today"], "backup age is translated (\(language))")
    }
    // Dates follow the app's language, not the system locale.
    let date = Date(timeIntervalSince1970: 1_796_549_400), utc = TimeZone(identifier: "UTC")!
    try check(AppLanguage.german.format(date, date: .abbreviated, time: .omitted, timeZone: utc).contains("Dez")
              && AppLanguage.japanese.format(date, date: .abbreviated, time: .omitted, timeZone: utc).contains("2026年")
              && AppLanguage.english.format(date, date: .abbreviated, time: .omitted, timeZone: utc).contains("Dec"), "dates are formatted in the app's language")
}
