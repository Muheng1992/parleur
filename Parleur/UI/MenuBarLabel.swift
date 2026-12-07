import SwiftUI

// WHY: The icon shown in the menu bar label needs to reflect `isRunning`
// plus the active conversation setting. `MenuBarExtra`'s `label:` closure
// does NOT inherit `@EnvironmentObject`s attached to the content view, so
// both are attached explicitly at the MenuBarExtra call site (see
// ParleurApp.swift) and read here.
struct MenuBarLabel: View {
    @EnvironmentObject private var orchestrator: TranslateOrchestrator
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var library: PresetLibrary

    // WHY: Extracted so the busy/idle mapping is unit-testable without
    // constructing a SwiftUI view hierarchy or faking @EnvironmentObject.
    static func symbolName(isRunning: Bool) -> String {
        isRunning ? "arrow.triangle.2.circlepath" : "character.bubble"
    }

    /// Localized accessibility label. `locale:` is required so unit tests
    /// can assert on a specific language; production callers default to
    /// `Locale.current` which (after `UIPrefs.applyToBundleAtLaunch()`)
    /// resolves to the user's chosen UI language.
    static func accessibilityLabel(isRunning: Bool, locale: Locale = .current) -> String {
        // Brand name "Parleur" intentionally does not flow through the
        // catalog — it's the same in every language.
        if !isRunning { return "Parleur" }
        return String(localized: "Thinking", bundle: UIPrefs.bundle(for: locale), locale: locale)
    }

    /// Menu-bar text that follows the current conversation setting.
    /// Nil when no setting is active — the label then shows just the
    /// icon so the menu bar isn't cluttered by default. Resolves the
    /// label via `PresetLibrary` so user-authored custom presets show by
    /// their chosen name (rather than the generic "Custom").
    private var settingLabel: String? {
        let trimmed = settings.conversationSetting.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return library.activeLabel(forInstruction: trimmed)
    }

    var body: some View {
        // WHY HStack: SwiftUI on macOS renders MenuBarExtra labels with
        // whatever view tree we return; an HStack with icon + text puts
        // us on the same footing as native status-bar apps (time, battery,
        // Clipy, Alfred, etc.) that show short text alongside an icon.
        return HStack(spacing: 4) {
            iconView
            if let label = settingLabel {
                Text(verbatim: label)
                    .font(.system(size: 12, weight: .medium))
            }
        }
        .accessibilityLabel(Self.accessibilityLabel(isRunning: orchestrator.isRunning))
    }

    @ViewBuilder
    private var iconView: some View {
        // WHY: `.symbolEffect(.pulse, ...)` is macOS 14+. The deployment
        // target is 13.0, so we fall back to a static icon swap on macOS
        // 13 and use `.pulse` on 14+.
        if #available(macOS 14, *) {
            Image(systemName: Self.symbolName(isRunning: orchestrator.isRunning))
                .symbolEffect(.pulse, options: .repeating, isActive: orchestrator.isRunning)
        } else {
            Image(systemName: Self.symbolName(isRunning: orchestrator.isRunning))
        }
    }
}
