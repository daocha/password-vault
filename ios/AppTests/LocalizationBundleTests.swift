import XCTest
import VaultCore

final class LocalizationBundleTests: XCTestCase {
    func testAllSupportedLocalesShipInTheAppAndAutoFill() throws {
        let app = Bundle.main
        let plugIns = try XCTUnwrap(app.builtInPlugInsURL)
        let autofill = try XCTUnwrap(Bundle(url: plugIns.appendingPathComponent("PassVaultAutoFill.appex")))
        let supported = Set(AppLanguage.allCases.filter { $0 != .system }.map(\.rawValue))

        for bundle in [app, autofill] {
            let missing = supported.subtracting(bundle.localizations)
            XCTAssertTrue(missing.isEmpty, "\(bundle.bundleURL.lastPathComponent) is missing \(missing.sorted())")
        }
    }
}
