package app.passvault

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * File encryption's icon: Material's outlined file (insert_drive_file) with a padlock inside, so it reads as an encrypted file rather
 * than any file. 24 dp grid like the Material icons it sits next to; tinted by Icon like them.
 */
val EncryptedFileIcon: ImageVector by lazy {
    fun ImageVector.Builder.shape(path: String) = addPath(addPathNodes(path), fill = SolidColor(Color.Black), pathFillType = PathFillType.EvenOdd)
    ImageVector.Builder("EncryptedFile", 24.dp, 24.dp, 24f, 24f).apply {
        shape("M14,2H6c-1.1,0 -1.99,0.9 -1.99,2L4,20c0,1.1 0.89,2 1.99,2H18c1.1,0 2,-0.9 2,-2V8l-6,-6zM6,20V4h7v5h5v11H6z")
        // Padlock: the shackle, then the body with a keyhole cut out.
        shape("M9.9,13.4V12.3a2.1,2.1 0 0 1 4.2,0V13.4h-1.3V12.3a0.8,0.8 0 0 0 -1.6,0V13.4z")
        shape("M8.6,13.4h6.8v5.1h-6.8z M11.6,17.3V15.95a0.85,0.85 0 1 1 0.8,0V17.3z")
    }.build()
}

/**
 * Settings › File encryption: encrypt files to the vault's newest post-quantum age key and decrypt them with any of its keys. Only the
 * keys are in the vault; the files are wherever the user saves them. [backupNeeded]: a key was added since the last encrypted backup.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun FileEncryptionScreen(keys: List<VaultRecord>, backupNeeded: Boolean, onBack: () -> Unit, onCreateKey: () -> Unit, onImportKey: (String) -> Unit,
    working: Boolean, onEncrypt: () -> Unit, onDecrypt: () -> Unit, onCopyPublic: (String) -> Unit, onSharePublic: (String) -> Unit, onOpenKey: (VaultRecord) -> Unit, onBackup: () -> Unit) {
    var creating by remember { mutableStateOf(false) }; var importing by remember { mutableStateOf(false) }
    // Classic keys only open files: without a post-quantum key there is nothing to encrypt to and no public key to share.
    val current = FileKeys.forEncryption(keys)
    // Deriving a post-quantum public key expands the ML-KEM key: off the main thread.
    // Keyed on the identity, so after a rotation the previous key's public key is gone at once (produceState would keep it until its
    // coroutine finished) and Copy and Share stay disabled until the new one is ready.
    val identity = current?.ageIdentity
    val publicKeyState = remember(identity) { mutableStateOf<String?>(null) }
    LaunchedEffect(identity) { publicKeyState.value = identity?.let { id -> withContext(Dispatchers.Default) { runCatching { Age.parseIdentity(id).recipient.encoded }.getOrNull() } } }
    val publicKey = publicKeyState.value
    Scaffold(containerColor = MaterialTheme.colorScheme.background,
        topBar = { TopAppBar(title = { Text(stringResource(R.string.files_title)) }, navigationIcon = { IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, stringResource(R.string.main_back)) } },
            colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.background)) }) { padding ->
        Column(Modifier.padding(padding).verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 32.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(stringResource(R.string.files_intro), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (keys.isEmpty()) {
                Card(shape = RoundedCornerShape(20.dp), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerLow)) {
                    Column(Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        IconBadge(Icons.Outlined.Key, 56.dp)
                        Text(stringResource(R.string.files_no_key_title), style = MaterialTheme.typography.titleMedium)
                        Text(stringResource(R.string.files_no_key_body), style = MaterialTheme.typography.bodyMedium)
                        Button(onClick = { creating = true }, Modifier.fillMaxWidth()) { Text(stringResource(R.string.files_create_key)) }
                        TextButton(onClick = { importing = true }, Modifier.fillMaxWidth()) { Text(stringResource(R.string.files_import_key)) }
                    }
                }
                return@Column
            }
            if (backupNeeded) AttentionBanner(Icons.Outlined.SaveAlt, stringResource(R.string.files_backup_needed), stringResource(R.string.backup_now), onClick = onBackup)
            if (current == null) Card(shape = RoundedCornerShape(20.dp), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerLow)) {
                Column(Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    IconBadge(Icons.Outlined.Key, 56.dp)
                    Text(stringResource(R.string.files_pq_needed_title), style = MaterialTheme.typography.titleMedium)
                    Text(stringResource(R.string.files_pq_needed_body), style = MaterialTheme.typography.bodyMedium)
                    Button(onClick = { creating = true }, Modifier.fillMaxWidth()) { Text(stringResource(R.string.files_create_key)) }
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Button(onClick = onEncrypt, Modifier.weight(1f).height(56.dp), enabled = !working && current != null) { Icon(Icons.Outlined.Lock, null); Text("  " + stringResource(R.string.files_encrypt)) }
                FilledTonalButton(onClick = onDecrypt, Modifier.weight(1f).height(56.dp), enabled = !working) { Icon(Icons.Outlined.LockOpen, null); Text("  " + stringResource(R.string.files_decrypt)) }
            }
            Text(stringResource(R.string.files_names_visible), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (current != null) {
                SectionTitle(stringResource(R.string.files_public_key))
                Card(shape = RoundedCornerShape(20.dp), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerLow)) {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(publicKey?.let { it.take(24) + "…" + it.takeLast(8) } ?: "…", fontFamily = FontFamily.Monospace, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(stringResource(R.string.files_public_key_body), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            OutlinedButton(onClick = { publicKey?.let(onCopyPublic) }, enabled = publicKey != null) { Icon(Icons.Outlined.ContentCopy, null); Text("  " + stringResource(R.string.files_copy)) }
                            OutlinedButton(onClick = { publicKey?.let(onSharePublic) }, enabled = publicKey != null) { Icon(Icons.Outlined.Share, null); Text("  " + stringResource(R.string.files_share)) }
                        }
                    }
                }
            }
            SectionTitle(stringResource(R.string.files_keys))
            Card(shape = RoundedCornerShape(20.dp), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerLow)) {
                Column(Modifier.padding(vertical = 4.dp)) {
                    keys.forEachIndexed { i, key ->
                        if (i > 0) HorizontalDivider(Modifier.padding(start = 72.dp), color = MaterialTheme.colorScheme.outlineVariant)
                        val type = stringResource(if (FileKeys.isPostQuantum(key)) R.string.files_key_pq else R.string.files_key_x25519)
                        ListItem(headlineContent = { Text(key.name, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                            supportingContent = { Text(if (key.id == current?.id) stringResource(R.string.files_key_current, type) else type) },
                            leadingContent = { IconBadge(Icons.Outlined.Key) }, modifier = Modifier.clickable { onOpenKey(key) },
                            colors = ListItemDefaults.colors(containerColor = androidx.compose.ui.graphics.Color.Transparent))
                    }
                }
            }
            Text(stringResource(R.string.files_keys_body), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (keys.any { !FileKeys.isPostQuantum(it) }) Text(stringResource(R.string.files_classic_note), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                TextButton(onClick = { creating = true }) { Text(stringResource(R.string.files_new_key)) }
                TextButton(onClick = { importing = true }) { Text(stringResource(R.string.files_import_key)) }
            }
        }
    }
    if (creating) {
        var understood by remember { mutableStateOf(false) }
        AlertDialog(onDismissRequest = { creating = false }, icon = { Icon(Icons.Outlined.Key, null) }, title = { Text(stringResource(R.string.files_create_title)) },
            text = { HardenWindow(); Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(stringResource(if (current == null) R.string.files_create_body else R.string.files_create_another_body))
                CheckRow(understood, { understood = it }) { Text(stringResource(R.string.files_create_understand), style = MaterialTheme.typography.bodyMedium) }
            } },
            confirmButton = { TextButton(onClick = { creating = false; onCreateKey() }, enabled = understood) { Text(stringResource(R.string.files_create_action)) } },
            dismissButton = { TextButton(onClick = { creating = false }) { Text(stringResource(R.string.main_cancel)) } })
    }
    if (importing) {
        var text by remember { mutableStateOf("") }
        val valid = Age.isIdentity(text)
        AlertDialog(onDismissRequest = { importing = false }, icon = { Icon(Icons.Outlined.Key, null) }, title = { Text(stringResource(R.string.files_import_key)) },
            text = { HardenWindow(); Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(stringResource(R.string.files_import_body))
                OutlinedTextField(text, { text = it }, Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.files_import_label)) }, singleLine = true, shape = RoundedCornerShape(12.dp),
                    visualTransformation = PasswordVisualTransformation(), keyboardOptions = KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Password),
                    isError = text.isNotBlank() && !valid, supportingText = { if (text.isNotBlank() && !valid) Text(stringResource(R.string.files_import_invalid)) })
            } },
            confirmButton = { TextButton(onClick = { val value = text.trim(); text = ""; importing = false; onImportKey(value) }, enabled = valid) { Text(stringResource(R.string.files_import_action)) } },
            dismissButton = { TextButton(onClick = { importing = false }) { Text(stringResource(R.string.main_cancel)) } })
    }
}

/** Shown while a file is encrypted or decrypted. */
@Composable
fun FileProgressDialog(progress: FileProgress, onCancel: () -> Unit) {
    // The screen turning off locks the vault, which stops the job and deletes its output: a long job must not depend on touching the screen.
    KeepScreenOn()
    AlertDialog(onDismissRequest = {}, icon = { Icon(if (progress.decrypting) Icons.Outlined.LockOpen else Icons.Outlined.Lock, null) },
        title = { Text(stringResource(if (progress.decrypting) R.string.files_decrypting else R.string.files_encrypting)) },
        text = { Column(verticalArrangement = Arrangement.spacedBy(12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            val total = progress.total
            if (total != null && total > 0) LinearProgressIndicator(progress = { (progress.done.toFloat() / total).coerceIn(0f, 1f) }, Modifier.fillMaxWidth()) else LinearProgressIndicator(Modifier.fillMaxWidth())
            Text(android.text.format.Formatter.formatShortFileSize(androidx.compose.ui.platform.LocalContext.current, progress.done), style = MaterialTheme.typography.bodySmall)
        } },
        confirmButton = { TextButton(onClick = onCancel) { Text(stringResource(R.string.main_cancel)) } })
}
