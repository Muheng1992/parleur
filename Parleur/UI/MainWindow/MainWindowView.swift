import SwiftUI

/// Main window — NavigationSplitView with a translucent sidebar (Mac-native
/// since macOS 13) replacing the old top-of-window pill row.
///
/// Sidebar groups (`MainSection`) collapse 10 tabs into 4 logical buckets
/// so users find things by topic, not by alphabetical accident.
///
/// ## Selection binding
///
/// We observe `AppDelegate` directly. A closure-backed Binding doesn't
/// participate in the observation graph, so writing to it didn't cause the
/// view to re-render. Reading/writing through `@ObservedObject` ties SwiftUI
/// to `AppDelegate.selectedTab`'s `@Published` notifications, which is
/// what lets external switches (e.g. menu bar "Open Parleur…") actually
/// flip the sidebar selection.
struct MainWindowView: View {
    @ObservedObject var delegate: AppDelegate

    /// Tabs to surface in a given sidebar section.
    private func visibleTabs(in section: MainSection) -> [MainTab] {
        section.tabs
    }

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 880, minHeight: 600)
        .background(HT.heroHalo)
        .tint(HT.Colors.controlTint)
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            sidebarBrandHeader
            List(selection: Binding(
                get: { delegate.selectedTab },
                set: { newValue in
                    guard let newValue else { return }
                    delegate.selectedTab = newValue
                }
            )) {
                ForEach(MainSection.allCases) { section in
                    let tabs = visibleTabs(in: section)
                    if !tabs.isEmpty {
                        Section(LocalizedStringKey(section.title)) {
                            ForEach(tabs) { tab in
                                SidebarRow(tab: tab).tag(tab)
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
        }
        .navigationSplitViewColumnWidth(min: 240, ideal: 260, max: 320)
    }

    /// Brand block at the top of the sidebar — the icon's halo bleeds into
    /// the chrome. Subtle breathing animation reinforces the "alive" feel
    /// the landing's BrandHero established.
    private var sidebarBrandHeader: some View {
        HStack(spacing: HT.Space.s2) {
            BrandMark(size: 32, animated: true)
            Text("Parleur")
                .htFont(.title3)
                .foregroundStyle(HT.Colors.fg)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, HT.Space.s4)
        .padding(.top, HT.Space.s4)
        .padding(.bottom, HT.Space.s3)
    }

    // MARK: - Detail

    @ViewBuilder
    private var detail: some View {
        switch delegate.selectedTab {
        case .setup:      SetupTab()
        case .history:    HistoryTab()
        case .dashboard:  DashboardTab()
        case .general:    GeneralTab()
        case .presets:    PresetsTab()
        case .shortcut:   ShortcutTab()
        case .api:        APITab()
        case .vocabulary: VocabularyTab()
        }
    }
}

/// Single sidebar row — icon + title + one-line subtitle, with a hover
/// micro-animation.
private struct SidebarRow: View {
    let tab: MainTab

    @State private var hovering = false

    var body: some View {
        HStack(spacing: HT.Space.s3) {
            Image(systemName: tab.sfSymbol)
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(HT.Colors.accent)
                .frame(width: 24)
                .scaleEffect(hovering ? 1.08 : 1.0)
            VStack(alignment: .leading, spacing: 1) {
                Text(LocalizedStringKey(tab.title))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(HT.Colors.fg)
                Text(LocalizedStringKey(tab.subtitle))
                    .font(.system(size: 11))
                    .foregroundStyle(HT.Colors.fg3)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .animation(.easeOut(duration: 0.18), value: hovering)
        .onHover { hovering = $0 }
    }
}
