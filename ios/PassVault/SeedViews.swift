import SwiftUI
import UIKit
import VaultCore

/// Paste is allowed, but seed material must never be written to the clipboard.
final class SeedTextView: UITextView {
    override func copy(_ sender: Any?) {}
    override func cut(_ sender: Any?) {}
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        [#selector(paste(_:)), #selector(select(_:)), #selector(selectAll(_:))].contains(action)
            && super.canPerformAction(action, withSender: sender)
    }
}

private struct SeedInput: UIViewRepresentable {
    let title: String
    @Binding var text: String
    var secure = false
    var cursorChanged: ((Bool) -> Void)? = nil
    func makeUIView(context: Context) -> SeedTextView {
        let view = SeedTextView()
        view.delegate = context.coordinator
        view.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        view.backgroundColor = .clear
        view.autocorrectionType = .no; view.spellCheckingType = .no
        view.autocapitalizationType = .none; view.smartQuotesType = .no; view.smartDashesType = .no
        view.keyboardType = .asciiCapable; view.isScrollEnabled = false
        if #available(iOS 18.0, *) { view.writingToolsBehavior = .none }
        return view
    }
    func updateUIView(_ view: SeedTextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text { view.text = text }
        if view.isSecureTextEntry != secure { view.isSecureTextEntry = secure }
        view.textColor = .label
        view.accessibilityLabel = title
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: SeedTextView, context: Context) -> CGSize? {
        // Take the whole width offered, not just the text's: an empty field would otherwise be zero wide and impossible to tap.
        let width = proposal.width ?? 240
        return CGSize(width: width, height: uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: SeedInput
        init(_ parent: SeedInput) { self.parent = parent }
        func textViewDidChange(_ view: UITextView) { parent.text = view.text }
        func textViewDidChangeSelection(_ view: UITextView) {
            let atEnd = view.selectedRange.upperBound == view.text.utf16.count
            DispatchQueue.main.async { self.parent.cursorChanged?(atEnd) }
        }
    }
}

struct SeedWordGrid: View {
    let words: [String]
    /// One size for every word. The longest BIP-39 word has 8 letters and fits a third of the screen at this size, so no word is ever scaled down on its own.
    @ScaledMetric(relativeTo: .footnote) private var wordSize = 13.0
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(words.indices, id: \.self) { index in
                HStack(spacing: 0) {
                    Text("\(index + 1)").font(.system(size: 10)).foregroundStyle(Color.aOnSurfaceVariant).frame(width: 18, alignment: .leading)
                    Text(verbatim: words[index]).font(.system(size: wordSize, design: .monospaced)).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8).padding(.vertical, 10)
                    .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
            }
        }.textSelection(.disabled)
    }
}

/// The red "High risk" card shown above the seed editor.
struct SeedWarning: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 2) {
                Text(L.seed_high_risk_title).font(.subheadline.weight(.bold))
                Text(L.seed_high_risk_body).font(.subheadline)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.red, lineWidth: 1))
    }
}

/// Read-only view of a seed phrase or private key, like Android: wallet badge, name and a status chip, one card that reveals the words or key, the passphrase and notes, then the never-copied reminder.
struct SeedDetail: View {
    @EnvironmentObject var model: VaultModel
    @Environment(\.dismiss) private var dismiss
    let recordID: String
    /// Set when the vault list opened this entry (see EntryPaneHooks).
    var hooks: EntryPaneHooks? = nil
    @State private var canPresentEditor = false
    @State private var shown = false
    @State private var passphraseShown = false
    @State private var editing = false
    @State private var deleting = false
    private var record: VaultRecord? { model.records.first { $0.id == recordID } }
    var body: some View {
        NavigationStack {
            if let record {
                let problem = Bip39.problem(record.seedWords)
                let chip = record.privateKey.map { L.seed_chip_private_key(WalletPrivateKey.format($0).text) }
                    ?? (problem == nil ? L.seed_chip_bip39(record.seedWords.count) : L.seed_chip_invalid)
                ScrollView {
                    VStack(spacing: 16) {
                        VStack(spacing: 0) {
                            IconBadge(symbol: "wallet.bifold", size: 72, tint: .purple)
                            Text(record.name).font(.title2).multilineTextAlignment(.center).padding(.top, 12)
                            Label(chip, systemImage: record.privateKey != nil || problem == nil ? "checkmark.shield" : "exclamationmark.triangle")
                                .font(.footnote).padding(.horizontal, 12).padding(.vertical, 6)
                                .overlay(Capsule().stroke(Color.secondary.opacity(0.5), lineWidth: 1)).padding(.top, 8)
                        }.frame(maxWidth: .infinity).padding(.top, 8)
                        SurfaceCard {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text(displayFieldLabel(record.privateKey == nil ? seedPhraseLabel : privateKeyLabel)).font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Button { shown.toggle() } label: {
                                        Label(shown ? L.main_hide : record.privateKey == nil ? L.seed_show_words : L.seed_show_key, systemImage: shown ? "eye.slash" : "eye").font(.subheadline)
                                    }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                                }
                                if shown {
                                    if let key = record.privateKey { Text(verbatim: key).font(.body.monospaced()).textSelection(.disabled) }
                                    else { SeedWordGrid(words: record.seedWords) }
                                } else {
                                    Text(record.privateKey == nil ? L.seed_hidden_words : L.seed_hidden_key)
                                        .font(.caption).foregroundStyle(Color.aOnSurfaceVariant)
                                }
                            }
                        }
                        if let passphrase = record.fields.first(where: { $0.label == seedPassphraseLabel })?.value, !passphrase.isEmpty {
                            SurfaceCard(padding: 0) {
                                HStack(spacing: 0) {
                                    IconBadge(symbol: "key.horizontal")
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(L.app_label_passphrase).font(.caption).foregroundStyle(Color.aOnSurfaceVariant)
                                        Text(verbatim: passphraseShown ? passphrase : "••••••••••").font(passphraseShown ? .body.monospaced() : .body).textSelection(.disabled)
                                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16)
                                    Button { passphraseShown.toggle() } label: { Image(systemName: passphraseShown ? "eye.slash" : "eye").foregroundStyle(Color.aOnSurfaceVariant).frame(width: 44, height: 44).contentShape(Rectangle()) }
                                        .buttonStyle(.plain).accessibilityLabel(passphraseShown ? L.main_hide : L.main_reveal)
                                }.padding(.leading, 16).padding(.trailing, 4).padding(.vertical, 12)
                            }
                        }
                        if let notes = record.fields.first(where: { $0.kind == .note })?.value, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            SurfaceCard {
                                HStack(alignment: .top, spacing: 16) {
                                    IconBadge(symbol: "note.text")
                                    VStack(alignment: .leading, spacing: 2) { Text(L.app_label_notes).font(.caption).foregroundStyle(Color.aOnSurfaceVariant); Text(verbatim: notes) }
                                }
                            }
                        }
                        Text(L.seed_never_copied)
                            .font(.caption).foregroundStyle(Color.aOnSurfaceVariant).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                    }.padding(.horizontal, 16).padding(.bottom, 32)
                }
                .background(Color.aBackground)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button { close() } label: { Image(systemName: hooks?.inPane == true ? "xmark" : "chevron.left") }.accessibilityLabel(Text(hooks?.inPane == true ? L.main_close : L.main_back)) }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button {
                            var updated = model.records
                            if let index = updated.firstIndex(where: { $0.id == recordID }) { updated[index].favorite.toggle() }
                            let snapshot = updated
                            model.run { try $0.save(snapshot); return snapshot }
                        } label: { Image(systemName: record.favorite ? "star.fill" : "star").foregroundStyle(record.favorite ? Color.favoriteStar : Color.primary) }
                            .accessibilityLabel(record.favorite ? L.main_remove_favorite : L.main_add_favorite)
                        Button { shown = false; passphraseShown = false; if let hooks { hooks.edit(record) } else { editing = true } } label: { Image(systemName: "pencil") }.accessibilityLabel(L.main_edit)
                        Menu {
                            Button(role: .destructive) { deleting = true } label: { Label(record.privateKey == nil ? L.seed_delete_menu : L.ios_delete_private_key, systemImage: "trash") }
                        } label: { Image(systemName: "ellipsis") }.accessibilityLabel(L.main_more)
                    }
                }
                .sheet(isPresented: $editing) { SeedEditor(initial: record, isNew: false) }
                .sheet(item: EntryPaneHooks.editorItem(hooks, ready: canPresentEditor)) { item in item.view(done: hooks?.editorDone ?? { _ in }) }
                // After a fold, the editor that was open in the side pane returns as a sheet over these details. UIKit cannot
                // present it while this screen is still sliding in, so wait for that first. Otherwise Edit opens it at once.
                .task {
                    guard let hooks else { return }
                    if hooks.editorItem.wrappedValue != nil { try? await Task.sleep(for: .milliseconds(500)) }
                    canPresentEditor = true
                }
                .alert(record.privateKey == nil ? L.seed_delete_phrase_title : L.seed_delete_key_title, isPresented: $deleting) {
                    Button(L.main_delete, role: .destructive) {
                        let updated = model.records.filter { $0.id != recordID }
                        model.run({ try $0.save(updated); return updated }, done: { close() })
                    }
                    Button(L.main_cancel, role: .cancel) {}
                } message: { Text(L.ios_wallet_unrecoverable) }
            }
        }
    }

    /// Back, Close or a finished delete: the vault list's open-entry state when it opened this, otherwise this screen's own dismiss.
    private func close() { if let hooks { hooks.close() } else { dismiss() } }
}

struct SeedEditor: View {
    @StateObject private var draft: EditorDraft<SeedForm>
    let initial: VaultRecord
    let isNew: Bool
    init(initial: VaultRecord, isNew: Bool) {
        self.initial = initial; self.isNew = isNew
        _draft = StateObject(wrappedValue: EditorDraft(SeedForm(record: initial, isNew: isNew)))
    }
    var body: some View { SeedEditorForm(draft: draft, initial: initial, isNew: isNew) }
}

/// The editor itself. Its fields, including a freshly generated phrase, live in `draft`, which the vault list keeps while
/// the screen changes width, so a fold never swaps the words someone is writing down.
struct SeedEditorForm: View {
    @EnvironmentObject var model: VaultModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var draft: EditorDraft<SeedForm>
    let initial: VaultRecord
    let isNew: Bool
    /// Set when the vault list shows this editor: gets the saved entry's id, or nil when discarded. Otherwise the editor dismisses itself.
    var done: ((String?) -> Void)? = nil
    private var name: String { get { draft.form.name } nonmutating set { draft.form.name = newValue } }
    private var favorite: Bool { get { draft.form.favorite } nonmutating set { draft.form.favorite = newValue } }
    private var mode: String { get { draft.form.mode } nonmutating set { draft.form.mode = newValue } }
    private var typed: String { get { draft.form.typed } nonmutating set { draft.form.typed = newValue } }
    private var key: String { get { draft.form.key } nonmutating set { draft.form.key = newValue } }
    private var passphrase: String { get { draft.form.passphrase } nonmutating set { draft.form.passphrase = newValue } }
    private var notes: String { get { draft.form.notes } nonmutating set { draft.form.notes = newValue } }
    private var generated: [String] { get { draft.form.generated } nonmutating set { draft.form.generated = newValue } }
    private var count: Int { get { draft.form.count } nonmutating set { draft.form.count = newValue } }
    private var acknowledged: Bool { get { draft.form.acknowledged } nonmutating set { draft.form.acknowledged = newValue } }
    @State private var keyShown = false
    @State private var passphraseShown = false
    @State private var generationError = ""
    @State private var cursorAtEnd = true
    private var words: [String] { mode == "generate" ? generated : Bip39.split(typed) }
    private var suggestions: [String] {
        guard cursorAtEnd, let last = typed.last, !last.isWhitespace, let prefix = Bip39.split(typed).last else { return [] }
        let candidates = Bip39.suggestions(prefix)
        return candidates == [prefix] ? [] : candidates
    }
    private var problem: String? {
        if mode == "key" { return WalletPrivateKey.problem(key)?.text }
        if !Bip39.wordCounts.contains(words.count) { return L.seed_err_word_count(words.count) }
        let unknown = Bip39.unknownWords(words)
        if !unknown.isEmpty { return L.seed_err_unknown(unknown.joined(separator: ", ")) }
        return Bip39.problem(words)?.text
    }
    /// The word being typed: the text after the last space, while the cursor is at the end.
    private var partial: String {
        guard mode == "enter", cursorAtEnd, let last = typed.last, !last.isWhitespace else { return "" }
        return Bip39.split(typed).last ?? ""
    }
    /// An outlined box as wide as the screen. The label sits above the text once there is some, and inside the box as a placeholder until then (the UIKit text view has none).
    private func outlined<Content: View>(_ label: String, icon: String? = nil, filled: Bool, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            if let icon { Image(systemName: icon).foregroundStyle(Color.aOnSurfaceVariant) }
            VStack(alignment: .leading, spacing: 0) {
                if filled { Text(label).font(.caption).foregroundStyle(Color.aOnSurfaceVariant) }
                content().frame(maxWidth: .infinity, alignment: .leading)
                    .background(alignment: .topLeading) {
                        if !filled { Text(label).font(.system(size: 14)).foregroundStyle(Color.aOnSurfaceVariant).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false) }
                    }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.5), lineWidth: 1))
    }
    private func eye(_ on: Bool, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) { Image(systemName: on ? "eye.slash" : "eye").foregroundStyle(Color.aOnSurfaceVariant).frame(width: 36, height: 36).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityLabel(on ? L.main_hide : L.main_reveal)
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    SeedWarning()
                    outlined(L.seed_wallet_name, icon: "wallet.bifold", filled: !name.isEmpty) { SeedInput(title: L.seed_wallet_name, text: $draft.form.name) }
                    Picker(L.ios_seed_mode, selection: $draft.form.mode) {
                        Text(L.seed_mode_generate).tag("generate"); Text(L.seed_mode_enter).tag("enter"); Text(L.main_private_key).tag("key")
                    }.pickerStyle(.segmented)
                    if mode == "key" {
                        VStack(alignment: .leading, spacing: 4) {
                            outlined(L.main_private_key, filled: !key.isEmpty) {
                                HStack { SeedInput(title: L.main_private_key, text: $draft.form.key, secure: !keyShown).frame(maxWidth: .infinity); eye(keyShown) { keyShown.toggle() } }
                            }
                            Text(key.isEmpty ? L.seed_key_hint : problem ?? WalletPrivateKey.format(key).text).font(.caption)
                                .foregroundStyle(!key.isEmpty && problem != nil ? Color.red : Color.secondary).padding(.horizontal, 12)
                        }
                    } else if mode == "generate" {
                        SurfaceCard {
                            VStack(spacing: 12) {
                                HStack {
                                    Picker(L.ios_word_count, selection: $draft.form.count) { ForEach(Bip39.wordCounts, id: \.self) { Text(L.main_word_count($0)).tag($0) } }.pickerStyle(.segmented)
                                    Button { generate() } label: { Image(systemName: "arrow.clockwise").frame(width: 44, height: 44).contentShape(Rectangle()) }
                                        .buttonStyle(.plain).accessibilityLabel(L.seed_generate_another_phrase)
                                }
                                SeedWordGrid(words: generated)
                                Button { acknowledged.toggle() } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: acknowledged ? "checkmark.square.fill" : "square").foregroundStyle(acknowledged ? Color.accentColor : Color.secondary)
                                        Text(L.seed_confirm_written).font(.subheadline).foregroundStyle(Color.aOnSurface).multilineTextAlignment(.leading)
                                        Spacer(minLength: 0)
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                if !generationError.isEmpty { Text(generationError).font(.footnote).foregroundStyle(.red) }
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            outlined(L.seed_words_field, filled: !typed.isEmpty) {
                                SeedInput(title: L.seed_words_field, text: $draft.form.typed, cursorChanged: { cursorAtEnd = $0 }).frame(minHeight: 72)
                            }
                            Text(words.isEmpty ? L.seed_words_hint : problem ?? L.seed_valid_phrase(words.count)).font(.caption)
                                .foregroundStyle(words.isEmpty ? Color.secondary : problem == nil ? Color.green : words.count == 12 || words.count == 24 ? Color.red : Color.secondary).padding(.horizontal, 12)
                            if !suggestions.isEmpty, let prefix = Bip39.split(typed).last {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack {
                                        ForEach(suggestions, id: \.self) { word in
                                            Button { typed = String(typed.dropLast(prefix.count)) + word + " " } label: {
                                                Text(verbatim: word).font(.callout.monospaced()).padding(.horizontal, 12).frame(minHeight: 32)
                                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.5), lineWidth: 1))
                                            }.buttonStyle(.plain)
                                        }
                                    }
                                }
                            } else if !partial.isEmpty && !Bip39.unknownWords([partial]).isEmpty {
                                Text(L.seed_no_word(partial)).font(.caption).foregroundStyle(.red)
                            }
                        }
                    }
                    if mode != "key" {
                        VStack(alignment: .leading, spacing: 4) {
                            outlined(L.seed_passphrase_label, filled: !passphrase.isEmpty) {
                                HStack { SeedInput(title: L.seed_passphrase_label, text: $draft.form.passphrase, secure: !passphraseShown).frame(maxWidth: .infinity); eye(passphraseShown) { passphraseShown.toggle() } }
                            }
                            // A new wallet is a good moment to add one: it protects the funds even if the words leak.
                            Text(mode == "generate"
                                ? L.seed_passphrase_recommend
                                : L.seed_passphrase_hint)
                                .font(.caption).foregroundStyle(Color.aOnSurfaceVariant).padding(.horizontal, 12)
                        }
                    }
                    outlined(L.seed_notes_optional, filled: !notes.isEmpty) { SeedInput(title: L.seed_notes_optional, text: $draft.form.notes).frame(minHeight: 44) }
                }.padding(.horizontal, 16).padding(.bottom, 32)
            }
            .background(Color.aBackground)
            .navigationTitle(mode == "key" ? (isNew ? L.seed_title_new_key : L.seed_title_edit_key) : isNew ? L.main_new_seed_phrase : L.seed_title_edit_phrase)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button { close(nil) } label: { Image(systemName: "xmark") }.accessibilityLabel(L.main_discard_changes) }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { favorite.toggle() } label: { Image(systemName: favorite ? "star.fill" : "star").foregroundStyle(favorite ? Color.favoriteStar : Color.primary) }
                        .accessibilityLabel(favorite ? L.main_remove_favorite : L.main_add_favorite)
                    Button(L.main_save) { save() }.fontWeight(.semibold)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || problem != nil || !acknowledged || model.busy)
                }
            }
            .onAppear { if mode == "generate" && generated.isEmpty { generate() } }
            .onChange(of: count) { _, _ in generate() }
            .onChange(of: typed) { _, text in if text != text.lowercased() { typed = text.lowercased() } }
            .onChange(of: mode) { _, mode in
                keyShown = false; passphraseShown = false
                if mode == "generate" { if generated.count != count { generate() }; acknowledged = false }
                else { acknowledged = true }
            }
        }
    }
    private func generate() {
        acknowledged = false
        do { generated = try Bip39.generate(count); generationError = "" }
        catch { generated = []; generationError = localizedError(error) }
    }
    private func save() {
        do {
            let record = try initial.editingSeed(name: name, favorite: favorite, words: words, privateKey: mode == "key" ? key : nil, passphrase: passphrase, notes: notes)
            var updated = model.records
            // Only this editor's changes: the entry may have changed elsewhere since editing began.
            if let index = updated.firstIndex(where: { $0.id == record.id }) { updated[index] = updated[index].applyingEdits(record, since: initial) } else { updated.append(record) }
            let snapshot = updated
            let saved = record.id
            model.run({ try $0.save(snapshot); return snapshot }, done: { close(saved) })
        } catch { generationError = localizedError(error) }
    }
    private func close(_ saved: String?) { if let done { done(saved) } else { dismiss() } }
}
