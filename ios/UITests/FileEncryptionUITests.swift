import XCTest

/// File encryption opened from the vault's toolbar: a key in the list opens its entry, as on Android, and "Back up now" goes
/// straight to Export encrypted backup. It used to open the top of Settings instead, leaving the new key without a backup.
final class FileEncryptionUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testAKeyOpensItsEntryAndBackUpNowOpensTheEncryptedExport() {
        let app = XCUIApplication()
        app.launch()
        app.createOrUnlockVault()
        turnOffAutomaticBackup(app)
        let files = app.buttons["vault.fileEncryption"]
        XCTAssertTrue(files.waitForExistence(timeout: 30), app.debugDescription)
        files.tap()

        // A new key is never in the last backup, so "Back up now" always shows after creating one, even when an earlier test
        // made a key and backed it up.
        // The list makes its rows only as they scroll into view: wait for the screen, then scroll to New key.
        XCTAssertTrue(app.navigationBars["File encryption"].waitForExistence(timeout: 10), app.debugDescription)
        let create = app.buttons["fileEncryption.create"]
        XCTAssertTrue(bringFullyIntoView(create, in: app), app.debugDescription)
        create.tap()
        let understand = app.switches["fileKey.understand"]
        XCTAssertTrue(understand.waitForExistence(timeout: 10), app.debugDescription)
        understand.tap()
        if understand.value as? String != "1" { understand.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap() }
        XCTAssertEqual(understand.value as? String, "1")
        app.buttons["fileKey.save"].tap()

        let backUp = app.buttons["fileEncryption.backup"]
        XCTAssertTrue(backUp.waitForExistence(timeout: 60), "the key was created: \(app.debugDescription)")

        // As on Android: Encrypt and Decrypt side by side, and the public key on one line as its first 24 and last 8 characters.
        let encrypt = app.buttons["fileEncryption.encrypt"], decrypt = app.buttons["fileEncryption.decrypt"]
        for _ in 0..<5 where !(encrypt.exists && encrypt.isHittable) { app.swipeDown() }
        XCTAssertTrue(encrypt.isHittable && decrypt.isHittable, app.debugDescription)
        XCTAssertEqual(encrypt.frame.midY, decrypt.frame.midY, accuracy: 2, "on one row")
        XCTAssertLessThan(encrypt.frame.maxX, decrypt.frame.minX, "Encrypt on the left")
        let shortKey = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "age1pq1", "…")).firstMatch
        XCTAssertTrue(shortKey.exists && shortKey.label.count == 33, app.debugDescription)

        let key = app.buttons["fileEncryption.key"].firstMatch
        XCTAssertTrue(bringFullyIntoView(key, in: app), app.debugDescription)
        key.tap()
        XCTAssertTrue(app.descendants(matching: .any)["entry.fileKeyHint"].waitForExistence(timeout: 10), "the key's entry opens: \(app.debugDescription)")
        app.buttons["Back"].tap()

        for _ in 0..<10 where !(backUp.exists && backUp.isHittable) { app.swipeDown() }
        XCTAssertTrue(backUp.isHittable, app.debugDescription)
        backUp.tap()
        // The encrypted export asks for the app password; the top of Settings has no password field.
        XCTAssertTrue(app.buttons["settings.panel.done"].waitForExistence(timeout: 15), "the export panel opens: \(app.debugDescription)")
        XCTAssertTrue(app.secureTextFields.firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["settings.panel.done"].tap()
        XCTAssertTrue(app.buttons["settings.language"].waitForExistence(timeout: 10), "Settings stays open below: \(app.debugDescription)")
    }

    /// As on Android, a pasted key is checked as it is typed: a malformed one is flagged and cannot be imported.
    func testImportFlagsAMalformedKeyAndAllowsOnlyAWellFormedOne() {
        let app = XCUIApplication()
        app.launch()
        app.createOrUnlockVault()
        let files = app.buttons["vault.fileEncryption"]
        XCTAssertTrue(files.waitForExistence(timeout: 30), app.debugDescription)
        files.tap()
        // The list makes its rows only as they scroll into view: wait for the screen, then scroll to Import key.
        XCTAssertTrue(app.navigationBars["File encryption"].waitForExistence(timeout: 10), app.debugDescription)
        let importKey = app.buttons["fileEncryption.import"]
        XCTAssertTrue(bringFullyIntoView(importKey, in: app), app.debugDescription)
        importKey.tap()

        // The only password field in the sheet (iOS labels it "File encryption key").
        let field = app.secureTextFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), app.debugDescription)
        let save = app.buttons["fileKey.save"], invalid = app.descendants(matching: .any)["fileKey.invalid"]
        XCTAssertFalse(save.isEnabled, "nothing to import yet")
        XCTAssertFalse(invalid.exists)
        field.tap()
        field.typeText("AGE-SECRET-KEY-1NOTAKEY")
        XCTAssertTrue(invalid.waitForExistence(timeout: 5), "the malformed key is flagged: \(app.debugDescription)")
        XCTAssertFalse(save.isEnabled, "a malformed key cannot be imported")

        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 40))
        // A valid classic key with its checksum (as in the iOS file key checks). The test cancels without importing it.
        field.typeText("AGE-SECRET-KEY-1GFPYYSJZGFPYYSJZGFPYYSJZGFPYYSJZGFPYYSJZGFPYYSJZGFPQ4EGAEX")
        XCTAssertTrue(invalid.waitForNonExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(save.isEnabled, "a well-formed key can be imported")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 10), app.debugDescription)
    }

    /// XCUITest calls a button at the screen's bottom edge hittable, but its middle can be off screen, where a tap does nothing.
    /// Swipes until the whole button is above the home indicator.
    private func bringFullyIntoView(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        let bottom = app.windows.firstMatch.frame.maxY - 34
        for _ in 0..<8 {
            if element.exists && element.isHittable && element.frame.maxY <= bottom { return true }
            app.swipeUp()
        }
        return element.exists && element.isHittable && element.frame.maxY <= bottom
    }

    /// AutoBackupUITests leaves automatic backup on, and then each new key is backed up at once and "Back up now" never shows.
    private func turnOffAutomaticBackup(_ app: XCUIApplication) {
        let settings = app.buttons["vault.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 30), app.debugDescription)
        settings.tap()
        XCTAssertTrue(app.buttons["settings.language"].waitForExistence(timeout: 10), app.debugDescription)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Automatic backup")).firstMatch
        XCTAssertTrue(bringFullyIntoView(row, in: app), app.debugDescription)
        // The row reads "Automatic backup, Off" or "Automatic backup, On · <folder>".
        if !row.label.hasSuffix("Off") {
            row.tap()
            // Turn off is at the bottom edge of the half-height panel; swiping up opens the panel fully. It also closes the panel.
            let turnOff = app.buttons["Turn off"]
            XCTAssertTrue(app.buttons["settings.panel.done"].waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertTrue(bringFullyIntoView(turnOff, in: app), app.debugDescription)
            turnOff.tap()
            XCTAssertTrue(app.buttons["settings.panel.done"].waitForNonExistence(timeout: 10), app.debugDescription)
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == %@", "Automatic backup, Off")).firstMatch.waitForExistence(timeout: 10),
                          "automatic backup is off: \(app.debugDescription)")
        }
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.buttons["settings.language"].waitForNonExistence(timeout: 10), app.debugDescription)
    }
}
