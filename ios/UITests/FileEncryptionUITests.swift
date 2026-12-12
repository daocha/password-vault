import XCTest

/// File encryption opened from the vault's toolbar: a key in the list opens its entry, as on Android, and "Back up now" goes
/// straight to Export encrypted backup. It used to open the top of Settings instead, leaving the new key without a backup.
final class FileEncryptionUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testAKeyOpensItsEntryAndBackUpNowOpensTheEncryptedExport() {
        let app = XCUIApplication()
        app.launch()
        app.createOrUnlockVault()
        let files = app.buttons["vault.fileEncryption"]
        XCTAssertTrue(files.waitForExistence(timeout: 30), app.debugDescription)
        files.tap()

        // A new key is never in the last backup, so "Back up now" always shows after creating one, even when an earlier test
        // made a key and backed it up.
        let create = app.buttons["fileEncryption.create"]
        XCTAssertTrue(create.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.scrollUntilHittable(create), app.debugDescription)
        create.tap()
        let understand = app.switches["fileKey.understand"]
        XCTAssertTrue(understand.waitForExistence(timeout: 10), app.debugDescription)
        understand.tap()
        if understand.value as? String != "1" { understand.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap() }
        XCTAssertEqual(understand.value as? String, "1")
        app.buttons["fileKey.save"].tap()

        let backUp = app.buttons["fileEncryption.backup"]
        XCTAssertTrue(backUp.waitForExistence(timeout: 60), "the key was created: \(app.debugDescription)")

        let key = app.buttons["fileEncryption.key"].firstMatch
        XCTAssertTrue(app.scrollUntilHittable(key), app.debugDescription)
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
}
