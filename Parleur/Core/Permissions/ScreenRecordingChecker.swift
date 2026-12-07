import AppKit
import Combine
import CoreGraphics
import Foundation

/// Observes macOS Screen Recording (TCC) permission. Used by the OCR branch
/// of hover mode — without it, `CGWindowListCreateImage` silently returns
/// a black / empty image.
///
/// Polling model mirrors `AccessibilityChecker`: when the settings UI is open
/// we poll every 0.8 s so the button state flips the moment the user grants
/// access in System Settings. Between polls we re-check on
/// `didBecomeActiveNotification`.
@MainActor
final class ScreenRecordingChecker: ObservableObject {
    @Published private(set) var isGranted: Bool

    private var pollTimer: Timer?
    private var appActivationObserver: NSObjectProtocol?

    init() {
        self.isGranted = Self.preflight()
        appActivationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    deinit {
        if let o = appActivationObserver {
            NotificationCenter.default.removeObserver(o)
        }
    }

    func refresh() {
        isGranted = Self.preflight()
    }

    /// Trigger the OS permission prompt (or open System Settings when the
    /// prompt has already been declined once).
    func requestAccess() {
        _ = CGRequestScreenCaptureAccess()
        // Some macOS versions don't show the prompt if the user has already
        // answered — deep-link them to System Settings so they can flip it.
        if !isGranted {
            openSystemSettings()
        }
    }

    func openSystemSettings() {
        let urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        guard let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    func startPolling(interval: TimeInterval = 0.8) {
        stopPolling()
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        pollTimer = timer
    }

    func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    /// Non-prompting preflight check. Returns false if permission is missing
    /// or the entitlement was never granted.
    private static func preflight() -> Bool {
        CGPreflightScreenCaptureAccess()
    }
}
