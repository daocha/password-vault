import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VaultCore

struct FileEncryptionView: View {
    @EnvironmentObject private var model: VaultModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var session: FileEncryptionSession
    var backUp: () -> Void

    @State private var opening = false
    @State private var pickerGeneration: Int?
    @State private var decrypting = false
    @State private var keySheet: KeySheet?
    @State private var publicKey: String?
    @State private var openKey: OpenEntryItem?
    /// Encrypted and saved: offer to delete the original, as Android does. The dialog waits for the save sheet to close.
    @State private var savedOriginal: EncryptedOriginal?
    @State private var encryptedOriginal: EncryptedOriginal?
    @State private var exporterOpen = false
    @State private var owner = UUID()

    private var output: Binding<StagedAgeFile?> {
        Binding(get: { session.belongs(to: owner) ? session.output : nil },
                set: { if $0 == nil { session.discardOutput(owner: owner) } })
    }

    private struct EncryptedOriginal: Identifiable {
        let source: URL
        let savedName: String
        var id: URL { source }
    }

    private enum KeySheet: String, Identifiable {
        case create, add
        var id: Self { self }
    }

    var body: some View {
        let keys = FileKeys.ordered(model.records)
        let active = FileKeys.forEncryption(keys)
        NavigationStack {
            // The same parts, in the same order, as Android's FileEncryptionScreen.
            Form {
                Section {
                    Text(L.files_intro).font(.subheadline).foregroundStyle(Color.aOnSurfaceVariant)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                if keys.isEmpty {
                    noKeySection
                } else {
                    if model.fileKeysNeedBackup { backupSection }
                    if active == nil { postQuantumNeededSection }
                    operationsSection(canEncrypt: active != nil)
                    if let publicKey, active != nil { publicKeySection(publicKey) }
                    keysSection(keys, active: active)
                }
            }
            .disabled(model.busy || session.progress != nil)
            .navigationTitle(L.files_title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(L.main_done) { dismiss() } }
            .statusBar(model)
            .safeAreaInset(edge: .bottom) {
                if let decrypting = session.progress, session.belongs(to: owner) {
                    HStack {
                        ProgressView(decrypting ? L.files_decrypting : L.files_encrypting)
                        Spacer()
                        Button(L.main_cancel) {
                            session.cancel(owner: owner)
                            model.show(L.files_cancelled, error: false)
                        }
                    }
                    .padding()
                    .background(.regularMaterial)
                }
            }
            .onChange(of: active?.ageIdentity, initial: true) { _, identity in
                publicKey = identity.flatMap { try? AgeFiles.recipient($0) }
            }
            .fileImporter(isPresented: $opening, allowedContentTypes: [.item]) { picked($0) }
            .sheet(item: $keySheet) { sheet in
                FileKeyEditor(importing: sheet == .add, rotating: active != nil)
            }
            // As on Android, a key opens its entry: its name, notes, and the delete warning for file keys.
            .sheet(item: $openKey) { RecordDetail(recordID: $0.id) }
            .sheet(item: output, onDismiss: {
                exporterOpen = false
                if let pending = savedOriginal {
                    savedOriginal = nil
                    encryptedOriginal = pending
                }
            }) { staged in
                let generation = model.generation
                AgeDocumentExporter(url: staged.url) { saved in
                    // The picker closes its own sheet when the user saves, which clears the output, and often reports only after
                    // that. So this cannot require the output to still be there: whichever comes last, this report or the sheet
                    // closing, opens the dialog.
                    if session.output?.id == staged.id { session.discardOutput(owner: owner) }
                    guard model.unlocked, model.generation == generation else { return }
                    if let saved, let source = staged.source {
                        let original = EncryptedOriginal(source: source, savedName: saved.lastPathComponent)
                        if exporterOpen { savedOriginal = original } else { encryptedOriginal = original }
                    } else if saved != nil {
                        model.show(staged.decrypting ? L.files_decrypted : L.files_encrypted_title, error: false)
                    } else {
                        model.show(L.files_cancelled, error: false)
                    }
                }
                .onAppear { exporterOpen = true }
                .interactiveDismissDisabled()
            }
            .alert(L.files_encrypted_title, isPresented: Binding(get: { encryptedOriginal != nil }, set: { if !$0 { encryptedOriginal = nil } }),
                   presenting: encryptedOriginal) { original in
                Button(L.files_delete_original, role: .destructive) { deleteOriginal(original) }
                Button(L.files_keep_original, role: .cancel) {}
            } message: { original in
                // As on Android: until the key is in a backup, losing this device would leave only the original readable.
                Text(model.fileKeysNeedBackup ? L.files_encrypted_body(original.savedName) + "\n\n" + L.files_encrypted_backup_warning
                     : L.files_encrypted_body(original.savedName))
            }
        }
        .onDisappear {
            pickerGeneration = nil
            session.cancel(owner: owner)
        }
    }

    /// A blue section title, as Android's SectionTitle and the app's Settings headers.
    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(.footnote.weight(.semibold)).foregroundStyle(Color.aPrimary).textCase(nil)
    }

    /// A card with a key badge, a title, a text and its buttons, as Android's empty-state and post-quantum cards.
    private func keyCard<Buttons: View>(title: String, body: String, @ViewBuilder buttons: () -> Buttons) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                IconBadge(symbol: "key", size: 56, tint: .aOnSecondaryContainer, container: .aSecondaryContainer)
                Text(title).font(.headline)
                Text(body).font(.subheadline)
                buttons()
            }
            .padding(.vertical, 8)
        }
    }

    private func filledButton(_ title: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.body.weight(.semibold)).foregroundStyle(Color.aOnPrimary).frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .tint(Color.aPrimary)
        .accessibilityIdentifier(identifier)
    }

    /// No key yet: only the way to make or add one, as on Android.
    private var noKeySection: some View {
        keyCard(title: L.files_no_key_title, body: L.files_no_key_body) {
            filledButton(L.files_create_key, identifier: "fileEncryption.create") { keySheet = .create }
            Button { keySheet = .add } label: { Text(L.files_import_key).frame(maxWidth: .infinity, minHeight: 36) }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("fileEncryption.import")
        }
    }

    /// Only classic keys: they open files, but new files need a post-quantum key.
    private var postQuantumNeededSection: some View {
        keyCard(title: L.files_pq_needed_title, body: L.files_pq_needed_body) {
            filledButton(L.files_create_key, identifier: "fileEncryption.createPostQuantum") { keySheet = .create }
        }
    }

    /// Android's AttentionBanner: the whole tinted row backs up.
    private var backupSection: some View {
        Section {
            Button(action: backUp) {
                HStack(spacing: 12) {
                    Image(systemName: "externaldrive.badge.exclamationmark")
                    Text(L.files_backup_needed).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                    Text(L.backup_now).font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(Color.noticeText)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("fileEncryption.backup")
        }
        .listRowBackground(Color.noticeBackground)
    }

    @ViewBuilder private func operationsSection(canEncrypt: Bool) -> some View {
        Section {
            // Side by side as on Android: Encrypt waits for a post-quantum key, Decrypt works with any key.
            HStack(spacing: 12) {
                // Android's colours: a filled primary button and a tonal one. The label's own colour, set here, keeps a list row
                // from tinting the icon with the accent colour, which is also the filled button's background.
                Button { pick(decrypting: false) } label: {
                    Label(L.files_encrypt, systemImage: "lock").font(.body.weight(.semibold))
                        .foregroundStyle(canEncrypt ? Color.aOnPrimary : Color.aOnSurface.opacity(0.38))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.aPrimary)
                .disabled(!canEncrypt)
                .accessibilityIdentifier("fileEncryption.encrypt")
                Button { pick(decrypting: true) } label: {
                    Label(L.files_decrypt, systemImage: "lock.open").font(.body.weight(.semibold))
                        .foregroundStyle(Color.aOnSecondaryContainer).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.aSecondaryContainer)
                .accessibilityIdentifier("fileEncryption.decrypt")
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        } footer: {
            Text(L.files_names_visible)
        }
    }

    private func publicKeySection(_ key: String) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: FileKeys.abbreviatedRecipient(key)).font(.body.monospaced()).lineLimit(1)
                Text(L.files_public_key_body).font(.footnote).foregroundStyle(Color.aOnSurfaceVariant)
                HStack(spacing: 8) {
                    Button {
                        UIPasteboard.general.setItems([[UTType.plainText.identifier: key]], options: [.localOnly: true])
                        model.show(L.main_copied, error: false)
                    } label: { Label(L.files_copy, systemImage: "doc.on.doc") }
                    ShareLink(item: key) { Label(L.files_share, systemImage: "square.and.arrow.up") }
                }
                .buttonStyle(.bordered)
                .padding(.top, 4)
            }
            .padding(.vertical, 4)
        } header: {
            sectionTitle(L.files_public_key)
        }
    }

    @ViewBuilder private func keysSection(_ keys: [VaultRecord], active: VaultRecord?) -> some View {
        let containsClassic = keys.contains { $0.ageIdentity.map { !FileKeys.isPostQuantum($0) } ?? false }
        Section {
            ForEach(keys) { record in
                let postQuantum = record.ageIdentity.map(FileKeys.isPostQuantum) ?? false
                let kind = postQuantum ? L.files_key_pq : L.files_key_x25519
                Button { openKey = OpenEntryItem(id: record.id) } label: {
                    HStack(spacing: 16) {
                        IconBadge(symbol: "key", tint: .aOnSecondaryContainer, container: .aSecondaryContainer)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.name).foregroundStyle(Color.aOnSurface).lineLimit(1)
                            Text(record.id == active?.id ? L.files_key_current(kind) : kind)
                                .font(.footnote).foregroundStyle(Color.aOnSurfaceVariant)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("fileEncryption.key")
            }
        } header: {
            sectionTitle(L.files_keys)
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text(L.files_keys_body)
                if containsClassic { Text(L.files_classic_note) }
            }
        }
        // New key and Import key under the list, side by side, as Android's text buttons.
        Section {
            HStack(spacing: 24) {
                Button(L.files_new_key) { keySheet = .create }
                    .accessibilityIdentifier("fileEncryption.create")
                Button(L.files_import_key) { keySheet = .add }
                    .accessibilityIdentifier("fileEncryption.import")
                Spacer(minLength: 0)
            }
            .buttonStyle(.borderless)
            .font(.body.weight(.semibold))
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
    }

    private func pick(decrypting: Bool) {
        self.decrypting = decrypting
        pickerGeneration = model.generation
        opening = true
    }

    private func picked(_ result: Result<URL, Error>) {
        defer { pickerGeneration = nil }
        guard model.unlocked, pickerGeneration == model.generation else { return }
        do {
            let url = try result.get()
            let operation: AgeFiles.Operation
            if decrypting {
                let identities = model.records.compactMap(\.ageIdentity).joined(separator: "\n")
                guard !identities.isEmpty else { throw AgeFileError.noMatch }
                operation = .decrypt(identities: identities)
            } else {
                guard let identity = FileKeys.forEncryption(model.records)?.ageIdentity else { throw AgeFileError.failed }
                operation = .encrypt(recipient: try AgeFiles.recipient(identity))
            }
            model.dismissMessage()
            session.start(url, operation: operation, owner: owner, onFailure: showFailure)
        } catch {
            showFailure(error)
        }
    }

    private func deleteOriginal(_ original: EncryptedOriginal) {
        let generation = model.generation
        Task {
            let deleted = await Task.detached(priority: .userInitiated) { AgeFiles.deleteOriginal(original.source) }.value
            guard model.unlocked, model.generation == generation else { return }
            model.show(deleted ? L.files_original_deleted : L.files_original_not_deleted, error: !deleted)
        }
    }

    private func showFailure(_ error: Error) {
        guard model.unlocked else { return }
        let message: String
        switch error as? AgeFileError {
        case .notAge: message = L.files_not_age
        case .noMatch: message = L.files_no_match
        case .damaged: message = L.files_damaged
        case .passphrase: message = L.files_passphrase
        case .busy: message = L.files_busy
        case .cancelled: return
        default: message = L.files_failed
        }
        model.show(message)
    }
}

private struct FileKeyEditor: View {
    @EnvironmentObject private var model: VaultModel
    @Environment(\.dismiss) private var dismiss
    let importing: Bool
    let rotating: Bool
    @State private var accepted = false
    @State private var pasted = ""

    /// As on Android: the key is checked as it is typed, so a malformed one is flagged at once and cannot be imported.
    private var pastedKeyValid: Bool { FileKeys.normalizedIdentity(pasted) != nil }
    private var pastedKeyInvalid: Bool {
        !pastedKeyValid && !pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                if importing {
                    Section {
                        PasswordInput(label: L.files_import_label, text: $pasted)
                    } footer: {
                        VStack(alignment: .leading, spacing: 8) {
                            if pastedKeyInvalid {
                                Text(L.files_import_invalid).foregroundStyle(.red).accessibilityIdentifier("fileKey.invalid")
                            }
                            Text(L.files_import_body)
                        }
                    }
                } else {
                    Section {
                        // As on Android: the first key's warning, or what a new key changes when there is one.
                        Text(rotating ? L.files_create_another_body : L.files_create_body)
                        Toggle(L.files_create_understand, isOn: $accepted)
                            .accessibilityIdentifier("fileKey.understand")
                    }
                }
                Button(importing ? L.files_import_action : L.files_create_action) { save() }
                    .disabled(model.busy || (importing ? !pastedKeyValid : !accepted))
                    .accessibilityIdentifier("fileKey.save")
            }
            .navigationTitle(importing ? L.files_import_key : L.files_create_title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(L.main_cancel) { dismiss() } }
            .statusBar(model)
        }
    }

    private func save() {
        guard model.unlocked else { return }
        let value = pasted
        let importing = importing
        let existing = FileKeys.forEncryption(model.records) != nil
        let classical = FileKeys.normalizedIdentity(value).map { !FileKeys.isPostQuantum($0) } ?? false
        let name = importing ? L.files_key_imported_name : L.files_key_name
        let notes = L.files_key_note
        model.run({ engine in
            do {
                let identity = try importing ? value : AgeFiles.generate()
                return try engine.addFileKey(identity, name: name, notes: notes, importing: importing)
            } catch VaultEngine.FileKeyProblem.invalid {
                throw VaultError.invalid(L.files_import_invalid)
            } catch VaultEngine.FileKeyProblem.duplicate {
                throw VaultError.invalid(L.files_key_exists)
            } catch VaultEngine.FileKeyProblem.stampOutOfRange {
                throw VaultError.invalid(L.files_key_date_out_of_range)
            } catch is AgeFileError {
                throw VaultError.invalid(L.files_failed)
            }
        }, done: {
            pasted = ""
            dismiss()
            let added = existing ? L.files_key_added_for_opening : classical ? L.files_key_added_needs_pq : L.files_key_added
            model.show(importing ? added : L.files_key_created, error: false)
        })
    }
}

private struct AgeDocumentExporter: UIViewControllerRepresentable {
    let url: URL
    /// Where the file was saved, or nil when the user cancelled.
    let completed: (URL?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(completed: completed) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let completed: (URL?) -> Void
        init(completed: @escaping (URL?) -> Void) { self.completed = completed }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { completed(nil) }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { completed(urls.first) }
    }
}
