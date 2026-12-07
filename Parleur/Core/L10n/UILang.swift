import Foundation
import AppKit

// CONTEXT: All translated copy lives in `Resources/Localizable.xcstrings`.
// This file owns the runtime language-switch plumbing.
//
// ## Why AppleLanguages + restart, not `.environment(\.locale, ...)`
//
// macOS `String(localized:)` and SwiftUI `Text("Setup")` both look up
// translations via `Bundle.main.preferredLocalizations`, which is fixed at
// launch from `UserDefaults["AppleLanguages"]` + the system locale.
// `.environment(\.locale, ...)` only affects FORMATTERS (number / date
// interpolation) — it does NOT redirect translation table lookup. So the
// only practical ways to in-app override the UI language are:
//
//   (a) Restart on switch — write `["zh-Hant"]` to `AppleLanguages` and
//       relaunch. Standard macOS pattern (DeepL, 1Password, Office).
//   (b) Bundle swizzling — hacky.
//   (c) Pass `bundle:` to every translation call — bloats every call site.
//
// We use (a) for the live UI and (c) only inside testable static helpers
// (they take `locale:` and resolve via the matching `.lproj` sub-bundle so
// tests are deterministic regardless of host system language).

/// Supported UI languages. Raw value matches the `.lproj` region tag baked
/// into the app by Xcode's String Catalog.
enum UILang: String, CaseIterable, Identifiable {
    case en
    case zhHant = "zh-Hant"
    case ja
    case ko

    var id: String { rawValue }

    /// Each language's name in its own script — so a user who can only read
    /// Korean can still find Korean in the picker.
    var displayName: String {
        switch self {
        case .en:     return "English"
        case .zhHant: return "繁體中文"
        case .ja:     return "日本語"
        case .ko:     return "한국어"
        }
    }

    var locale: Locale { Locale(identifier: rawValue) }
}

/// Globally-current UI language preference.
enum UIPrefs {
    static let defaultsKey = "uiLanguage"
    private static let appleLanguagesKey = "AppleLanguages"

    /// Resolved current language. Default = system primary if known,
    /// otherwise English. Reads UserDefaults each call (cheap).
    static var current: UILang {
        if let raw = UserDefaults.standard.string(forKey: defaultsKey),
           let lang = UILang(rawValue: raw) {
            return lang
        }
        return systemFallback()
    }

    static var locale: Locale { current.locale }

    /// Apply the saved `uiLanguage` to `AppleLanguages` so Bundle lookup
    /// resolves against the user's pick. Call once from the app entry
    /// point BEFORE any UI loads — Bundle reads `preferredLocalizations`
    /// once and caches it.
    static func applyToBundleAtLaunch() {
        guard let raw = UserDefaults.standard.string(forKey: defaultsKey),
              UILang(rawValue: raw) != nil else { return }
        UserDefaults.standard.set([raw], forKey: appleLanguagesKey)
    }

    /// Persist the user's pick. Returns `true` if the language actually
    /// changed (caller should prompt the user to restart). Writes BOTH
    /// `uiLanguage` (our key) and `AppleLanguages` (Bundle's key) so the
    /// next launch picks up the new language.
    @discardableResult
    static func set(_ lang: UILang) -> Bool {
        let changed = current != lang
        UserDefaults.standard.set(lang.rawValue, forKey: defaultsKey)
        UserDefaults.standard.set([lang.rawValue], forKey: appleLanguagesKey)
        return changed
    }

    /// Clear the override. Next launch falls back to the system language.
    static func resetToSystem() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
        UserDefaults.standard.removeObject(forKey: appleLanguagesKey)
    }

    /// `.lproj` sub-bundle for `locale`, falling back to `Bundle.main` if
    /// the language isn't packaged in the app. Use this when calling
    /// `String(localized:bundle:locale:)` from a static helper that wants
    /// to honour an explicit locale (testable code paths).
    static func bundle(for locale: Locale) -> Bundle {
        let id = locale.identifier
        if let path = Bundle.main.path(forResource: id, ofType: "lproj"),
           let b = Bundle(path: path) {
            return b
        }
        return .main
    }

    /// Relaunch the running app. Used after the user changes UI language —
    /// only a fresh `Bundle.main.preferredLocalizations` read pulls in the
    /// new translations.
    static func relaunchApp() {
        let url = Bundle.main.bundleURL
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        task.arguments = ["-n", url.path]
        try? task.run()
        NSApp.terminate(nil)
    }

    private static func systemFallback() -> UILang {
        let preferred = Locale.preferredLanguages.first ?? "en"
        if preferred.hasPrefix("zh-Hant") || preferred.hasPrefix("zh-TW") {
            return .zhHant
        }
        if preferred.hasPrefix("ja") {
            return .ja
        }
        if preferred.hasPrefix("ko") {
            return .ko
        }
        if preferred.hasPrefix("zh") {
            return .zhHant
        }
        return .en
    }
}
