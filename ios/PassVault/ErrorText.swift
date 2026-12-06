import Foundation
import VaultCore

/// An error's message in the app's language. PassVault's own errors are looked up by message ID; `VaultError.invalid` already
/// carries its text, and other errors keep the system's words. Compiled into the app and the AutoFill extension, each with its own `L`.
func localizedError(_ error: Error) -> String {
    if let error = error as? VaultError {
        switch error {
        case .authentication: return L.ios_incorrect_password_or_damaged
        case .locked: return L.ios_vault_locked
        case .erased: return L.ios_vault_erased_after_attempts
        case .newerBackup: return L.main_newer_backup
        case .newerVault: return L.main_newer_vault
        case .fileTooLarge: return L.main_file_too_large
        case .invalid, .cancelled: break
        }
    }
    return (error as? any LocalizedMessage)?.text ?? error.localizedDescription
}

/// An error whose text the target that shows it gives by message ID, such as the password policy's problems in the app.
protocol LocalizedMessage: Error {
    var text: String { get }
}
