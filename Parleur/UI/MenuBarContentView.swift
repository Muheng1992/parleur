import SwiftUI
import AppKit

/// Menu bar popover, ported from `design-ref/project/menubar.jsx`.
///
/// Rendered by `MenuBarExtra` with `.menuBarExtraStyle(.window)` so we get a
/// custom floating card instead of the native macOS dropdown menu.
///
/// ## Localization
///
/// `MenuBarExtra` views render outside `MainWindowView`'s tree, so they do
/// NOT inherit `\.locale` from there. We read `UIPrefs.locale` and inject it
/// at this view's root. Static helpers like `nudgeRowText(snapshot:locale:)`
/// take an explicit locale so unit tests can pin English regardless of host.
struct MenuBarContentView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var hotkeyManager: HotkeyManager
    @EnvironmentObject private var accessibility: AccessibilityChecker
    @EnvironmentObject private var orchestrator: TranslateOrchestrator
    @EnvironmentObject private var history: HistoryStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            permissionSection
            divider
            titleSection
            divider
            languagesSection
            divider
            hoverSection
            divider
            actionsSection
            if !history.records.isEmpty {
                recentSection
                divider
            }
            openSection
            // Tiny bottom inset so content doesn't touch the card border.
            Color.clear.frame(height: 2)
        }
        .frame(width: 288)
        .padding(5)
        .background(HT.Colors.bgRaised)
        .overlay(
            RoundedRectangle(cornerRadius: HT.Radius.r4)
                .stroke(HT.Colors.line, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: HT.Radius.r4))
        .htShadow(.lg)
    }

    // MARK: - Sections

    @ViewBuilder
    private var permissionSection: some View {
        let label: LocalizedStringKey = accessibility.isTrusted
            ? "Accessibility granted"
            : "Accessibility required"
        HStack(spacing: 8) {
            Image(systemName: accessibility.isTrusted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(accessibility.isTrusted ? HT.Colors.ok : HT.Colors.warn)
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(HT.Colors.fg)
            Spacer()
            if !accessibility.isTrusted {
                HTButton.normal("Grant…", size: .small) {
                    accessibility.promptAndOpenSettings()
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: HT.Radius.r2)
                .fill(accessibility.isTrusted ? HT.Colors.okSoft : HT.Colors.warnSoft)
        )
        .padding(.vertical, 2)
    }

    private var titleSection: some View {
        HStack(spacing: 8) {
            Image(systemName: "text.viewfinder")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(HT.Colors.accent)
                .frame(width: 22, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: HT.Radius.r2)
                        .fill(HT.Colors.accentSoft)
                )
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "Parleur")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(HT.Colors.fg)
                Text(subtitleKey)
                    .font(.system(size: 10.5))
                    .foregroundStyle(HT.Colors.fg3)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    /// LocalizedStringKey form so `Text(...)` resolves against the catalog.
    private var subtitleKey: LocalizedStringKey {
        if orchestrator.isRunning { return "Thinking…" }
        if !accessibility.isTrusted { return "Setup needed" }
        return "Ready"
    }

    private var languagesSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionLabel("Languages")
            Row(icon: "pencil", label: "Write target", trailing: LanguageCatalog.displayName(for: settings.targetTag))
            Row(icon: "eye", label: "Read target", trailing: LanguageCatalog.displayName(for: settings.readTargetTag))
        }
    }

    private var hoverSection: some View {
        HStack(spacing: 8) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: 11))
                .foregroundStyle(HT.Colors.fg3)
                .frame(width: 14)
            Text("Hover mode")
                .font(.system(size: 12.5))
                .foregroundStyle(HT.Colors.fg)
            Spacer()
            if settings.hoverEnabled {
                HStack(spacing: 3) {
                    Text("hold")
                        .font(.system(size: 10.5))
                        .foregroundStyle(HT.Colors.fg3)
                    HTKbd(text: "⌃", size: .small)
                    HTKbd(text: "⌥", size: .small)
                }
            } else {
                Text("off")
                    .font(.system(size: 11))
                    .foregroundStyle(HT.Colors.fg3)
            }
            HTToggleSwitch(isOn: $settings.hoverEnabled, tint: .accent)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            rowButton(icon: "doc.on.clipboard", label: "Rewrite clipboard") {
                Task { await runClipboardTranslation() }
            }
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionLabel("Recent")
            ForEach(Array(history.records.prefix(3))) { rec in
                // Verbatim — translated text from the user is not a catalog key.
                HoverableRow(
                    icon: "doc.on.doc",
                    label: Text(verbatim: String(rec.targetText.prefix(40))),
                    trailing: Text(verbatim: shortLang(rec.targetTag))
                ) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(rec.targetText, forType: .string)
                }
            }
        }
    }

    private var openSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            rowButton(icon: "gearshape", label: "Open Parleur…", trailing: "⌘,") {
                Task { @MainActor in
                    guard let delegate = AppDelegate.shared else { return }
                    let hasSeen = UserDefaults.standard.bool(forKey: "hasSeenOnboarding")
                    let tab = AppDelegate.defaultTabForMenuBarOpen(
                        hasSeenOnboarding: hasSeen,
                        accessibilityTrusted: accessibility.isTrusted
                    )
                    delegate.showMainWindow(tab: tab)
                }
            }
            rowButton(icon: "sparkles", label: "Show walkthrough…") {
                Task { @MainActor in AppDelegate.shared?.showOnboardingWizard() }
            }
            rowButton(icon: "power", label: "Quit Parleur", trailing: "⌘Q") {
                NSApp.terminate(nil)
            }
        }
    }

    // MARK: - Row primitives

    /// Section header ("LANGUAGES" / "RECENT"). Takes a LocalizedStringKey so
    /// the literal at the call site auto-resolves against the catalog;
    /// `.textCase(.uppercase)` applies the visual uppercase after localization.
    /// CJK languages have no case so the modifier is a no-op for those.
    private func sectionLabel(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .textCase(.uppercase)
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(HT.Colors.fg3)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
    }

    private var divider: some View {
        Rectangle()
            .fill(HT.Colors.line)
            .frame(height: 1)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
    }

    @ViewBuilder
    private func Row(icon: String, label: LocalizedStringKey, trailing: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .foregroundStyle(HT.Colors.fg3)
                .frame(width: 14)
            Text(label)
                .font(.system(size: 12.5))
                .foregroundStyle(HT.Colors.fg)
            Spacer()
            Text(verbatim: trailing)
                .font(.system(size: 11))
                .foregroundStyle(HT.Colors.fg2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func rowButton(
        icon: String,
        label: LocalizedStringKey,
        trailing: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        HoverableRow(
            icon: icon,
            label: Text(label),
            trailing: trailing.map { Text(verbatim: $0) },
            action: action
        )
    }

    private func shortLang(_ tag: String) -> String {
        String(tag.split(separator: "-").first ?? Substring(tag))
    }

    private func runClipboardTranslation() async {
        let pasteboard = NSPasteboard.general.string(forType: .string) ?? ""
        let trimmed = pasteboard.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            await NotificationPresenter.post(
                title: "Parleur",
                body: String(localized: "No text in clipboard")
            )
            return
        }

        let targetTag = settings.targetTag
        // 剪貼簿翻譯跟 write / hover 用同一種 provider。這個選單項目不在
        // orchestrator 的 DI graph 裡，所以就地建立。
        let provider = EngineRoutingProvider()
        let errorTitle = String(localized: "Something went wrong")
        do {
            let result = try await provider.translate(
                TranslationRequest(text: trimmed, targetTag: targetTag)
            )
            let body = Self.truncate(result.translatedText, max: 300)
            await NotificationPresenter.post(title: "Parleur", body: body)
        } catch let error as TranslationError {
            await NotificationPresenter.post(title: errorTitle, body: error.userMessage)
        } catch {
            await NotificationPresenter.post(
                title: errorTitle,
                body: String(localized: "Unexpected error")
            )
        }
    }

    private static func truncate(_ s: String, max: Int) -> String {
        guard s.count > max else { return s }
        let idx = s.index(s.startIndex, offsetBy: max)
        return String(s[..<idx]) + "…"
    }
}

/// Menu row with hover state (accent background when hovered). Takes
/// pre-rendered `Text` for label/trailing so callers can choose between
/// localized literals (`Text("Recent")`) and verbatim user content
/// (`Text(verbatim: someString)`).
private struct HoverableRow: View {
    let icon: String
    let label: Text
    let trailing: Text?
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                    .foregroundStyle(isHovering ? HT.Colors.accentFg : HT.Colors.fg3)
                    .frame(width: 14)
                label
                    .font(.system(size: 12.5))
                    .foregroundStyle(isHovering ? HT.Colors.accentFg : HT.Colors.fg)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                if let trailing {
                    trailing
                        .font(.system(size: 11))
                        .foregroundStyle(isHovering ? HT.Colors.accentFg.opacity(0.8) : HT.Colors.fg3)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(isHovering ? HT.Colors.accent : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}
