import Foundation
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static let translateSelection = Self(
        "translateSelection",
        default: .init(.t, modifiers: [.command, .shift])
    )

    /// Quick language switcher (⌘⌃,). Pops up a floating panel for changing
    /// write/read target languages without opening the main window. Comma
    /// chosen for semantic adjacency to the macOS Preferences convention
    /// (⌘,) — same "open settings" muscle memory, but a global variant.
    static let quickLanguageSwitcher = Self(
        "quickLanguageSwitcher",
        default: .init(.comma, modifiers: [.command, .control])
    )
}

@MainActor
final class HotkeyManager: ObservableObject {
    /// The one write-mode shortcut, hardcoded to avoid user misconfiguration.
    /// Product decision: the overhead of a configurable shortcut (UI surface,
    /// onboarding complexity, support for conflicts) isn't worth it when
    /// ⌘⇧T collides with nothing common.
    static let fixedShortcut = KeyboardShortcuts.Shortcut(.t, modifiers: [.command, .shift])

    /// Same product philosophy as `fixedShortcut`: the language switcher is
    /// invoked from anywhere globally, so a stable, conflict-free chord
    /// matters more than letting users rebind. Force-reset on launch so any
    /// value an earlier dev build let through gets clobbered.
    static let fixedQuickSwitcherShortcut = KeyboardShortcuts.Shortcut(.comma, modifiers: [.command, .control])

    @Published private(set) var lastTriggerDescription: String = "never"

    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private let onTrigger: () async -> Void
    private let onQuickSwitcher: () -> Void

    init(
        onTrigger: @escaping () async -> Void,
        onQuickSwitcher: @escaping () -> Void
    ) {
        self.onTrigger = onTrigger
        self.onQuickSwitcher = onQuickSwitcher
        // Force the shortcut back to the product-fixed value on every launch.
        // If a prior version let the user rebind and they stored something
        // else, reset. This makes ⌘⇧T an invariant rather than a stored
        // setting.
        if KeyboardShortcuts.getShortcut(for: .translateSelection) != Self.fixedShortcut {
            KeyboardShortcuts.setShortcut(Self.fixedShortcut, for: .translateSelection)
        }
        KeyboardShortcuts.onKeyUp(for: .translateSelection) { [weak self] in
            self?.handleTriggered()
        }

        // Force-reset quick switcher chord on every launch — same invariant
        // logic as ⌘⇧T. onKeyDown (rather than onKeyUp) gives the panel a
        // snappier feel: the picker is visible the moment the chord lands.
        if KeyboardShortcuts.getShortcut(for: .quickLanguageSwitcher) != Self.fixedQuickSwitcherShortcut {
            KeyboardShortcuts.setShortcut(Self.fixedQuickSwitcherShortcut, for: .quickLanguageSwitcher)
        }
        KeyboardShortcuts.onKeyDown(for: .quickLanguageSwitcher) { [weak self] in
            self?.onQuickSwitcher()
        }
    }

    private func handleTriggered() {
        lastTriggerDescription = formatter.string(from: Date())
        Task { await onTrigger() }
    }

}
