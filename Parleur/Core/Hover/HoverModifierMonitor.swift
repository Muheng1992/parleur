import AppKit
import Foundation

/// Which modifier key combo arms hover mode. Maps to the `hoverModifier`
/// Defaults key (kept for migration of older installs).
///
/// Product decision: the default is `.controlOption` (two-key combo) so a
/// stray Option press while typing doesn't trigger hover. Single-key cases
/// are retained for backward compat / power users who manually edit
/// UserDefaults, but there's no UI to pick them anymore.
enum HoverModifier: String, CaseIterable {
    case option, shift, control, command, disabled
    /// Control + Option held together. Default.
    case controlOption
    /// Option + Command held together.
    case optionCommand
    /// Control + Shift held together.
    case controlShift

    init(rawOrDefault raw: String) {
        self = HoverModifier(rawValue: raw) ?? .controlOption
    }

    /// The NSEvent.ModifierFlags whose presence means "this combo is held".
    /// For two-key combos this is a set — `contains(mask)` is true only when
    /// ALL flags in the set are pressed simultaneously.
    var flagMask: NSEvent.ModifierFlags? {
        switch self {
        case .option: return .option
        case .shift: return .shift
        case .control: return .control
        case .command: return .command
        case .controlOption: return [.control, .option]
        case .optionCommand: return [.option, .command]
        case .controlShift: return [.control, .shift]
        case .disabled: return nil
        }
    }
}

/// Monitors the globally-pressed state of a single modifier key. Delivers a
/// boolean stream to the handler whenever the configured modifier transitions
/// between pressed and released.
///
/// WHY two monitors: `.flagsChanged` only fires in the focused app via the
/// local monitor; for other apps we also need a global monitor. Both pass the
/// same NSEvent, so we dedupe on the state transition.
@MainActor
final class HoverModifierMonitor {
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private(set) var isPressed: Bool = false
    var modifier: HoverModifier = .controlOption

    /// Callback on every transition. Called on the main thread.
    var onChange: ((Bool) -> Void)?

    func start() {
        stop()
        let handler: (NSEvent) -> Void = { [weak self] event in
            self?.handle(event: event)
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.flagsChanged],
            handler: handler
        )
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged]) { [weak self] event in
            self?.handle(event: event)
            return event
        }
    }

    func stop() {
        if let m = globalMonitor { NSEvent.removeMonitor(m); globalMonitor = nil }
        if let m = localMonitor { NSEvent.removeMonitor(m); localMonitor = nil }
        isPressed = false
    }

    deinit {
        // WHY: monitors must be removed on the same actor they were added on.
        // MainActor cleanup happens automatically because HoverSessionController
        // calls stop() during its own deinit (both @MainActor).
    }

    private func handle(event: NSEvent) {
        guard let mask = modifier.flagMask else {
            if isPressed {
                isPressed = false
                onChange?(false)
            }
            return
        }
        let pressed = event.modifierFlags.contains(mask)
        guard pressed != isPressed else { return }
        isPressed = pressed
        onChange?(pressed)
    }
}
