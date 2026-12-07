import Foundation

// WHY: rawValue strings are persisted via @AppStorage("lastMainTab"); renaming
// a case silently invalidates every user's saved tab selection. The
// MainTabTests pins the rawValue strings to guard against that.
enum MainTab: String, CaseIterable, Identifiable {
    case setup
    case history
    case dashboard
    case general
    case presets
    case shortcut
    /// BYOK：翻譯引擎與 API key。
    case api
    /// Custom trigger / vocabulary management. Lets the user add their
    /// own (keyword → rule) entries on top of the official packs and
    /// toggle individual official entries on/off per language.
    case vocabulary

    var id: String { rawValue }

    var title: String {
        switch self {
        case .setup: return "Setup"
        case .history: return "History"
        case .dashboard: return "Dashboard"
        case .general: return "General"
        case .presets: return "Presets"
        case .shortcut: return "Shortcut"
        case .api: return "API"
        case .vocabulary: return "Vocabulary"
        }
    }

    var sfSymbol: String {
        switch self {
        case .setup: return "checklist"
        case .history: return "clock.arrow.circlepath"
        case .dashboard: return "chart.bar.xaxis"
        case .general: return "gearshape"
        case .presets: return "person.2.wave.2"
        case .shortcut: return "keyboard"
        case .api: return "key"
        case .vocabulary: return "character.book.closed"
        }
    }

    /// One-line subtitle shown under the title in the sidebar.
    /// Aim for ~3-5 words — long enough to clarify, short enough to scan.
    var subtitle: String {
        switch self {
        case .setup:      return "First-run checklist"
        case .history:    return "Recent activity"
        case .dashboard:  return "Usage & metrics"
        case .general:    return "Languages & modes"
        case .presets:    return "Tone & register"
        case .shortcut:   return "Hotkeys"
        case .api:        return "Engine & API key"
        case .vocabulary: return "Custom keywords"
        }
    }
}

/// Sidebar groups — top-level structure shown in NavigationSplitView.
/// Order here is the visual order in the sidebar.
enum MainSection: String, CaseIterable, Identifiable {
    case getStarted
    case languages
    case activity

    var id: String { rawValue }

    var title: String {
        switch self {
        case .getStarted: return "Get started"
        case .languages:  return "Languages"
        case .activity:   return "Activity"
        }
    }

    var tabs: [MainTab] {
        switch self {
        case .getStarted: return [.setup, .api]
        case .languages:  return [.general, .shortcut, .presets, .vocabulary]
        case .activity:   return [.history, .dashboard]
        }
    }
}
