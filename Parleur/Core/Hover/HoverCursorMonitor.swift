import AppKit
import Foundation

/// Reports mouse-move events as Cocoa screen coordinates (origin = bottom-left
/// of the primary screen).
///
/// Uses both a global and a local monitor so that hover mode works
/// whether the app is focused or in the background. Movement frequency is
/// naturally throttled by macOS; no extra sampling needed at this layer —
/// the session controller does the debouncing.
@MainActor
final class HoverCursorMonitor {
    private var globalMonitor: Any?
    private var localMonitor: Any?

    /// Fired on each move with the current mouse location (Cocoa coords).
    var onMove: ((CGPoint) -> Void)?

    func start() {
        stop()
        let handler: (NSEvent) -> Void = { [weak self] _ in
            // `NSEvent.locationInWindow` is only meaningful for windowed events.
            // For global move tracking, `NSEvent.mouseLocation` gives the
            // screen-space cursor position directly.
            let p = NSEvent.mouseLocation
            self?.onMove?(p)
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved],
            handler: handler
        )
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            self?.onMove?(NSEvent.mouseLocation)
            return event
        }
    }

    func stop() {
        if let m = globalMonitor { NSEvent.removeMonitor(m); globalMonitor = nil }
        if let m = localMonitor { NSEvent.removeMonitor(m); localMonitor = nil }
    }
}

/// Local key monitor for `Esc` — used by the session controller to let the
/// user force-hide the overlay without releasing the modifier.
@MainActor
final class HoverEscapeMonitor {
    private var globalMonitor: Any?
    private var localMonitor: Any?

    var onEscape: (() -> Void)?

    func start() {
        stop()
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 {  // kVK_Escape
                self?.onEscape?()
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 {
                self?.onEscape?()
            }
            return event
        }
    }

    func stop() {
        if let m = globalMonitor { NSEvent.removeMonitor(m); globalMonitor = nil }
        if let m = localMonitor { NSEvent.removeMonitor(m); localMonitor = nil }
    }
}
