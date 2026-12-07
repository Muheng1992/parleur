import SwiftUI
import AppKit
import Combine

/// Helpers for applying the user's Appearance setting to windows.
///
/// The stored value lives in `AppSettings.appearanceOverride` and is one of:
///   - `"auto"`  — follow system appearance
///   - `"light"` — force Aqua
///   - `"dark"`  — force DarkAqua
///
/// Apply via:
///   `.preferredColorScheme(AppearanceOverride.colorScheme(settings.appearanceOverride))`
enum AppearanceOverride {
    static func colorScheme(_ raw: String) -> ColorScheme? {
        switch raw {
        case "light": return .light
        case "dark":  return .dark
        default:      return nil   // auto = follow system
        }
    }
}

extension View {
    /// Convenience: apply the user's appearance preference to this view tree.
    /// Only reactive when called inside a SwiftUI View body; for static
    /// roots constructed in `AppDelegate`, wrap in `AppearanceHost` instead.
    func htAppearance(_ settings: AppSettings) -> some View {
        self.preferredColorScheme(AppearanceOverride.colorScheme(settings.appearanceOverride))
    }
}

/// Reactive wrapper that re-applies `.preferredColorScheme(...)` AND directly
/// sets `NSWindow.appearance` whenever the user override or system theme
/// changes.
///
/// **Why both routes.** SwiftUI's `.preferredColorScheme()` alone is
/// insufficient in practice:
///   - For "auto", SwiftUI doesn't immediately re-resolve the window's
///     effective appearance when switching back from a forced theme — the
///     window stays in its old state until something triggers a redraw
///     (clicking outside the app, resizing, etc.)
///   - `MenuBarExtra(.window)` popovers ignore preferredColorScheme entirely
///     on macOS 14+; their backing window inherits from the menu bar.
///
/// We bypass both by reaching the underlying `NSWindow` via
/// `WindowAppearanceForcer` and assigning `window.appearance` explicitly.
/// `@State systemIsDark` re-renders on `AppleInterfaceThemeChangedNotification`
/// so Auto mode tracks the system live.
struct AppearanceHost<Content: View>: View {
    @ObservedObject var settings: AppSettings
    @State private var systemIsDark: Bool = AppearanceHost.readSystemIsDark()
    private let content: Content
    private let forceWindowAppearance: Bool

    /// - Parameter forceWindowAppearance: when true, also reaches the
    ///   underlying `NSWindow` and sets `window.appearance` directly. Use
    ///   for surfaces that ignore SwiftUI's preferredColorScheme — notably
    ///   `MenuBarExtra(.window)` popovers and standard titled NSWindows
    ///   that need the theme switch to be instant.
    ///
    ///   **Don't enable for borderless transparent NSPanels** — setting
    ///   `appearance` on those forces macOS to allocate an opaque backing
    ///   surface tinted with the theme, which paints a rectangular fill
    ///   behind the rounded SwiftUI card.
    init(_ settings: AppSettings,
         forceWindowAppearance: Bool = false,
         @ViewBuilder content: () -> Content) {
        self.settings = settings
        self.forceWindowAppearance = forceWindowAppearance
        self.content = content()
    }

    var body: some View {
        content
            .preferredColorScheme(scheme)
            .modifier(OptionalWindowAppearance(active: forceWindowAppearance,
                                               appearance: nsAppearance))
            .onReceive(NotificationCenter.default.publisher(for: FloatingAppearance.didChangeNotification)) { _ in
                let now = AppearanceHost.readSystemIsDark()
                if now != systemIsDark { systemIsDark = now }
            }
    }

    private var scheme: ColorScheme {
        switch settings.appearanceOverride {
        case "light": return .light
        case "dark":  return .dark
        default:      return systemIsDark ? .dark : .light
        }
    }

    private var nsAppearance: NSAppearance? {
        switch settings.appearanceOverride {
        case "light": return NSAppearance(named: .aqua)
        case "dark":  return NSAppearance(named: .darkAqua)
        default:      return NSAppearance(named: systemIsDark ? .darkAqua : .aqua)
        }
    }

    private static func readSystemIsDark() -> Bool {
        UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    }
}

/// Conditionally apply `WindowAppearanceForcer` so floating transparent
/// NSPanels can opt out (setting `appearance` on a borderless panel makes
/// macOS allocate an opaque themed backing surface, painting a grey
/// rectangle behind the rounded SwiftUI card).
private struct OptionalWindowAppearance: ViewModifier {
    let active: Bool
    let appearance: NSAppearance?

    func body(content: Content) -> some View {
        if active {
            content.background(WindowAppearanceForcer(appearance: appearance))
        } else {
            content
        }
    }
}

/// Bridge to set the hosting `NSWindow.appearance` from inside SwiftUI.
/// Used by `AppearanceHost` (when `forceWindowAppearance` is enabled) to
/// flip windows that don't honor `.preferredColorScheme()` — notably
/// `MenuBarExtra(.window)` popovers.
private struct WindowAppearanceForcer: NSViewRepresentable {
    let appearance: NSAppearance?

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        Self.apply(view: v, appearance: appearance)
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        Self.apply(view: nsView, appearance: appearance)
    }

    private static func apply(view: NSView, appearance: NSAppearance?) {
        // The view's window may not be attached yet on first call; defer
        // to next runloop tick so MenuBarExtra popovers (which create
        // their window lazily on first show) get caught.
        DispatchQueue.main.async {
            view.window?.appearance = appearance
        }
    }
}

/// Coordinates appearance for *floating* NSPanels (hover overlay, toast,
/// quick switcher) and other rootless surfaces (MenuBarExtra popover) that
/// would otherwise render with a stale effective appearance.
///
/// **Why this exists.** Borderless `NSPanel`s created with no parent window
/// don't reliably pick up `NSApp.effectiveAppearance` — their dynamic
/// `NSColor` resolvers can lock onto whatever appearance was current at
/// first draw, leaving the panel stuck in dark when the user flips system
/// theme to light (and vice-versa). The fix is to explicitly set
/// `panel.appearance` at creation and update it whenever the system theme
/// or user override changes.
@MainActor
enum FloatingAppearance {
    /// Posted when either `NSApp.effectiveAppearance` or
    /// `AppSettings.appearanceOverride` changes. Floating-panel managers
    /// observe this and re-apply `panel.appearance = current()`.
    static let didChangeNotification = Notification.Name("ParleurFloatingAppearanceDidChange")

    /// Resolves to the appearance floating panels should currently use.
    /// Honors user override; for "auto" reads the **system** preference
    /// directly via `AppleInterfaceStyle` rather than `NSApp.effectiveAppearance`.
    ///
    /// **Why bypass NSApp.** When SwiftUI applies `.preferredColorScheme(.light)`
    /// (via `AppearanceHost` while the user has Theme = Light), it ripples up
    /// to NSApp's effectiveAppearance. If we then switch back to "auto" and
    /// read NSApp.effectiveAppearance, we still see `.aqua` for an instant
    /// (or longer) — the panels would stay light even though the system is
    /// dark. Reading `UserDefaults` bypasses that and always reflects what
    /// the user picked in System Settings → Appearance.
    static func current() -> NSAppearance {
        switch AppSettings.shared.appearanceOverride {
        case "light": return NSAppearance(named: .aqua) ?? NSApp.effectiveAppearance
        case "dark":  return NSAppearance(named: .darkAqua) ?? NSApp.effectiveAppearance
        default:      return systemAppearance()
        }
    }

    private static func systemAppearance() -> NSAppearance {
        let isDark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        return NSAppearance(named: isDark ? .darkAqua : .aqua) ?? NSApp.effectiveAppearance
    }

    private static var kvo: NSKeyValueObservation?
    private static var settingsSink: AnyCancellable?
    private static var systemThemeObserver: NSObjectProtocol?

    /// Wire up three signals into `didChangeNotification`:
    ///   1. KVO on `NSApp.effectiveAppearance` (covers most app-level changes)
    ///   2. Combine sink on `settings.$appearanceOverride` (in-app picker)
    ///   3. `AppleInterfaceThemeChangedNotification` from
    ///      `DistributedNotificationCenter` (system-level theme switch — fires
    ///      even when NSApp.appearance is overridden, which is the case
    ///      whenever the user has set Theme to Light or Dark)
    /// Idempotent: safe to call once at app launch.
    static func startObserving(settings: AppSettings) {
        guard kvo == nil else { return }
        kvo = NSApp.observe(\.effectiveAppearance, options: [.new]) { _, _ in
            Task { @MainActor in
                NotificationCenter.default.post(name: didChangeNotification, object: nil)
            }
        }
        settingsSink = settings.$appearanceOverride
            .removeDuplicates()
            .sink { _ in
                Task { @MainActor in
                    NotificationCenter.default.post(name: didChangeNotification, object: nil)
                }
            }
        systemThemeObserver = DistributedNotificationCenter.default.addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                NotificationCenter.default.post(name: didChangeNotification, object: nil)
            }
        }
    }
}
