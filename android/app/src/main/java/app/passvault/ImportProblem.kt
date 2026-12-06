package app.passvault

import androidx.annotation.StringRes
import java.util.Locale

/** Import failures the user can act on, each with its message ID in localization/ and its English text (ImportProblemTest checks they match). */
enum class ImportError(@StringRes val text: Int, val english: String) {
    EMPTY(R.string.import_err_empty, "The file is empty."),
    CSV(R.string.import_err_csv, "Unrecognised CSV. PassVault reads exports with name or URL columns and username, password or notes columns."),
    CSV_DUPLICATE(R.string.import_err_csv_duplicate, "The CSV has duplicate column names."),
    CSV_COLUMNS(R.string.import_err_csv_columns, "A CSV row has the wrong number of columns."),
    CSV_QUOTES(R.string.import_err_csv_quotes, "The CSV is damaged: a quoted field is not closed, or a quote is out of place."),
    CSV_TOO_LARGE(R.string.import_err_csv_too_large, "The CSV exceeds 16 MiB."),
    CSV_TOO_MANY(R.string.import_err_csv_too_many, "The CSV has more than 10,000 rows or 256 columns."),
    KEEPER_CSV(R.string.import_err_keeper_csv, "Expected Password Keeper CSV columns: name, username, password."),
    JSON(R.string.import_err_json, "Unrecognised JSON file. PassVault reads Bitwarden JSON exports."),
    BITWARDEN_ENCRYPTED(R.string.import_err_bitwarden_encrypted, "This Bitwarden export is encrypted. Export again choosing \"JSON\" (not \"JSON (Encrypted)\")."),
    ZIP(R.string.import_err_zip, "Unrecognised zip file. PassVault reads 1Password .1pux exports."),
    ZIP_DAMAGED(R.string.import_err_zip_damaged, "The zip file is damaged."),
    ZIP_TOO_LARGE(R.string.import_err_zip_too_large, "The export is too large."),
    ZIP_COMPRESSION(R.string.import_err_zip_compression, "The zip file uses a compression PassVault does not support."),
    XML(R.string.import_err_xml, "Unrecognised XML file. PassVault reads KeePass XML exports."),
    KDBX_NOT(R.string.import_err_kdbx_not, "Not a KeePass database."),
    KDBX_VERSION(R.string.import_err_kdbx_version, "This KeePass database version is not supported. Save it with KeePass 2 or KeePassXC (KDBX 3.1 or 4) first."),
    KDBX_CREDENTIALS(R.string.import_err_kdbx_credentials, "Enter the database password or choose its key file."),
    KDBX_TWOFISH(R.string.import_err_kdbx_twofish, "This database is encrypted with Twofish. In KeePass, change the encryption to AES or ChaCha20 (Database settings, Security), save, and import again."),
    KDBX_CIPHER(R.string.import_err_kdbx_cipher, "This database uses an encryption PassVault does not support."),
    KDBX_KDF(R.string.import_err_kdbx_kdf, "This database uses a key derivation PassVault does not support."),
    KDBX_PROTECTION(R.string.import_err_kdbx_protection, "This database protects its fields with a method PassVault does not support."),
    KDBX_TOO_COSTLY(R.string.import_err_kdbx_too_costly, "This database's key settings need more memory or time than a phone can provide. Lower them in KeePass (Database settings, Security) and export again."),
    KDBX_MEMORY(R.string.import_err_kdbx_memory, "Not enough memory to open this database on this phone."),
    KDBX_KEY_FILE(R.string.import_err_kdbx_key_file, "The key file is damaged."),
    KDBX_TOO_LARGE(R.string.import_err_kdbx_too_large, "The database is too large."),
    KDBX_DAMAGED(R.string.import_err_kdbx_damaged, "The KeePass file is damaged or not supported."),
    PKB_NOT(R.string.import_err_pkb_not, "Not a Password Keeper backup."),
    PKB_VERSION(R.string.import_err_pkb_version, "Unsupported Password Keeper backup version %d."),
    PKB_DAMAGED(R.string.import_err_pkb_damaged, "The backup is damaged (integrity check failed)."),
}

/** A failed import: the app shows [error] in its language (MainActivity.errorText); the message is English, for logs and tests. */
class ImportProblem(val error: ImportError, vararg val args: Any, cause: Throwable? = null) :
    IllegalArgumentException(String.format(Locale.ROOT, error.english, *args), cause)

/** Throws [error] unless [condition] holds, as require() does with a message. */
fun requireImport(condition: Boolean, error: ImportError) { if (!condition) throw ImportProblem(error) }
