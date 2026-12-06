import Foundation

/// An import failure the user can act on, the same set as Android's ImportError. `messageID` is its message in localization/shared:
/// the app shows it in its language (CoreText.swift). `errorDescription` is the English, for logs and tests; the security checks
/// compare it with the catalog.
public enum ImportProblem: Error, LocalizedError, Equatable, Sendable {
    case empty, csv, csvDuplicate, csvColumns, csvQuotes, csvTooLarge, csvTooMany, keeperCSV, json, bitwardenEncrypted, zip, zipDamaged, zipTooLarge, zipCompression, xml
    case kdbxNot, kdbxVersion, kdbxCredentials, kdbxTwofish, kdbxCipher, kdbxKDF, kdbxProtection, kdbxTooCostly, kdbxKeyFile, kdbxTooLarge, kdbxDamaged
    case pkbNot, pkbVersion(Int), pkbDamaged

    public static let allCases: [ImportProblem] = [.empty, .csv, .csvDuplicate, .csvColumns, .csvQuotes, .csvTooLarge, .csvTooMany, .keeperCSV, .json, .bitwardenEncrypted, .zip, .zipDamaged,
        .zipTooLarge, .zipCompression, .xml, .kdbxNot, .kdbxVersion, .kdbxCredentials, .kdbxTwofish, .kdbxCipher, .kdbxKDF, .kdbxProtection,
        .kdbxTooCostly, .kdbxKeyFile, .kdbxTooLarge, .kdbxDamaged, .pkbNot, .pkbVersion(3), .pkbDamaged]

    public var messageID: String {
        switch self {
        case .empty: "import_err_empty"
        case .csv: "import_err_csv"
        case .csvDuplicate: "import_err_csv_duplicate"
        case .csvColumns: "import_err_csv_columns"
        case .csvQuotes: "import_err_csv_quotes"
        case .csvTooLarge: "import_err_csv_too_large"
        case .csvTooMany: "import_err_csv_too_many"
        case .keeperCSV: "import_err_keeper_csv"
        case .json: "import_err_json"
        case .bitwardenEncrypted: "import_err_bitwarden_encrypted"
        case .zip: "import_err_zip"
        case .zipDamaged: "import_err_zip_damaged"
        case .zipTooLarge: "import_err_zip_too_large"
        case .zipCompression: "import_err_zip_compression"
        case .xml: "import_err_xml"
        case .kdbxNot: "import_err_kdbx_not"
        case .kdbxVersion: "import_err_kdbx_version"
        case .kdbxCredentials: "import_err_kdbx_credentials"
        case .kdbxTwofish: "import_err_kdbx_twofish"
        case .kdbxCipher: "import_err_kdbx_cipher"
        case .kdbxKDF: "import_err_kdbx_kdf"
        case .kdbxProtection: "import_err_kdbx_protection"
        case .kdbxTooCostly: "import_err_kdbx_too_costly"
        case .kdbxKeyFile: "import_err_kdbx_key_file"
        case .kdbxTooLarge: "import_err_kdbx_too_large"
        case .kdbxDamaged: "import_err_kdbx_damaged"
        case .pkbNot: "import_err_pkb_not"
        case .pkbVersion: "import_err_pkb_version"
        case .pkbDamaged: "import_err_pkb_damaged"
        }
    }

    public var errorDescription: String? {
        switch self {
        case .empty: "The file is empty."
        case .csv: "Unrecognised CSV. PassVault reads exports with name or URL columns and username, password or notes columns."
        case .csvDuplicate: "The CSV has duplicate column names."
        case .csvColumns: "A CSV row has the wrong number of columns."
        case .csvQuotes: "The CSV is damaged: a quoted field is not closed, or a quote is out of place."
        case .csvTooLarge: "The CSV exceeds 16 MiB."
        case .csvTooMany: "The CSV has more than 10,000 rows or 256 columns."
        case .keeperCSV: "Expected Password Keeper CSV columns: name, username, password."
        case .json: "Unrecognised JSON file. PassVault reads Bitwarden JSON exports."
        case .bitwardenEncrypted: "This Bitwarden export is encrypted. Export again choosing \"JSON\" (not \"JSON (Encrypted)\")."
        case .zip: "Unrecognised zip file. PassVault reads 1Password .1pux exports."
        case .zipDamaged: "The zip file is damaged."
        case .zipTooLarge: "The export is too large."
        case .zipCompression: "The zip file uses a compression PassVault does not support."
        case .xml: "Unrecognised XML file. PassVault reads KeePass XML exports."
        case .kdbxNot: "Not a KeePass database."
        case .kdbxVersion: "This KeePass database version is not supported. Save it with KeePass 2 or KeePassXC (KDBX 3.1 or 4) first."
        case .kdbxCredentials: "Enter the database password or choose its key file."
        case .kdbxTwofish: "This database is encrypted with Twofish. In KeePass, change the encryption to AES or ChaCha20 (Database settings, Security), save, and import again."
        case .kdbxCipher: "This database uses an encryption PassVault does not support."
        case .kdbxKDF: "This database uses a key derivation PassVault does not support."
        case .kdbxProtection: "This database protects its fields with a method PassVault does not support."
        case .kdbxTooCostly: "This database's key settings need more memory or time than a phone can provide. Lower them in KeePass (Database settings, Security) and export again."
        case .kdbxKeyFile: "The key file is damaged."
        case .kdbxTooLarge: "The database is too large."
        case .kdbxDamaged: "The KeePass file is damaged or not supported."
        case .pkbNot: "Not a Password Keeper backup."
        case .pkbVersion(let version): "Unsupported Password Keeper backup version \(version)."
        case .pkbDamaged: "The backup is damaged (integrity check failed)."
        }
    }
}
