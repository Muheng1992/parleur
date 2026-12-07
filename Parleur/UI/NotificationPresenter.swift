import Foundation
import AppKit
import UserNotifications

/// User-facing post for one-off notifications (clipboard translation
/// result, "no text in clipboard", "Something went wrong", etc.).
///
/// HISTORY: this used to fall back to `NSAlert.runModal()` when
/// notification permission was denied, which on macOS yanked the user
/// out of full-screen Spaces (the alert opens in the app's home Space
/// and Mission Control follows). Now everything is routed through
/// `ToastPresenter`, which uses an `NSPanel` with `.canJoinAllSpaces +
/// .nonactivatingPanel` and floats over whatever Space the user is in.
///
/// We still fire the system Notification Center post when permission
/// is granted, so notifications persist for the user to scroll back to —
/// but that's best-effort, not the primary surface.
@MainActor
struct NotificationPresenter {
    /// Post a notification.
    /// - Parameters:
    ///   - title: short header. Generic app titles ("Parleur") get folded
    ///     into the body to avoid wasting toast real estate.
    ///   - body: the message body.
    static func post(title: String, body: String) async {
        let toast = renderForToast(title: title, body: body)

        if isErrorish(title: title) {
            ToastPresenter.shared.showError(toast)
        } else {
            ToastPresenter.shared.showMessage(toast)
        }

        // Best-effort: also drop into Notification Center so the user can
        // find it later if they missed the toast. Silently no-op if
        // permission not granted — DO NOT prompt, DO NOT alert. The whole
        // point of this rewrite is to never block on a modal in
        // full-screen.
        await postToSystemIfAuthorized(title: title, body: body)
    }

    private static func renderForToast(title: String, body: String) -> String {
        // "Parleur" alone is just the app name — drops to keep the toast tight.
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedTitle.isEmpty || trimmedTitle.caseInsensitiveCompare("Parleur") == .orderedSame {
            return body
        }
        return "\(trimmedTitle) — \(body)"
    }

    private static func isErrorish(title: String) -> Bool {
        let t = title.lowercased()
        return t.contains("wrong")
            || t.contains("error")
            || t.contains("failed")
            || t.contains("can't")
            || t.contains("couldn't")
    }

    private static func postToSystemIfAuthorized(title: String, body: String) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized
            || settings.authorizationStatus == .provisional else {
            return
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        try? await center.add(request)
    }
}
