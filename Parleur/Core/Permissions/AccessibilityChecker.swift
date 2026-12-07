import Foundation
import AppKit
import ApplicationServices

@MainActor
protocol AccessibilityChecking: AnyObject {
    var isTrusted: Bool { get }
    func refresh()
    func promptAndOpenSettings()
}

@MainActor
final class AccessibilityChecker: ObservableObject, AccessibilityChecking {
    @Published private(set) var isTrusted: Bool
    private let probe: () -> Bool
    private var pollTimer: Timer?

    init(probe: @escaping () -> Bool = { AXIsProcessTrusted() }) {
        self.probe = probe
        self.isTrusted = probe()
    }

    func refresh() {
        isTrusted = probe()
    }

    func promptAndOpenSettings() {
        // WHY: Use the Apple-provided CFString constant (bridged via `as String`)
        // rather than a hardcoded key literal — keeps us forward-compatible if
        // Apple ever renames the key and avoids a silent no-op.
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options: CFDictionary = [key: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        refresh()
    }

    func startPolling(interval: TimeInterval) {
        stopPolling()
        pollTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }
}
