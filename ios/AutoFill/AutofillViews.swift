import SwiftUI
import VaultCore

/// The extension's screens, in the language and appearance chosen in PassVault.
struct AutofillRoot: View {
    @ObservedObject var model: AutofillModel
    var body: some View {
        let preferences = AutofillSettings.preferences
        NavigationStack {
            Group {
                switch model.stage {
                case .loading: ProgressView()
                case .unavailable(let text): UnavailableView(text: text)
                case .locked: AutofillUnlockView(model: model)
                case .open: AutofillPickView(model: model)
                }
            }
            .navigationTitle(L.autofill_title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L.main_cancel) { model.cancel() }.accessibilityIdentifier("autofill.cancel") } }
        }
        .environment(\.locale, preferences.language.locale)
        .preferredColorScheme(preferences.theme == .light ? .light : preferences.theme == .dark ? .dark : nil)
        .tint(Color(light: 0x244E87, dark: 0xA9C7FF))
    }
}

private extension Color {
    /// The app's brand blue, as `Color.aPrimary` in the app.
    init(light: UInt32, dark: UInt32) {
        self.init(UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
        })
    }
}

private struct UnavailableView: View {
    let text: String
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.trianglebadge.exclamationmark").font(.system(size: 44)).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(text).multilineTextAlignment(.center)
        }.padding(32)
    }
}

private struct AutofillHeader: View {
    let target: String
    var body: some View {
        VStack(spacing: 8) {
            Image("vault_icon").resizable().scaledToFit().frame(width: 72, height: 72).accessibilityHidden(true)
            Text(L.autofill_unlock).font(.title3.bold()).multilineTextAlignment(.center)
            Text(L.autofill_for(target)).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity).padding(.vertical, 8)
    }
}

struct AutofillUnlockView: View {
    @ObservedObject var model: AutofillModel
    @State private var password = ""
    var body: some View {
        Form {
            Section { AutofillHeader(target: model.target) }.listRowBackground(Color.clear)
            Section {
                // No content type: iOS must not offer saved passwords for PassVault's own password here.
                PasswordInput(label: L.main_app_password, text: $password)
                Button(L.main_unlock_vault) { let value = password; password = ""; model.unlock(password: value) }
                    .disabled(password.isEmpty || model.busy)
                if model.biometricEnabled {
                    Button(L.main_unlock_with_biometrics, systemImage: BiometricAvailability.systemImage) { model.unlockWithBiometrics() }.disabled(model.busy)
                }
            } footer: { Text(L.main_attempts_remaining(model.attempts)) }
            if !model.message.isEmpty {
                Section { Label(model.message, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.red) }
            }
        }
        .overlay { if model.busy { ProgressView().padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16)) } }
        .onDisappear { password = "" }
    }
}

struct AutofillPickView: View {
    @ObservedObject var model: AutofillModel
    @State private var query = ""
    var body: some View {
        let shown = AutofillMatch.shown(model.logins, suggested: model.suggested, query: query)
        List {
            Section {
                if shown.records.isEmpty {
                    Text(model.logins.isEmpty ? L.autofill_no_logins : L.autofill_no_results).foregroundStyle(.secondary)
                }
                ForEach(shown.records) { record in
                    Button { model.confirming = record } label: { LoginRow(record: record) }.buttonStyle(.plain)
                }
            } header: {
                Text(!query.trimmingCharacters(in: .whitespaces).isEmpty ? L.main_search : shown.suggested ? L.autofill_suggested : L.autofill_all_logins)
            } footer: {
                if query.trimmingCharacters(in: .whitespaces).isEmpty && !shown.suggested && !model.logins.isEmpty {
                    Text(L.autofill_no_match)
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
        .autocorrectionDisabled()
        // Matching a website only puts a login first: the user always confirms where it goes, as on Android.
        .alert(L.autofill_confirm_title, isPresented: Binding(get: { model.confirming != nil }, set: { if !$0 { model.confirming = nil } }), presenting: model.confirming) { record in
            Button(L.autofill_fill) { model.fill(record) }
            Button(L.main_cancel, role: .cancel) { model.confirming = nil }
        } message: { record in
            Text(L.autofill_confirm_body(title(record), model.target))
        }
    }
    private func title(_ record: VaultRecord) -> String { record.name.isEmpty ? record.website : record.name }
}

private struct LoginRow: View {
    let record: VaultRecord
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "key.fill").foregroundStyle(.tint).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(record.name.isEmpty ? record.website : record.name).font(.body).lineLimit(1)
                if let detail = AutofillMatch.username(record) ?? (record.website.isEmpty ? nil : record.website) {
                    Text(detail).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if record.favorite { Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow).accessibilityLabel(L.main_favorite) }
        }.contentShape(Rectangle())
    }
}
