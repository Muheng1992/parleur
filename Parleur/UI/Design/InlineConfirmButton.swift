import SwiftUI

/// Linear / Notion-style inline confirmation for destructive actions.
///
/// Replaces the `.alert("Delete?", isPresented: …)` pattern, which on
/// macOS opens an `NSAlert` that yanks the user out of full-screen
/// Spaces. The destructive button is replaced **in place** by a small
/// "Confirm <verb> · Cancel" pair until the user picks one.
///
/// USAGE
///
/// ```swift
/// InlineConfirmButton(
///     confirmLabel: "Confirm clear",
///     cancelLabel: "Cancel",
///     role: .destructive,
///     onConfirm: { history.clearAll() }
/// ) {
///     Text("Clear all")
/// }
/// ```
///
/// - The closure-passed label appears in the *idle* state (use any
///   styling — plain `Button`, `HTButton`, etc., however the rest of
///   the surrounding UI looks).
/// - Once tapped, the view swaps to two plain SwiftUI buttons. After
///   `resetAfter` seconds with no further click, falls back to idle.
/// - `onConfirm` fires only on the second-tap path.
struct InlineConfirmButton<IdleLabel: View>: View {
    let confirmLabel: String
    let cancelLabel: String
    let role: ButtonRole?
    let resetAfter: TimeInterval
    let onConfirm: () -> Void
    @ViewBuilder let idleLabel: () -> IdleLabel

    @State private var confirming = false
    @State private var resetTask: Task<Void, Never>?

    init(
        confirmLabel: String = "Confirm",
        cancelLabel: String = "Cancel",
        role: ButtonRole? = .destructive,
        resetAfter: TimeInterval = 4,
        onConfirm: @escaping () -> Void,
        @ViewBuilder idleLabel: @escaping () -> IdleLabel
    ) {
        self.confirmLabel = confirmLabel
        self.cancelLabel = cancelLabel
        self.role = role
        self.resetAfter = resetAfter
        self.onConfirm = onConfirm
        self.idleLabel = idleLabel
    }

    var body: some View {
        if confirming {
            HStack(spacing: 6) {
                Button(confirmLabel, role: role) {
                    cancelReset()
                    confirming = false
                    onConfirm()
                }
                Button(cancelLabel, role: .cancel) {
                    cancelReset()
                    confirming = false
                }
                .keyboardShortcut(.cancelAction)
            }
            .transition(.opacity)
        } else {
            Button(role: role) {
                confirming = true
                scheduleReset()
            } label: {
                idleLabel()
            }
        }
    }

    private func scheduleReset() {
        cancelReset()
        let secs = resetAfter
        resetTask = Task { [secs] in
            try? await Task.sleep(nanoseconds: UInt64(secs * 1_000_000_000))
            if !Task.isCancelled {
                await MainActor.run {
                    self.confirming = false
                    self.resetTask = nil
                }
            }
        }
    }

    private func cancelReset() {
        resetTask?.cancel()
        resetTask = nil
    }
}
