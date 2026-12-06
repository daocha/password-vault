package app.passvault

import org.json.JSONArray

object VaultCSV {
    private val contentColumns = setOf("url", "username", "password", "extra", "name", "grouping", "fav", "customFields", "vaultFields")
    fun parse(text: String): List<List<String>> {
        requireImport(text.toByteArray().size <= Records.MAX_BYTES, ImportError.CSV_TOO_LARGE)
        val input = text.removePrefix("\uFEFF"); val rows = mutableListOf<List<String>>(); var row = mutableListOf<String>(); val value = StringBuilder()
        var quoted = false; var closed = false; var i = 0
        while (i < input.length) {
            val c = input[i]
            if (quoted) {
                if (c == '"') { if (i + 1 < input.length && input[i + 1] == '"') { value.append(c); i++ } else { quoted = false; closed = true } }
                else value.append(c)
            } else when {
                c == ',' -> { row.add(value.toString()); value.clear(); closed = false }
                c == '\r' || c == '\n' -> { row.add(value.toString()); rows.add(row); row = mutableListOf(); value.clear(); closed = false; if (c == '\r' && i + 1 < input.length && input[i + 1] == '\n') i++ }
                c == '"' && value.isEmpty() && !closed -> quoted = true
                else -> { requireImport(!closed && c != '"', ImportError.CSV_QUOTES); value.append(c) }
            }
            requireImport(rows.size <= 10001 && row.size <= 256, ImportError.CSV_TOO_MANY); i++
        }
        requireImport(!quoted, ImportError.CSV_QUOTES)
        if (value.isNotEmpty() || row.isNotEmpty() || closed) { row.add(value.toString()); rows.add(row) }
        // The last row, without a line break after it, gets the same limits.
        requireImport(rows.size <= 10001 && (rows.lastOrNull()?.size ?: 0) <= 256, ImportError.CSV_TOO_MANY)
        return rows
    }
    fun importRecords(text: String): List<VaultRecord> {
        val rows = parse(text); val header = rows.firstOrNull() ?: throw ImportProblem(ImportError.EMPTY)
        requireImport(header.toSet().size == header.size && header.containsAll(listOf("name", "username", "password")), ImportError.KEEPER_CSV)
        return Records.validate(rows.drop(1).filter { it != listOf("") }.map { row ->
            requireImport(row.size == header.size, ImportError.CSV_COLUMNS)
            val cells = header.zip(row).toMap()
            fun cell(name: String) = cells[name].orEmpty()
            fun label(name: String, fallback: String) = cell(name).ifEmpty { fallback }
            val native = cell("vaultFields")
            val fields = if (native.isNotEmpty()) {
                val array = JSONArray(native); (0 until array.length()).map { VaultField.from(array.getJSONObject(it)) }
            } else {
                val basic = listOf(VaultField(kind = FieldKind.username, label = label("usernameLabel", "Username"), value = cell("username")), VaultField(kind = FieldKind.password, label = label("passwordLabel", "Password"), value = cell("password")), VaultField(kind = FieldKind.note, label = label("notesLabel", "Notes"), value = cell("extra")))
                val custom = cell("customFields")
                basic + if (custom.isNotEmpty() && custom != "[]") listOf(VaultField(kind = FieldKind.password, label = "Imported custom fields (original)", value = custom)) else emptyList()
            }
            VaultRecord(name = cell("name"), website = cell("url"), group = cell("grouping"), favorite = cell("fav").lowercase() in listOf("1", "true"), fields = fields, legacy = cells.filterKeys { it !in contentColumns })
        })
    }
    fun exportRecords(records: List<VaultRecord>): String {
        val columns = listOf("url", "username", "password", "extra", "name", "grouping", "fav", "customFields", "lastModifiedTime", "uid", "usernameLabel", "passwordLabel", "websiteLabel", "notesLabel", "passwordSetDate", "flags", "imageIndex", "dataVersion", "vaultFields")
        fun quote(value: String) = "\"" + value.replace("\"", "\"\"") + "\""
        val lines = mutableListOf(columns.joinToString(",", transform = ::quote))
        // Seed phrases are only ever exported inside the encrypted backup.
        for (record in Records.validate(records).filter { it.type == RecordType.login }) {
            val cells = record.legacy.toMutableMap()
            cells["name"] = record.name; cells["url"] = record.website; cells["grouping"] = record.group; cells["fav"] = if (record.favorite) "1" else "0"
            cells["username"] = record.fields.firstOrNull { it.kind == FieldKind.username }?.value.orEmpty()
            cells["password"] = record.fields.firstOrNull { it.kind == FieldKind.password }?.value.orEmpty()
            cells["extra"] = record.fields.firstOrNull { it.kind == FieldKind.note }?.value.orEmpty()
            cells["usernameLabel"] = record.fields.firstOrNull { it.kind == FieldKind.username }?.label ?: "Username"
            cells["passwordLabel"] = record.fields.firstOrNull { it.kind == FieldKind.password }?.label ?: "Password"
            cells["notesLabel"] = record.fields.firstOrNull { it.kind == FieldKind.note }?.label ?: "Notes"
            cells["customFields"] = record.fields.firstOrNull { it.label == "Imported custom fields (original)" }?.value.orEmpty()
            cells["vaultFields"] = JSONArray(record.fields.map { it.json() }).toString()
            lines.add(columns.joinToString(",") { quote(cells[it].orEmpty()) })
        }
        return (lines.joinToString("\r\n") + "\r\n").also { require(it.toByteArray().size <= Records.MAX_BYTES) { "CSV exceeds 16 MiB." } }
    }
}
