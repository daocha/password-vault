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
    // Import failures are shown in the app's language: each has its catalog message, whose English is the error's description, and the
    // app shows that message (CoreText.swift).
    let coreText = try String(contentsOf: ios.appendingPathComponent("PassVault/CoreText.swift"), encoding: .utf8)
    for problem in ImportProblem.allCases {
        let id = problem.messageID
        let template = english[id] ?? ""
        let shown = if case .pkbVersion(let version) = problem { String(format: template, version) } else { template }
        try check(shown == problem.errorDescription, "\(id): the English matches the catalog")
        try check(coreText.contains(" L.\(id)"), "\(id): the app shows it by message ID")
        for language in languages {
            try check(try table("PassVault/\(language).lproj/Localizable.strings")[id].map { $0 != template } == true, "\(id) is translated (\(language))")
        }
    }
    // The parser every CSV import uses, and the PassVault / Password Keeper importer, report typed problems too (as Android's ImportProblemTest).
    func problem(_ action: () throws -> Void) -> ImportProblem? {
        do { try action(); return nil } catch { return error as? ImportProblem }
    }
    try check(problem { _ = try VaultCSV.parse("name,\"unclosed\n") } == .csvQuotes && problem { _ = try VaultCSV.parse("na\"me,x\n") } == .csvQuotes
              && problem { _ = try VaultCSV.parse((0...256).map(String.init).joined(separator: ",")) } == .csvTooMany
              && problem { _ = try VaultCSV.importRecords("name,username,password\nmail,me\n") } == .csvColumns
              && problem { _ = try VaultCSV.importRecords("") } == .empty
              && problem { _ = try Importers.importPlain(Data("name,password\n\"Mail,secret\n".utf8)) } == .csvQuotes, "CSV problems are typed for the app to translate")
    // Dates follow the app's language, not the system locale.
    let date = Date(timeIntervalSince1970: 1_796_549_400), utc = TimeZone(identifier: "UTC")!
    try check(AppLanguage.german.format(date, date: .abbreviated, time: .omitted, timeZone: utc).contains("Dez")
              && AppLanguage.japanese.format(date, date: .abbreviated, time: .omitted, timeZone: utc).contains("2026年")
              && AppLanguage.english.format(date, date: .abbreviated, time: .omitted, timeZone: utc).contains("Dec"), "dates are formatted in the app's language")
}
