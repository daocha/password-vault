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
            // The same parts, in the same order and spacing, as Android's FileEncryptionScreen: a column of cards. A Form clipped
            // text and buttons laid outside its rows to the rows' rounded corners.
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L.files_intro).font(.subheadline).foregroundStyle(Color.aOnSurfaceVariant)
                    if keys.isEmpty {
                        noKeyCard
                    } else {
                        if model.fileKeysNeedBackup { backupBanner }
                        if active == nil { postQuantumNeededCard }
                        operationButtons(canEncrypt: active != nil)
                        Text(L.files_names_visible).font(.footnote).foregroundStyle(Color.aOnSurfaceVariant)
                        if let publicKey, active != nil { publicKeyCard(publicKey) }
                        keysCard(keys, active: active)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.aBackground)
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

    /// Android's SectionTitle: a small title in the primary colour.
    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(Color.aPrimary)
            .padding(.leading, 4).padding(.top, 8)
    }

    /// Android's cards: surface-container colour, 20-point corners.
    private func card<Content: View>(padding: CGFloat = 20, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.aCard, in: RoundedRectangle(cornerRadius: 20))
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
    private var noKeyCard: some View {
        card {
            IconBadge(symbol: "key", size: 56, tint: .aOnSecondaryContainer, container: .aSecondaryContainer)
            Text(L.files_no_key_title).font(.headline)
            Text(L.files_no_key_body).font(.subheadline)
            filledButton(L.files_create_key, identifier: "fileEncryption.create") { keySheet = .create }
            Button { keySheet = .add } label: { Text(L.files_import_key).font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 36) }
                .accessibilityIdentifier("fileEncryption.import")
        }
    }

    /// Only classic keys: they open files, but new files need a post-quantum key.
    private var postQuantumNeededCard: some View {
        card {
            IconBadge(symbol: "key", size: 56, tint: .aOnSecondaryContainer, container: .aSecondaryContainer)
            Text(L.files_pq_needed_title).font(.headline)
            Text(L.files_pq_needed_body).font(.subheadline)
            filledButton(L.files_create_key, identifier: "fileEncryption.createPostQuantum") { keySheet = .create }
        }
    }

    /// Android's AttentionBanner: the whole tinted banner backs up.
    private var backupBanner: some View {
        Button(action: backUp) {
            HStack(spacing: 12) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                Text(L.files_backup_needed).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                Text(L.backup_now).font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(Color.noticeText)
            .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 12)
            .background(Color.noticeBackground, in: RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("fileEncryption.backup")
    }

    /// Side by side as on Android: Encrypt waits for a post-quantum key, Decrypt works with any key. Android's colours: a filled
    /// primary button and a tonal one, the labels in their own colours.
    private func operationButtons(canEncrypt: Bool) -> some View {
        HStack(spacing: 12) {
            Button { pick(decrypting: false) } label: {
                Label(L.files_encrypt, systemImage: "lock").font(.body.weight(.semibold))
                    .foregroundStyle(canEncrypt ? Color.aOnPrimary : Color.aOnSurface.opacity(0.38))
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.aPrimary)
            .disabled(!canEncrypt)
            .accessibilityIdentifier("fileEncryption.encrypt")
            Button { pick(decrypting: true) } label: {
                Label(L.files_decrypt, systemImage: "lock.open").font(.body.weight(.semibold))
                    .foregroundStyle(Color.aOnSecondaryContainer).frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.aSecondaryContainer)
            .accessibilityIdentifier("fileEncryption.decrypt")
        }
    }

    @ViewBuilder private func publicKeyCard(_ key: String) -> some View {
        sectionTitle(L.files_public_key)
        card(padding: 16) {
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
        }
    }

    @ViewBuilder private func keysCard(_ keys: [VaultRecord], active: VaultRecord?) -> some View {
        let containsClassic = keys.contains { $0.ageIdentity.map { !FileKeys.isPostQuantum($0) } ?? false }
        sectionTitle(L.files_keys)
        VStack(spacing: 0) {
            ForEach(Array(keys.enumerated()), id: \.element.id) { index, record in
                let postQuantum = record.ageIdentity.map(FileKeys.isPostQuantum) ?? false
                let kind = postQuantum ? L.files_key_pq : L.files_key_x25519
                if index > 0 { Divider().padding(.leading, 72) }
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
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("fileEncryption.key")
            }
        }
        .padding(.vertical, 4)
        .background(Color.aCard, in: RoundedRectangle(cornerRadius: 20))
        Text(L.files_keys_body).font(.footnote).foregroundStyle(Color.aOnSurfaceVariant)
        if containsClassic { Text(L.files_classic_note).font(.footnote).foregroundStyle(Color.aOnSurfaceVariant) }
        // New key and Import key under the list, side by side, as Android's text buttons.
        HStack(spacing: 24) {
            Button(L.files_new_key) { keySheet = .create }
                .accessibilityIdentifier("fileEncryption.create")
            Button(L.files_import_key) { keySheet = .add }
                .accessibilityIdentifier("fileEncryption.import")
        }
        .font(.body.weight(.semibold))
        .padding(.leading, 4)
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
