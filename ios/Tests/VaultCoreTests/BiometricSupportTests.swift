import Foundation
import LocalAuthentication
import XCTest
@testable import VaultCore

final class BiometricSupportTests: XCTestCase {
    private var appResources: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("PassVault")
    }

    func testLocalAuthenticationAnswersMapToAvailability() {
        XCTAssertEqual(BiometricAvailability(laErrorCode: nil, hasSensor: true), .available)
        XCTAssertEqual(BiometricAvailability(laErrorCode: LAError.Code.biometryNotEnrolled.rawValue, hasSensor: true), .notEnrolled)
        // No Face ID or Touch ID at all: biometric unlock can never be turned on.
        XCTAssertEqual(BiometricAvailability(laErrorCode: LAError.Code.biometryNotAvailable.rawValue, hasSensor: false), .unsupported)
        // A sensor the app was denied, or one locked out, can come back from Settings.
        XCTAssertEqual(BiometricAvailability(laErrorCode: LAError.Code.biometryNotAvailable.rawValue, hasSensor: true), .unavailable)
        XCTAssertEqual(BiometricAvailability(laErrorCode: LAError.Code.biometryLockout.rawValue, hasSensor: true), .unavailable)
        XCTAssertEqual(BiometricAvailability(laErrorCode: LAError.Code.passcodeNotSet.rawValue, hasSensor: true), .unavailable)
    }

    func testTheSwitchCanAlwaysTurnBiometricsOffButOnlyOnWhenReady() {
        XCTAssertTrue(BiometricAvailability.available.canToggle(enabled: false))
        for availability in [BiometricAvailability.notEnrolled, .unsupported, .unavailable] {
            XCTAssertFalse(availability.canToggle(enabled: false), "\(availability) cannot turn biometrics on")
            XCTAssertTrue(availability.canToggle(enabled: true), "\(availability) can still turn biometrics off")
        }
    }

    func testTheIconMatchesTheSensorAndTheMacUsesTouchID() {
        XCTAssertEqual(BiometricAvailability.systemImage(biometryType: .faceID, onMac: false), "faceid")
        XCTAssertEqual(BiometricAvailability.systemImage(biometryType: .touchID, onMac: false), "touchid")
        XCTAssertEqual(BiometricAvailability.systemImage(biometryType: .none, onMac: false), "faceid")
        XCTAssertEqual(BiometricAvailability.systemImage(biometryType: .none, onMac: true), "touchid")
        XCTAssertEqual(BiometricAvailability.systemImage(biometryType: .touchID, onMac: true), "touchid")
    }

    func testEveryStatusLineIsTranslated() throws {
        for language in ["en", "zh-Hans", "zh-Hant"] {
            let data = try Data(contentsOf: appResources.appendingPathComponent("\(language).lproj/Localizable.strings"))
            let table = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
            // The app's BiometricAvailability.offSummary (CoreText.swift) shows these.
            for key in ["main_off", "main_biometric_not_enrolled", "main_biometric_unsupported", "main_biometric_unavailable"] {
                XCTAssertNotNil(table[key], "\(language) lacks \(key)")
            }
        }
    }
}
