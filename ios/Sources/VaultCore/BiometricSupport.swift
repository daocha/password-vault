import Foundation
import LocalAuthentication

/// Whether biometric unlock can be turned on, from what LocalAuthentication reports. Mirrors Android's `BiometricSupport`.
public enum BiometricAvailability: Equatable, Sendable {
    case available, notEnrolled, unsupported, unavailable

    /// `code` is the LAError code `canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics)` reported (nil when it succeeded);
    /// `hasSensor` is whether the device has Face ID or Touch ID at all (`biometryType != .none`).
    public init(laErrorCode code: Int?, hasSensor: Bool) {
        switch code {
        case nil: self = .available
        case LAError.Code.biometryNotEnrolled.rawValue: self = .notEnrolled
        // biometryNotAvailable also means Face ID was denied to the app, which Settings can undo; only a missing sensor is permanent.
        case LAError.Code.biometryNotAvailable.rawValue where !hasSensor: self = .unsupported
        default: self = .unavailable
        }
    }

    /// The device's current answer.
    public static func current() -> BiometricAvailability {
        let context = LAContext(); var error: NSError?
        let ok = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        return BiometricAvailability(laErrorCode: ok ? nil : (error?.code ?? LAError.Code.biometryNotAvailable.rawValue), hasSensor: context.biometryType != .none)
    }

    /// For debug builds: the LocalAuthentication error code and sensor type behind `current()`, e.g. "LAError -6 · sensor touchID · Mac".
    public static var debugDetails: String {
        let context = LAContext(); var error: NSError?
        let ok = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        let sensor: String
        switch context.biometryType {
        case .none: sensor = "none"
        case .touchID: sensor = "touchID"
        case .faceID: sensor = "faceID"
        case .opticID: sensor = "opticID"
        @unknown default: sensor = "other \(context.biometryType.rawValue)"
        }
        let result = ok ? "ready" : "LAError \(error?.code ?? 0) \(error?.domain ?? "")"
        return result + " · sensor " + sensor + (ProcessInfo.processInfo.isiOSAppOnMac ? " · Mac" : "")
    }

    /// The SF Symbol for this device's biometric unlock, wherever the app offers it (lock screen, Settings, AutoFill).
    public static var systemImage: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return systemImage(biometryType: context.biometryType, onMac: ProcessInfo.processInfo.isiOSAppOnMac)
    }

    /// The iPad app on a Mac unlocks with Touch ID; elsewhere the device's sensor decides, and Face ID when it reports none.
    public static func systemImage(biometryType: LABiometryType, onMac: Bool) -> String {
        biometryType == .touchID || onMac ? "touchid" : "faceid"
    }

    /// The switch can always turn biometric unlock off; turning it on needs Face ID or Touch ID ready to use.
    public func canToggle(enabled: Bool) -> Bool { enabled || self == .available }
}
