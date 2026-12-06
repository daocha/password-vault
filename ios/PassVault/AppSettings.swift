import SwiftUI
import UIKit
import VaultCore

/// The text of message `id` (localization/shared/messages.json) in the app's language. Call it through `L` (L10n.swift), which
/// names every message the app has, so a wrong ID does not compile. It reads the saved language, which `AppSettings.language`
/// writes as it changes, so it works off the main thread too (the Face ID prompt).
func localized(_ id: String) -> String {
    AppearancePreferences().language.bundle().localizedString(forKey: id, value: nil, table: nil)
}

func localizedFormat(_ id: String, _ arguments: CVarArg...) -> String {
    String(format: localized(id), locale: AppearancePreferences().language.locale, arguments: arguments)
}

/// A date in the app's language; `Date.formatted` alone uses the system's locale.
@MainActor func localizedDate(_ date: Date, date dateStyle: Date.FormatStyle.DateStyle, time: Date.FormatStyle.TimeStyle) -> String {
    AppSettings.shared.language.format(date, date: dateStyle, time: time)
}

/// "today", "yesterday" or "12 days ago" in the app's language, worded as Android's backup reminder words it.
@MainActor func backupAge(_ date: Date, now: Date = Date()) -> String {
    switch BackupReminder.daysSince(date, now: now) {
    case 0: L.backup_today
    case 1: L.backup_yesterday
    case let days: L.backup_days_ago(days)
    }
}

/// How soon the vault locks after the app leaves the screen; the same choices as Android.
enum AutoLock: String, CaseIterable, Identifiable {
    case immediately, oneMinute, fiveMinutes, deviceLock
    var id: String { rawValue }
    var label: String {
        switch self {
        case .immediately: L.app_autolock_immediately
        case .oneMinute: L.app_autolock_1m
        case .fiveMinutes: L.app_autolock_5m
        case .deviceLock: L.app_autolock_device
        }
    }
    /// Seconds in the background before locking; nil when only locking the device does it.
    var delay: TimeInterval? {
        switch self {
        case .immediately: 0
        case .oneMinute: 60
        case .fiveMinutes: 300
        case .deviceLock: nil
        }
    }
}

/// How long a copied secret stays on the clipboard; the same choices as Android.
enum ClipboardClear: String, CaseIterable, Identifiable {
    case s30, m1, m2, m5, m10, m15, never
    var id: String { rawValue }
    var label: String {
        switch self {
        case .s30: L.seed_clip_30s
        case .m1: L.seed_clip_1m
        case .m2: L.seed_clip_2m
        case .m5: L.seed_clip_5m
        case .m10: L.seed_clip_10m
        case .m15: L.seed_clip_15m
        case .never: L.main_never
        }
    }
    var seconds: TimeInterval? {
        switch self {
        case .s30: 30
        case .m1: 60
        case .m2: 120
        case .m5: 300
        case .m10: 600
        case .m15: 900
        case .never: nil
        }
    }
}

/// Preferences that hold no secrets, so they live in ordinary UserDefaults. Defaults match Android's.
@MainActor final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let defaults = UserDefaults.standard
    private let appearance = AppearancePreferences()
    @Published var theme: AppTheme { didSet { appearance.theme = theme; shareWithAutofill(); applyInterfaceStyle() } }
    @Published var language: AppLanguage { didSet { appearance.language = language; shareWithAutofill() } }
    /// AutoFill shows the same language and appearance; it reads them from the app group (nonsecret).
    private func shareWithAutofill() {
        guard let shared = SharedVault.preferences else { return }
        let copy = AppearancePreferences(defaults: shared)
        copy.theme = theme; copy.language = language
    }
    /// Sets the style on every window, so sheets and covers follow the chosen theme at once. SwiftUI's preferredColorScheme alone left presented screens (the settings sheet holding this picker) and the root on the old style.
    func applyInterfaceStyle() {
        let style: UIUserInterfaceStyle = switch theme { case .system: .unspecified; case .light: .light; case .dark: .dark }
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows { window.overrideUserInterfaceStyle = style }
        }
    }
    var colorScheme: ColorScheme? {
        switch theme {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
    @Published var autoLock: AutoLock { didSet { defaults.set(autoLock.rawValue, forKey: "autoLock") } }
    @Published var allowCopy: Bool { didSet { defaults.set(allowCopy, forKey: "allowCopy"); if !allowCopy { SecretClipboard.clear() } } }
    @Published var clipboardClear: ClipboardClear { didSet { defaults.set(clipboardClear.rawValue, forKey: "clipboardClear") } }
    @Published var clearClipboardOnLock: Bool { didSet { defaults.set(clearClipboardOnLock, forKey: "clearClipOnLock") } }
    /// Gives iOS each login's site and username so it offers PassVault above the keyboard (`AutofillIdentitySync`). Off by default.
    @Published var autofillShowLogins: Bool { didSet {
        defaults.set(autofillShowLogins, forKey: AutofillIdentitySync.settingKey)
        if !autofillShowLogins { AutofillIdentitySync.clear() }
    } }
    @Published var generator: GeneratorOptions { didSet {
        defaults.set(generator.length, forKey: "genLength"); defaults.set(generator.letters, forKey: "genLetters")
        defaults.set(generator.numbers, forKey: "genNumbers"); defaults.set(generator.symbols, forKey: "genSymbols")
    } }
    private init() {
        theme = appearance.theme
        language = appearance.language
        autoLock = defaults.string(forKey: "autoLock").flatMap(AutoLock.init) ?? .immediately
        allowCopy = defaults.object(forKey: "allowCopy") as? Bool ?? true
        clipboardClear = defaults.string(forKey: "clipboardClear").flatMap(ClipboardClear.init) ?? .m1
        clearClipboardOnLock = defaults.object(forKey: "clearClipOnLock") as? Bool ?? true
        autofillShowLogins = defaults.bool(forKey: AutofillIdentitySync.settingKey)
        var options = GeneratorOptions(length: (defaults.object(forKey: "genLength") as? Int ?? 10).clamped(GeneratorOptions.minLength, GeneratorOptions.maxLength),
                                       letters: defaults.object(forKey: "genLetters") as? Bool ?? true, numbers: defaults.object(forKey: "genNumbers") as? Bool ?? true,
                                       symbols: defaults.object(forKey: "genSymbols") as? Bool ?? true)
        if !options.letters && !options.numbers && !options.symbols { options = GeneratorOptions() }
        generator = options
        shareWithAutofill()
    }
}

private extension Int { func clamped(_ low: Int, _ high: Int) -> Int { Swift.min(Swift.max(self, low), high) } }

/// The one place a secret is put on the pasteboard: this device only (never Universal Clipboard), and removed after the chosen delay.
@MainActor enum SecretClipboard {
    private static var lastChange: Int?
    static func copy(_ value: String) {
        let settings = AppSettings.shared
        guard settings.allowCopy else { return }
        var options: [UIPasteboard.OptionsKey: Any] = [.localOnly: true]
        if let seconds = settings.clipboardClear.seconds { options[.expirationDate] = Date().addingTimeInterval(seconds) }
        UIPasteboard.general.setItems([["public.utf8-plain-text": value]], options: options)
        lastChange = UIPasteboard.general.changeCount
    }
    /// Empties the pasteboard only if it still holds what this app copied.
    static func clear() {
        guard let lastChange, UIPasteboard.general.changeCount == lastChange else { return }
        UIPasteboard.general.setItems([], options: [:]); Self.lastChange = nil
    }
    static func clearOnLock() { if AppSettings.shared.clearClipboardOnLock { clear() } }
}
