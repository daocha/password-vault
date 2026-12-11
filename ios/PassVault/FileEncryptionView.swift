import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VaultCore

/// One worker per vault model. A lock or dismissal immediately revokes its
/// ability to publish an output, even if a provider read is still in progress.
@MainActor final class FileEncryptionSession: ObservableObject {
    @Published private(set) var progress: Bool?
    @Published private(set) var output: StagedAgeFile?
    private var owner: UUID?
    private var cancellation: AgeFileCancellation?

    func start(_ url: URL, operation: AgeFiles.Operation, owner: UUID, onFailure: @escaping (Error) -> Void) {
        guard cancellation == nil, output == nil else {
            onFailure(AgeFileError.busy)
            return
        }
        let ticket = AgeFileCancellation()
        self.owner = owner
        cancellation = ticket
        progress = operation.decrypting
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try AgeFiles.process(url, operation: operation, cancellation: ticket) }
            }.value
            cancellation = nil
            progress = nil
            guard !ticket.cancelled else {
                self.owner = nil
                return
            }
            switch result {
            case .success(let staged): output = staged
            case .failure(let error):
                self.owner = nil
                onFailure(error)
            }
        }
    }

    func belongs(to owner: UUID) -> Bool { self.owner == owner }

    func cancel(owner: UUID? = nil) {
        guard owner == nil || owner == self.owner else { return }
        cancellation?.cancel()
        clearOutput()
    }

    func discardOutput(owner: UUID) {
        guard belongs(to: owner) else { return }
        clearOutput()
    }

    private func clearOutput() {
        output?.discard()
        output = nil
        if cancellation == nil { owner = nil }
    }
}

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
    @State private var owner = UUID()

    private var output: Binding<StagedAgeFile?> {
        Binding(get: { session.belongs(to: owner) ? session.output : nil },
                set: { if $0 == nil { session.discardOutput(owner: owner) } })
    }

    private enum KeySheet: String, Identifiable {
        case create, add
        var id: Self { self }
    }

    var body: some View {
        let keys = FileKeys.ordered(model.records)
        let active = FileKeys.forEncryption(keys)
        NavigationStack {
            Form {
                operationsSection(hasKeys: !keys.isEmpty, canEncrypt: active != nil)
                if model.fileKeysNeedBackup { backupSection }
                if let publicKey, active != nil { publicKeySection(publicKey) }
                keysSection(keys, active: active)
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
            .sheet(item: output) { staged in
                AgeDocumentExporter(url: staged.url) { saved in
                    guard model.unlocked, session.belongs(to: owner), session.output?.id == staged.id else { return }
                    session.discardOutput(owner: owner)
                    if saved {
                        model.show(staged.decrypting ? L.files_decrypted : L.files_encrypted_title, error: false)
                    } else {
                        model.show(L.files_cancelled, error: false)
                    }
                }
                .interactiveDismissDisabled()
            }
        }
        .onDisappear {
            pickerGeneration = nil
            session.cancel(owner: owner)
        }
    }

    private func operationsSection(hasKeys: Bool, canEncrypt: Bool) -> some View {
        Section {
            if !canEncrypt {
                Text(hasKeys ? L.files_pq_needed_title : L.files_no_key_title).font(.headline)
                Text(hasKeys ? L.files_pq_needed_body : L.files_no_key_body)
            }
            if canEncrypt {
                Button(L.files_encrypt, systemImage: "lock.doc") { pick(decrypting: false) }
                    .accessibilityIdentifier("fileEncryption.encrypt")
            }
            if hasKeys {
                Button(L.files_decrypt, systemImage: "lock.open") { pick(decrypting: true) }
                    .accessibilityIdentifier("fileEncryption.decrypt")
            }
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text(L.files_intro)
                if canEncrypt { Text(L.files_names_visible) }
            }
        }
    }

    private var backupSection: some View {
        Section {
            Button(L.backup_now, systemImage: "externaldrive", action: backUp)
        } footer: {
            Text(L.files_backup_needed)
        }
    }

    private func publicKeySection(_ key: String) -> some View {
        Section {
            Text(key).font(.footnote.monospaced()).lineLimit(3).truncationMode(.middle)
            Button(L.files_copy, systemImage: "doc.on.doc") {
                UIPasteboard.general.setItems([[UTType.plainText.identifier: key]], options: [.localOnly: true])
                model.show(L.main_copied, error: false)
            }
            ShareLink(item: key) { Label(L.files_share, systemImage: "square.and.arrow.up") }
        } header: {
            Text(L.files_public_key)
        } footer: {
            Text(L.files_public_key_body)
        }
    }

    private func keysSection(_ keys: [VaultRecord], active: VaultRecord?) -> some View {
        let containsClassic = keys.contains { $0.ageIdentity.map { !FileKeys.isPostQuantum($0) } ?? false }
        return Section {
            ForEach(keys) { record in
                let postQuantum = record.ageIdentity.map(FileKeys.isPostQuantum) ?? false
                let kind = postQuantum ? L.files_key_pq : L.files_key_x25519
                VStack(alignment: .leading) {
                    Text(record.name)
                    Text(record.id == active?.id ? L.files_key_current(kind) : kind)
                        .font(.footnote).foregroundStyle(Color.aOnSurfaceVariant)
                }
            }
            Button(keys.isEmpty ? L.files_create_key : L.files_new_key, systemImage: "plus") { keySheet = .create }
                .accessibilityIdentifier("fileEncryption.create")
            Button(L.files_import_key, systemImage: "key") { keySheet = .add }
                .accessibilityIdentifier("fileEncryption.import")
        } header: {
            Text(L.files_keys)
        } footer: {
            if !keys.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L.files_keys_body)
                    if containsClassic { Text(L.files_classic_note) }
                }
            }
        }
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

    var body: some View {
        NavigationStack {
            Form {
                if importing {
                    Section {
                        PasswordInput(label: L.files_import_label, text: $pasted)
                    } footer: { Text(L.files_import_body) }
                } else {
                    Section {
                        Text(L.files_create_body)
                        if rotating { Text(L.files_create_another_body) }
                        Toggle(L.files_create_understand, isOn: $accepted)
                    }
                }
                Button(importing ? L.files_import_action : L.files_create_action) { save() }
                    .disabled(model.busy || (importing ? pasted.isEmpty : !accepted))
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
    let completed: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(completed: completed) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let completed: (Bool) -> Void
        init(completed: @escaping (Bool) -> Void) { self.completed = completed }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { completed(false) }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { completed(!urls.isEmpty) }
    }
}
