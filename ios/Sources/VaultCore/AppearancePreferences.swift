import Foundation

public enum AppTheme: String, CaseIterable, Identifiable {
    case system, light, dark
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

extension AppLanguage {
    public var locale: Locale { self == .system ? .autoupdatingCurrent : Locale(identifier: rawValue) }
    public func bundle(in bundle: Bundle = .main) -> Bundle {
        guard self != .system, let path = bundle.path(forResource: rawValue, ofType: "lproj"),
              let localized = Bundle(path: path) else { return bundle }
        return localized
    }
    /// `date` in this language. `Date.formatted(date:time:)` alone uses the system's locale, which can differ from the app's language and
    /// from the text around the date.
    public func format(_ date: Date, date dateStyle: Date.FormatStyle.DateStyle, time: Date.FormatStyle.TimeStyle, timeZone: TimeZone = .autoupdatingCurrent) -> String {
        date.formatted(Date.FormatStyle(date: dateStyle, time: time, locale: locale, timeZone: timeZone))
    }
}

/// Nonsecret preferences, with the same keys, choices and defaults as Android.
public struct AppearancePreferences {
    private let defaults: UserDefaults
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    public var theme: AppTheme {
        get { defaults.string(forKey: "theme").flatMap(AppTheme.init(rawValue:)) ?? .system }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "theme") }
    }
    public var language: AppLanguage {
        get { defaults.string(forKey: "language").flatMap(AppLanguage.init(rawValue:)) ?? .system }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "language") }
    }
}
