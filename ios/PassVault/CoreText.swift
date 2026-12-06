import Foundation
import VaultCore

// The text of VaultCore's values in the app's language. VaultCore returns what happened; the app says it, by message ID.

extension PasswordProblem: LocalizedMessage {
    var text: String {
        switch self {
        case .tooShort: L.app_pw_min_length
        case .tooLong: L.app_pw_max_bytes
        case .noUppercase: L.app_pw_upper
        case .noLowercase: L.app_pw_lower
        case .noDigit: L.app_pw_digit
        case .noSymbol: L.app_pw_symbol
        }
    }
}

extension SeedProblem: LocalizedMessage {
    var text: String {
        switch self {
        case .wordCount: L.seed_words_hint
        case .invalid: L.seed_chip_invalid
        case .checksum: L.seed_err_checksum
        case .wordlist: localizedDescription
        case .noWalletName: L.seed_wallet_name
        case .emptyKey: L.seed_err_key_empty
        case .keyHasSpaces: L.seed_err_key_spaces
        case .keyTooShort: L.seed_err_key_short
        }
    }
}

extension ImportProblem: LocalizedMessage {
    var text: String {
        switch self {
        case .empty: L.import_err_empty
        case .csv: L.import_err_csv
        case .csvDuplicate: L.import_err_csv_duplicate
        case .csvColumns: L.import_err_csv_columns
        case .csvQuotes: L.import_err_csv_quotes
        case .csvTooLarge: L.import_err_csv_too_large
        case .csvTooMany: L.import_err_csv_too_many
        case .keeperCSV: L.import_err_keeper_csv
        case .json: L.import_err_json
        case .bitwardenEncrypted: L.import_err_bitwarden_encrypted
        case .zip: L.import_err_zip
        case .zipDamaged: L.import_err_zip_damaged
        case .zipTooLarge: L.import_err_zip_too_large
        case .zipCompression: L.import_err_zip_compression
        case .xml: L.import_err_xml
        case .kdbxNot: L.import_err_kdbx_not
        case .kdbxVersion: L.import_err_kdbx_version
        case .kdbxCredentials: L.import_err_kdbx_credentials
        case .kdbxTwofish: L.import_err_kdbx_twofish
        case .kdbxCipher: L.import_err_kdbx_cipher
        case .kdbxKDF: L.import_err_kdbx_kdf
        case .kdbxProtection: L.import_err_kdbx_protection
        case .kdbxTooCostly: L.import_err_kdbx_too_costly
        case .kdbxKeyFile: L.import_err_kdbx_key_file
        case .kdbxTooLarge: L.import_err_kdbx_too_large
        case .kdbxDamaged: L.import_err_kdbx_damaged
        case .pkbNot: L.import_err_pkb_not
        case .pkbVersion(let version): L.import_err_pkb_version(version)
        case .pkbDamaged: L.import_err_pkb_damaged
        }
    }
}

extension EntropyFailure: LocalizedMessage {
    var text: String { L.seed_err_randomness }
}

extension WalletPrivateKey.Format {
    var text: String {
        switch self {
        case .hex: L.seed_fmt_hex
        case .wif: L.seed_fmt_wif
        case .unrecognized: L.seed_fmt_unknown
        }
    }
}

extension VaultTab {
    var title: String {
        switch self {
        case .passwords: L.main_passwords
        case .seed: L.main_seed_phrases
        case .totp: L.totp_tab
        }
    }
}

extension AppTheme {
    var title: String {
        switch self {
        case .system: L.seed_theme_system
        case .light: L.seed_theme_light
        case .dark: L.seed_theme_dark
        }
    }
}

extension AppLanguage {
    /// Each language in its own name, whatever the app's language; only the system default is translated.
    var title: String { self == .system ? L.main_language_system : label }
}

extension BiometricAvailability {
    /// The settings row's status line while biometric unlock is off.
    var offSummary: String {
        switch self {
        case .available: L.main_off
        case .notEnrolled: L.main_biometric_not_enrolled
        case .unsupported: L.main_biometric_unsupported
        case .unavailable: L.main_biometric_unavailable
        }
    }
}

extension AutofillIdentities.Skip {
    /// The AutoFill settings' line for the logins left out for this reason, listed in `names`.
    func text(_ names: String) -> String {
        switch self {
        case .noWebsite: L.ios_autofill_skip_no_website(names)
        case .badWebsite: L.ios_autofill_skip_unrecognized(names)
        case .noPassword: L.ios_autofill_skip_no_password(names)
        }
    }
}

/// Labels the app and importers store in English (the same on Android), shown in the app's language. A label the user typed is shown
/// as it is, and the stored label never changes.
func displayFieldLabel(_ label: String) -> String {
    switch label {
    case usernameLabel: L.app_label_username
    case passwordLabel: L.app_label_password
    case notesLabel: L.app_label_notes
    case questionLabel: L.app_label_question
    case seedPhraseLabel: L.app_label_seed
    case seedPassphraseLabel: L.app_label_passphrase
    case privateKeyLabel: L.main_private_key
    case titleLabel: L.app_label_title
    case websiteLabel: L.app_label_website
    case customLabel: L.app_label_custom
    case listLabel: L.app_label_list
    case listItemLabel: L.app_label_list_item
    case importedCustomLabel: L.app_label_imported_custom
    case cardHolderLabel: L.app_label_cardholder
    case cardNumberLabel: L.app_label_card_number
    case cardExpiryLabel: L.app_label_card_expiry
    case cardCodeLabel: L.app_label_card_code
    case cardPinLabel: L.app_label_card_pin
    case ageKeyLabel: L.files_import_label
    default: label
    }
}
