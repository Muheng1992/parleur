import SwiftUI
import KeyboardShortcuts

/// Setup tab — at-a-glance status dashboard.
///
/// Replaces the old vertical checklist. Each prerequisite (Accessibility /
/// API key / Write hotkey / Hover mode) is its own card; ready cards show
/// a green dot, blocked cards show a yellow dot + an inline action button
/// to fix it. Top hero summarises overall readiness so the user knows
/// whether anything still needs their attention.
struct SetupTab: View {
    @EnvironmentObject var accessibility: AccessibilityChecker
    @EnvironmentObject var settings: AppSettings

    /// The only hard blocker is Accessibility permission (the API key is
    /// handled on the API tab / onboarding). Everything else is just
    /// status to glance at.
    private var allReady: Bool {
        accessibility.isTrusted
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HT.Space.s5) {
                hero
                grid
            }
            .padding(.horizontal, HT.Space.s6)
            .padding(.vertical, HT.Space.s5)
            .frame(maxWidth: 920, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollContentBackground(.hidden)
        .onAppear {
            accessibility.startPolling(interval: 1.0)
        }
        .onDisappear {
            accessibility.stopPolling()
        }
    }

    // MARK: - Hero

    private var hero: some View {
        VStack(alignment: .leading, spacing: HT.Space.s2) {
            HStack(alignment: .firstTextBaseline, spacing: HT.Space.s3) {
                Text("Welcome to Parleur")
                    .htFont(.largeTitle)
                    .foregroundStyle(HT.Colors.fg)
                Spacer(minLength: 0)
                if allReady {
                    HTCapsule(text: String(localized: "All set"), tone: .ok)
                } else {
                    HTCapsule(text: String(localized: "Setup needed"), tone: .warn)
                }
            }
            Text("Read and write any language on macOS — rewrite what you type, render what you read.")
                .htFont(.body)
                .foregroundStyle(HT.Colors.fg2)
                .lineSpacing(HT.Typography.body.lineSpacing)
                .frame(maxWidth: 640, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Status grid

    private var grid: some View {
        // Two-column adaptive grid — drops to one column when window is narrow.
        let columns = [
            GridItem(.adaptive(minimum: 320, maximum: 480), spacing: HT.Space.s4)
        ]
        return LazyVGrid(columns: columns, spacing: HT.Space.s4) {
            accessibilityCard
            writeCard
            hoverCard
        }
    }

    // MARK: - Cards

    private var accessibilityCard: some View {
        StatusCard(
            ready: accessibility.isTrusted,
            icon: "lock.shield",
            tint: .violet,
            title: "Accessibility",
            value: accessibility.isTrusted
                ? String(localized: "Granted")
                : String(localized: "Permission needed"),
            description: "Required to read selected text and synthesize ⌘C / ⌘V across apps.",
            actionTitle: accessibility.isTrusted ? nil : String(localized: "Open System Settings"),
            action: { accessibility.promptAndOpenSettings() }
        )
    }

    private var writeCard: some View {
        StatusCard(
            ready: true,
            icon: "square.and.pencil",
            tint: .cyan,
            title: "Write mode",
            value: "⌘⇧T",
            description: "Press in any editable field — your selection gets rewritten in the target language.",
            actionTitle: nil,
            action: nil
        )
    }

    private var hoverCard: some View {
        StatusCard(
            ready: settings.hoverEnabled,
            icon: "hand.point.up.left",
            tint: .warm,
            title: "Hover mode",
            value: settings.hoverEnabled
                ? String(localized: "Hold ⌃⌥ to read")
                : String(localized: "Disabled"),
            description: "Point at any paragraph to see it in \(LanguageCatalog.displayName(for: settings.readTargetTag)) — original text untouched.",
            actionTitle: settings.hoverEnabled
                ? String(localized: "Configure")
                : String(localized: "Enable hover"),
            action: {
                if !settings.hoverEnabled { settings.hoverEnabled = true }
                AppDelegate.shared?.showMainWindow(tab: .general)
            }
        )
    }

}

/// Single dashboard card. Shows readiness state, big icon, headline value,
/// supporting description, and an optional inline action.
private struct StatusCard: View {
    let ready: Bool
    let icon: String
    var tint: HT.Tint = .blue
    let title: LocalizedStringKey
    let value: String
    let description: LocalizedStringKey
    let actionTitle: String?
    let action: (() -> Void)?

    var body: some View {
        HTCard(padding: HT.Space.s4, radius: HT.Radius.r5) {
            VStack(alignment: .leading, spacing: HT.Space.s3) {
                HStack(alignment: .top, spacing: HT.Space.s3) {
                    iconBlock
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(title)
                                .htFont(.title3)
                                .foregroundStyle(HT.Colors.fg)
                            statusDot
                        }
                        Text(value)
                            .htFont(.body)
                            .foregroundStyle(HT.Colors.fg2)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 0)
                }
                Text(description)
                    .htFont(.callout)
                    .foregroundStyle(HT.Colors.fg3)
                    .lineSpacing(HT.Typography.callout.lineSpacing)
                    .fixedSize(horizontal: false, vertical: true)
                if let actionTitle, let action {
                    HTButton.normal(LocalizedStringKey(actionTitle), size: .small, action: action)
                        .padding(.top, 2)
                }
            }
        }
    }

    private var iconBlock: some View {
        ZStack {
            RoundedRectangle(cornerRadius: HT.Radius.r3)
                .fill(ready ? tint.soft : HT.Colors.warnSoft)
                .frame(width: 44, height: 44)
            Image(systemName: icon)
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(ready ? tint.color : HT.Colors.warn)
        }
    }

    private var statusDot: some View {
        Circle()
            .fill(ready ? HT.Colors.ok : HT.Colors.warn)
            .frame(width: 7, height: 7)
            .shadow(color: (ready ? HT.Colors.ok : HT.Colors.warn).opacity(0.6),
                    radius: 4, y: 0)
    }
}
