# File encryption

Available on Android, iOS, and in the iPad app on Apple silicon Macs. All use the official Go age library.

## What it does

PassVault encrypts any file to a key kept in the vault. The encrypted file is saved wherever the user chooses, such as Downloads, a USB
drive or cloud storage. PassVault keeps no permanent copy. The key travels with encrypted `.pvault` backups and device transfers.
A vault backup stays small however many files are encrypted.

Files use [age v1](https://c2sp.org/age), an open format with a published specification and test vectors. Files PassVault encrypts open
with the official `age` command-line tool, and files encrypted there to the vault's public key open in PassVault (see "On a computer").

> **The computer needs age 1.3.0 or later.** Keys PassVault creates are post-quantum (`AGE-SECRET-KEY-PQ-1…`, public key `age1pq1…`),
> which age supports from 1.3.0; older versions do not recognise them. Classic keys (`AGE-SECRET-KEY-1…`, which `age-keygen` made by
> default before 1.4.0) work with any age version, but PassVault only opens files with them (see "Keys").

## On a computer

With age 1.3.0 or later (`age --version`):

- **Open a PassVault file.** Reveal the key entry's secret in PassVault, save it as a file (here `key.txt`), and run
  `age -d -i key.txt -o report.pdf report.pdf.age`. The secret is then outside the vault's protection: delete `key.txt` afterwards.
- **Encrypt a file for the vault.** Copy or share the public key from the File encryption screen (`age1pq1…`; safe to share), and run
  `age -r age1pq1… -o report.pdf.age report.pdf`. Add `-a` for a text (ASCII-armored) file. PassVault opens it with the vault's key.

The app uses the same library as the `age` tool, so the two agree by construction; the tests below check the way PassVault calls it.

## Keys

- **Type.** New keys are age's post-quantum hybrid type: ML-KEM-768 combined with X25519 (X-Wing), wrapped with HPKE
  (`AGE-SECRET-KEY-PQ-1…`, public key `age1pq1…`, as made by `age-keygen` from 1.4.0 and `age-keygen -pq` in 1.3). A file stays secret
  unless both ML-KEM-768 and X25519 are broken, so files kept for years are not exposed by a future quantum computer.
- **Classic keys only open files.** X25519 keys (`AGE-SECRET-KEY-1…`) can be imported to open files encrypted to them, but PassVault never
  encrypts to one or offers its public key, even when it is the vault's only or newest key: whoever keeps a copy of such a file could open
  it once a quantum computer breaks X25519, and age itself warns about these keys since 1.4.0. A vault with only classic keys asks for a
  post-quantum key before it encrypts. The choice is `FileKeys.forEncryption`, and `FileCrypt.encrypt` refuses a classic recipient as
  well. The screen suggests encrypting old files again; that cannot protect copies someone already has.
- **Where it lives.** A key is an ordinary secure note: one password-kind field labelled `age secret key` holding the identity string,
  plus a notes field. Backups, transfers and older builds keep the entry as a note. Both apps recognise it by that label and a valid
  identity, hide its Edit button, give it a key icon and warn before it is deleted.
- **Several keys.** Every key in the vault is tried when decrypting. New files are encrypted to the most recently added post-quantum key
  only; age's rule is not to mix post-quantum and classic recipients in one file. "Added" is a `fileKeyCreated` timestamp in the record's
  hidden `legacy` metadata (kept by backups, transfers and iOS), not `updatedAt`: moving an old key into a group must not make it
  active again after the user rotated away from it. An entry without the stamp (from the first test build, or made by
  hand on an older build) is stamped from its `updatedAt` by `VaultEngine` when it is loaded or saved, before an edit can change that.
  A key created in the app is stamped after the newest existing key even if the clock is behind it (set back, or a restored key stamped
  in the future). Both apps write UTC and read UTC or numeric offsets with ASCII digits and up to nine fractional digits. Invalid
  stamps count as the Unix epoch, and equal stamps keep their order in the vault. If adding a key would need a stamp outside the
  supported range, the app reports an error before saving it.
- **Imported keys.** Importing a key is for opening files encrypted to it (old archives, say), so it must not silently become the key new
  files use. It is stamped one millisecond before the vault's oldest key, unless the vault has none, and the app says new files keep using
  the current key. Only a post-quantum key imported into a vault that has none becomes the key for new files. After importing a classic key
  into such a vault, the app says a post-quantum key is needed to encrypt.
- **Public key.** Derived from the secret key when the screen opens; never stored. It can be copied (not marked sensitive, not
  auto-cleared: it is not a secret) or shared through the system share sheet so a computer can encrypt for the vault.

## Strength

- The encrypted file alone cannot be brute-forced: it has no password. Opening it means recovering the 128-bit file key from the header,
  which needs the private key (or breaking both ML-KEM-768 and X25519).
- The private key is as safe as the vault. On the phone it is behind the app password, the device-bound secret and the 10-attempt erase.
  In a `.pvault` backup it is behind the app password with Argon2id at 256 MiB / 4 passes, the only place offline guessing is possible.
  Anyone holding a backup can guess at the app password on a computer, with no attempt limit, so its strength is what protects the files'
  keys there. Two things make this matter more for files than for logins: a leaked website password can be changed, but a file someone
  already has stays readable once its key is recovered; and changing the app password does not protect backups already saved, which
  keep the old one. Both apps' create-key dialogs say so. On Android, new app passwords must also be hard to guess, not just mixed in
  character types (see `SECURITY.md`), and an encrypted export or automatic backup protected by an easily guessed older password
  warns. iOS checks only length and character types and does not give that warning yet (see `FEATURES.md`).
- The payload is ChaCha20-Poly1305 in 64 KiB chunks (age's STREAM), so truncation, reordering and changes are detected.

What encryption does not hide: the file's size (roughly), and its name, which is kept with `.age` added (the save dialog lets the user
rename it, and the screen says so).

## Losing the key

Like any private key, losing it loses the files. PassVault reduces the chance:

- Creating a key requires ticking "I understand and will back up my vault".
- The File encryption screen shows a "Back up" banner while any key is not in the last encrypted backup. Saving a backup records
  a fingerprint of each key it holds (truncated SHA-256 of the 256-bit secret, in ordinary preferences, per vault), so a key whose
  secret was replaced elsewhere counts as new. Backups saved before fingerprints were recorded cannot establish key coverage, so the
  banner stays visible until a fresh encrypted backup is saved. Each export keeps its bytes, fingerprints, format and source vault
  together: another export or a vault lock cannot change which keys or vault a completed backup is recorded for. The ordinary backup
  reminder compares edits with the snapshot time captured before encoding, while its interval and displayed age use the completion
  time. Edits made during saving stay pending. Older backups without a snapshot cutoff count from their completion time, as reminders always
  did, so upgrading does not mark every entry as pending.
- Deleting a key entry (alone or in a bulk delete) shows a specific warning.
- Importing never deletes a key. A full replacement from a backup made before a key was created keeps that key (still the one new files
  use if it is the newest), and an import reusing a key's entry id for something else keeps both, the old key under a new id.
  Both apps validate the age encoding and checksum, and stamp older keys before an edit can change their creation order.
- Changing the app password keeps the key: it is vault content, re-encrypted with the vault.

## Flows (Android)

Settings › Security › File encryption.

- **Encrypt.** Pick a file → choose where to save `name.age` → encrypt with progress (cancellable) → offer to delete the plaintext
  original (`DocumentsContract.deleteDocument`; if its provider refuses, the user is told to delete it there).
- **Decrypt.** Pick a file → its header is checked first, so "not an age file" or "not for any key in this vault" is reported before
  anything is saved → choose where to save (`name.age` → `name`; otherwise `name.decrypted`) → decrypt → reminder that the copy is not
  protected. The check authenticates the header as soon as the provider supplies it, before requiring any payload bytes. ASCII-armored
  files (`age -a`) are decoded line by line, with surrounding whitespace skipped in bounded memory. Non-whitespace after the armor
  footer is rejected. A file with a single passphrase recipient (`age -p`) is reported as such, and a header mixing a passphrase
  stanza with any other stanza is rejected.
- **Cancellation and failure.** Cancel is available during the header check and during encryption and decryption. It signals Android
  to cancel provider requests and closes any open stream, which wakes blocked pipe reads and writes. A provider that ignores cancellation
  while opening a document can still delay the job. A failed or cancelled job empties its partial output through the open handle. If it
  cannot be emptied (a stream, or a network storage app's proxy file), it is deleted at once, and if that fails too, the user is warned
  by name. If another app has changed the target during writing, the file is kept and the user is warned. That it must not be removed at
  the next start is recorded before anything else, without asking the provider: as an empty file named after the output's random id, which
  needs no key and so works while the phone is locked, and then in the recovery journal. A complete output that was cancelled before the
  activity accepted it is removed under the same output ownership as other interrupted files.
- **What clean-up deletes.** A file the user chose that PassVault never wrote to, or could empty, stays, even though the save picker
  usually made it: it may have been the user's own. If the vault locked while the save picker was open, the user is told after unlocking
  that nothing was saved and an empty file may be left. Automatic backups do delete the files they created when a backup fails, so none is
  left looking like a backup.
- **What it cannot rule out.** Once PassVault has tried to write, clean-up of a stream or of a file that could not be emptied, removal of
  a finished output that was not accepted, and recovery after a restart all delete by the document's URI. None of them can prove that the
  contents are still this job's: Android has no call that checks and deletes in one step. A file is kept when a change by another app was
  noticed. That needs a regular file and a check that runs after the change; it is never noticed on a stream, or once writing has ended.
  Partial plaintext left behind is the greater risk, so these deletions are made anyway.
- **Destinations.** Choose a new, empty document. The app first reads it and refuses one that has content or reports a size, before
  opening it for writing: some providers replace a file as soon as it is opened. It then asks for a read-write handle, without truncation.
  If that is a regular file, the app checks through the handle itself that it is empty and differs from the source, writes in append mode
  and checks its size before each write. A provider that only offers streams (Android expects one to refuse read-write access) gets
  a write-only stream. Backups and transfers use the same checks and clean-up.
- **Remaining risk with streams.** Such a destination is accepted only because the document was just read as empty. What another app writes
  to it between that check and the open can be replaced, and a change during writing cannot be noticed. An existing file also counts as
  empty if its provider can fetch neither its content nor its size and does not report an error. Android documents its save picker as
  always creating a new file, so this needs a picker that returned an existing one. Refusing streams would avoid it, and would end
  backups to the storage apps that only offer them.
- **Process death.** Before writing any content, the app atomically records the destination, name and source vault in an AES-GCM journal
  encrypted by a separate device Keystore key. It retains persistable URI access when the provider supports it. On the next launch, under
  the same output ownership used by active jobs, it retries removal of interrupted outputs. Failed cleanup stays recorded and its warning
  is shown in the source vault until acknowledged. A slow provider does not block vault initialization. Accepted outputs are removed from
  the journal before success is displayed. Corrupt or
  inaccessible recovery state blocks new output content and reports that cleanup could not be checked.
  A stopped process cannot run cleanup: partial plaintext can remain until the app runs again, and a storage provider can retain bytes it
  already received. Neither journaling nor truncation can revoke those copies. Choose storage accordingly.
- **Screen.** The progress dialog keeps the screen on: the screen turning off locks the vault, which would stop the job and delete its
  output.
- **Locking.** Locking the vault (screen off, auto-lock) or the activity being destroyed cancels a running job, with the same clean-up. While the system file picker is
  open the usual 2-minute picker grace period applies. If the vault locks while the save picker is open, nothing is written
  to the file it returns, and the user is told so after unlocking.
  The progress dialog closes on lock, but another file job cannot start until the old worker and its cleanup finish, including after
  activity recreation. Backup and transfer writes, original deletion and recovery share that ownership. Cleanup
  warnings are queued separately for each vault and remain until acknowledged there; removing a vault
  also removes its warnings. Private-key lists are not cached by the activity after locking, and activity destruction clears the same
  session state even when a worker is still finishing.

## Implementation

PassVault has no age implementation of its own. All cryptography and all reading and writing of the file format is the official library,
[filippo.io/age](https://github.com/FiloSottile/age), written in Go by the author of the format.

- `agelib/`: a small Go package over the library's public API. It opens a file in the steps of the `age` command's own code, sorts the
  result into the cases the app words differently (opened, not an age file, for other keys, passphrase, damaged), and turns a panic into an
  error. Only post-quantum recipients can be encrypted to. `go list -deps` has no networking package.
- `agelib/build-android.sh`: builds it for Android with `gomobile`, Go's own tool for calling Go from an app, so there is no hand-written
  JNI. Gradle runs it when something in `agelib/` changes. gomobile chooses module versions by itself, so the script then reads from each
  finished library what it was built from, and fails unless every module's version and checksum is in `go.sum` and the Go version is the
  one in `go.mod`. All libraries have the 16 KB pages Google Play requires.
- `agelib/build-apple.sh`: builds a static archive from the same pinned Go module for the iOS device and simulator SDKs. The iPad app
  on Apple silicon Macs uses the iOS device archive. The Swift bridge supplies bounded reads and writes using file descriptors.
- `Age.kt`: connects the app's streams to it, in parts of 64 KiB, so a file's size is not limited by memory. What a stream throws (a full
  drive, a cancelled job) comes out unchanged. A native library that does not load is an ordinary failure of the file job.
- `AgeKey.kt`: recognises a key by its standard encoding, Bech32 with its checksum, in plain Kotlin. Every vault is searched for keys when
  it opens, and opening a vault must not depend on a native library. iOS recognises keys the same way.
- **Memory.** The arrays that carry a file's contents between the app and the library are wiped, also after a failure. The library and the
  Go runtime keep copies of keys and contents that cannot be wiped, as the Java runtime does; they go when the memory is reused or the app
  ends. Header checks wipe the file key returned by age. The app writes the output without adding a stream buffer of its own.
- `FileEncryption.kt`: the key entry, naming, the backup check, and streaming between document URIs.
- `FileEncryptionUi.kt`: the screen and progress dialog.

## Tests

- `go test` in `agelib/` (CI): every file of the official age test kit, round trips around the chunk boundaries with files handed over in
  pieces of different sizes, files written before PassVault used the official library (`fixtures/age.md`), each way a file can fail,
  failures of the app's streams at many positions (never reported as a damaged file, or as success), panics, and that checking a file reads
  only its start. `go test -fuzz FuzzDecrypt` tries random files.
- `AgeInstrumentedTest` (emulator): the same test kit and older files through `Age.kt` and the library built for Android. Also that whatever
  a stream throws comes back as it was, a stopped job reads no further, contents are wiped from the arrays that carried them, every key
  `AgeKey` accepts is one the library takes, and tens of thousands of calls and several at once neither leak nor interfere.
- `AgeKeyTest` (JVM): both types of key, and that any one wrong, missing, added or swapped character is noticed.
- `AgeWithoutLibraryTest` (JVM): where the library does not load, file encryption fails without crashing and a vault with keys opens.
- `test_age_library.py` (CI): the build refuses a library made from anything `go.sum` does not name.
- `FileKeysTest` (JVM): the key entry survives backup encoding, newest-added order (unchanged by later edits), new files only ever using
  a post-quantum key, what the app says after an import, imported keys not taking over encryption, stamping of older entries, preservation through full replacements and id collisions, the backup warning
  following the secret itself, file names.
- `VaultExportTest` and `BackupReminderTest` (JVM): edits during a slow save remain pending, completion determines the reminder interval,
  older backups count from their completion time, and each completed export keeps its own cutoff, key coverage and source vault.
- `VaultStorageInstrumentedTest` (emulator): full replacements and merging colliding key ids keep the secrets after locking and unlocking;
  files encrypted to those keys still decrypt.
- `FileJobTest` (JVM): each way a stop can meet the end of a job (after its last check, coroutine cancelled on the way back, failed
  removal, job failure) leaves no unaccepted output.
- `FileOperationStateTest` (JVM): output ownership lasts through cleanup; backups and recovery wait for it, and warnings
  stay queued for their source vault until acknowledged. `MainActivityFileStateInstrumentedTest` checks that recreation releases the old
  activity's decrypted records and visible messages while its cancelled worker still owns its output.
- `FileEncryptionScreenInstrumentedTest` (emulator): with only classic keys, Encrypt is disabled, no public key is offered and the screen
  asks for a post-quantum key; with both types, the post-quantum key is the one used and shared even when the classic one is newer.
- `FileCryptInstrumentedTest` (emulator): the same code on Android's runtime through `ContentResolver`, that a classic key is refused for a
  new file but still opens old ones, and that failed or cancelled
  output is emptied or removed, including a stop that lands after a small file was read in full. The tests cancel blocked provider pipes in both
  directions, write through Android Downloads, and preserve a file populated by another writer after the first destination check. They save
  to providers that only stream (refusing read-write access, or returning a pipe for it), check that such a provider's existing files are
  never opened for writing, that a job which never writes leaves the chosen file alone, and that a failed automatic backup leaves no
  file. With one of Android's proxy descriptors, which cannot be
  truncated, partial plaintext is deleted at once. Pipe-backed aliases are refused without changing the source, and a failed journal
  callback writes no plaintext.
- `FileRecoveryInstrumentedTest` checks that a fresh instance finds and removes pending plaintext, that the journal hides names and
  contents, that failed cleanup remains durable until acknowledged, that a file another app changed is kept even if the journal could not record
  that before the app ended, and that tampered journals refuse new output tracking.
- iOS security checks cover both age key encodings, replacement and colliding-id imports, equivalent secrets under different ids,
  invalid encodings, retention across lock/unlock, and creation stamps surviving edits.

## Updating age

`agelib/go.mod` pins the version the app ships. The weekly `age` workflow (`.github/workflows/age.yml`) fails when a newer age release is out,
after trying it with the tests in `agelib/` and the newest official test kit, or when the library or the Go version it is built with has a
known vulnerability that applies to it. To upgrade:

1. Read the [release notes](https://github.com/FiloSottile/age/releases), above all for a new type of key or a change of defaults.
2. In `agelib/`, run `go get filippo.io/age@latest c2sp.org/CCTV/age@latest && go mod tidy && go test ./...`. For a security fix in Go
   itself, set `toolchain` in `go.mod` to the fixed version.
3. Build the app. If the build says a module is not in `go.sum`, run the `go get` it names.
4. If the test kit changed, copy it to `fixtures/age-testkit` (`fixtures/age.md`).
5. Open a pull request: CI builds both apps with the new library and runs their platform tests. Users get it with the next release of the app.

The encrypted format is versioned apart from the library (`age-encryption.org/v1`), so files and keys stay valid across upgrades.

## Flows on iOS and Apple silicon Macs

Open **File encryption** from the vault toolbar or from Settings. The iPad app installed on an Apple silicon Mac has the same feature.

- **Encrypt or decrypt.** The app reads the source through the system picker with security-scoped access and file coordination. It streams
  into a private temporary file, with complete file protection requested before writing. The system save picker receives only a completed
  file. For decryption, Go age must authenticate the entire payload and accept the end of the stream before export is offered.
- **Save.** The system manages the destination, filename changes and conflicts. As on Android, once the encrypted copy is saved the app
  offers to delete the original, warning first if the key is not in a backup yet. It deletes through file coordination; if the provider
  refuses, the user is told to delete it there.
  The decrypted copy is plaintext, wherever it is saved.
- **Cancellation.** Cancelling or locking prevents the app from offering the worker's output and frees the screen at once. It also ends
  a wait for the file, such as a cloud file that is still downloading. A worker that is still running finishes on its own and removes
  its private staging file. The next launch sweeps temporary output left by an abruptly stopped process. Once the user confirms export,
  the system and the selected provider control the copy.
- **Screen.** As on Android, the screen stays on while a file is encrypted or decrypted: auto-lock would lock the vault and cancel the job.
- **Keys.** As on Android, a key in the list opens its entry, and a pasted key is checked as it is typed: a malformed one is flagged and
  cannot be imported.
- **Tests.** The iOS app tests open classic and post-quantum files from older Android builds, round-trip a new hybrid key, and check ASCII
  armor, a wrong key, truncation, cancellation and temporary file cleanup through the Swift bridge.
