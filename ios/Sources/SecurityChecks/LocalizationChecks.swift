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
}
