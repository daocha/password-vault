import XCTest
import VaultCore
@testable import PassVault

/// The app names its text by message ID (L10n.swift) and shows VaultCore's values and errors in the chosen language.
@MainActor final class LocalizedTextTests: XCTestCase {
    private func inLanguage(_ language: AppLanguage, _ body: () throws -> Void) rethrows {
        let settings = AppSettings.shared, before = settings.language
        defer { settings.language = before }
        settings.language = language
        try body()
    }

    func testTextIsLookedUpByMessageIDInTheChosenLanguage() {
        inLanguage(.german) {
            XCTAssertEqual(L.main_passwords, "Passwörter")
            XCTAssertEqual(L.ios_autofill_skip_no_website("Bank"), "Nicht angezeigt, keine Website: Bank")
        }
        inLanguage(.simplifiedChinese) { XCTAssertEqual(L.main_passwords, "密码") }
        inLanguage(.english) { XCTAssertEqual(L.main_passwords, "Passwords") }
    }

    func testVaultCoreErrorsAndProblemsAreShownInTheChosenLanguage() {
        inLanguage(.simplifiedChinese) {
            XCTAssertEqual(localizedError(VaultError.fileTooLarge), "文件过大。")
            XCTAssertEqual(localizedError(PasswordProblem.tooShort), "请至少使用 12 个字符。")
            XCTAssertEqual(localizedError(SeedProblem.checksum), "校验和不匹配，请检查单词及其顺序。")
            XCTAssertEqual(WalletPrivateKey.format(String(repeating: "ab", count: 32)).text, "十六进制 · 32 字节")
            XCTAssertEqual(AppLanguage.system.title, "系统默认")
            XCTAssertEqual(AppLanguage.german.title, "Deutsch", "each language keeps its own name")
            // Text an error already carries, and other errors' own text, are shown as they are.
            XCTAssertEqual(localizedError(VaultError.invalid("已翻译")), "已翻译")
        }
    }

    func testStoredLabelsStayEnglishAndAreShownTranslated() {
        inLanguage(.german) {
            XCTAssertEqual(displayFieldLabel(usernameLabel), "Benutzername")
            XCTAssertEqual(displayFieldLabel("Username"), "Benutzername", "the stored label is the English word, as on Android")
            XCTAssertEqual(displayFieldLabel("Mein Feld"), "Mein Feld", "a label the user typed is shown as it is")
        }
        XCTAssertEqual(VaultRecord().fields.map(\.label), [usernameLabel, passwordLabel, notesLabel])
    }
}
