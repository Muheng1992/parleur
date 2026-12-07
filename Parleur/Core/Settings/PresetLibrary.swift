import Foundation
import Combine

/// User-authored conversation preset. Stored on disk via UserDefaults JSON.
///
/// `id` is generated at create-time and never reused (so deleted presets
/// don't collide with new ones in `lastUsedAt`). `name` is the menu /
/// manager-tab label; `instruction` is the blob written into
/// `AppSettings.conversationSetting` when the preset is selected.
struct CustomPreset: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var instruction: String
    let createdAt: Date
}

/// Single source of truth for the conversation-setting preset list.
///
/// ## Why this exists separately from `ConversationPreset`
///
/// `ConversationPreset` is a hard-coded enum of 12 built-in starters. This
/// store layers user state on top: custom presets the user authored, a
/// hidden-list for built-ins they want to suppress, and a usage timestamp
/// keyed by stable string id so the Quick Switcher menu can surface the
/// most-recently-used 3 entries.
///
/// ## ID convention
///
/// Built-in:  `"builtin:<rawValue>"` (e.g. `"builtin:manager"`)
/// Custom:    `"custom:<uuid>"`
///
/// We use string ids so `lastUsedAt` is a flat `[String: Date]` map that
/// JSON-encodes cleanly via `UserDefaults`.
@MainActor
final class PresetLibrary: ObservableObject {
    static let shared = PresetLibrary()

    /// Hard cap so the JSON blob in UserDefaults stays bounded if the user
    /// gets carried away. New entries past the cap drop the oldest by
    /// `createdAt`. 50 is well past any realistic personal use.
    static let maxCustomPresets = 50

    @Published private(set) var customPresets: [CustomPreset] = []
    @Published private(set) var hiddenBuiltIns: Set<String> = []   // ConversationPreset rawValue
    @Published private(set) var lastUsedAt: [String: Date] = [:]   // string id → date

    private let defaults: UserDefaults

    private static let customPresetsKey = "presetLibrary.customPresets"
    private static let hiddenBuiltInsKey = "presetLibrary.hiddenBuiltIns"
    private static let lastUsedAtKey    = "presetLibrary.lastUsedAt"

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    /// `defaults` parameter is for tests — production always uses standard.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        loadFromDefaults()
    }

    // MARK: - ID conventions

    static func builtinID(_ p: ConversationPreset) -> String { "builtin:\(p.rawValue)" }
    static func customID(_ id: UUID) -> String { "custom:\(id.uuidString)" }

    /// Returns the built-in preset for a stored id, ignoring whether it's
    /// currently hidden (callers that care about visibility filter via
    /// `visibleBuiltIns` themselves).
    static func builtin(forID id: String) -> ConversationPreset? {
        let prefix = "builtin:"
        guard id.hasPrefix(prefix) else { return nil }
        return ConversationPreset(rawValue: String(id.dropFirst(prefix.count)))
    }

    func custom(forID id: String) -> CustomPreset? {
        let prefix = "custom:"
        guard id.hasPrefix(prefix),
              let uuid = UUID(uuidString: String(id.dropFirst(prefix.count)))
        else { return nil }
        return customPresets.first { $0.id == uuid }
    }

    // MARK: - Lookups

    func displayName(forID id: String) -> String? {
        if let b = Self.builtin(forID: id) { return b.displayLabel }
        if let c = custom(forID: id) { return c.name }
        return nil
    }

    func instruction(forID id: String) -> String? {
        if let b = Self.builtin(forID: id) { return b.instruction }
        if let c = custom(forID: id) { return c.instruction }
        return nil
    }

    /// Returns the first preset id whose instruction text matches `text`
    /// (whitespace-trimmed). Searches custom first so a user-authored
    /// preset with the same body as a built-in still surfaces by its name.
    /// Returns nil for empty text or when nothing matches (= the user
    /// typed something custom directly into the editor).
    func matchID(forInstruction text: String) -> String? {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return nil }
        for c in customPresets {
            if c.instruction.trimmingCharacters(in: .whitespacesAndNewlines) == normalized {
                return Self.customID(c.id)
            }
        }
        for b in ConversationPreset.allCases where !hiddenBuiltIns.contains(b.rawValue) {
            if b.instruction.trimmingCharacters(in: .whitespacesAndNewlines) == normalized {
                return Self.builtinID(b)
            }
        }
        return nil
    }

    /// Label for menu trigger / status badges. "None" when no setting,
    /// preset display name when matched, "Custom" otherwise.
    func activeLabel(forInstruction text: String) -> String {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "None"
        }
        if let id = matchID(forInstruction: text), let name = displayName(forID: id) {
            return name
        }
        return "Custom"
    }

    /// Built-ins not currently hidden, in declaration order.
    var visibleBuiltIns: [ConversationPreset] {
        ConversationPreset.allCases.filter { !hiddenBuiltIns.contains($0.rawValue) }
    }

    /// Top N most-recently-used preset ids, filtered to ids that still
    /// resolve (custom not deleted, built-in not hidden). Default 3 to
    /// match the Quick Switcher menu's Recent section.
    func recentTopIDs(limit: Int = 3) -> [String] {
        lastUsedAt
            .filter { canResolve(id: $0.key) }
            .sorted { $0.value > $1.value }
            .prefix(limit)
            .map(\.key)
    }

    private func canResolve(id: String) -> Bool {
        if let b = Self.builtin(forID: id) { return !hiddenBuiltIns.contains(b.rawValue) }
        return custom(forID: id) != nil
    }

    // MARK: - Mutations

    func recordUsage(forID id: String) {
        // Only stamp if the id resolves — guards against persisting stale
        // ids that point at deleted custom presets.
        guard canResolve(id: id) else { return }
        lastUsedAt[id] = Date()
        save()
    }

    @discardableResult
    func addCustom(name: String, instruction: String) -> CustomPreset {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmedName.isEmpty ? "Untitled preset" : trimmedName
        var list = customPresets
        let preset = CustomPreset(
            id: UUID(),
            name: resolvedName,
            instruction: instruction,
            createdAt: Date()
        )
        list.append(preset)
        if list.count > Self.maxCustomPresets {
            list.sort { $0.createdAt > $1.createdAt }
            list = Array(list.prefix(Self.maxCustomPresets))
        }
        customPresets = list
        save()
        return preset
    }

    func updateCustom(id: UUID, name: String, instruction: String) {
        guard let idx = customPresets.firstIndex(where: { $0.id == id }) else { return }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // Don't let a rename to "" silently erase the label — keep the
        // previous name in that case.
        let resolvedName = trimmedName.isEmpty ? customPresets[idx].name : trimmedName
        customPresets[idx].name = resolvedName
        customPresets[idx].instruction = instruction
        save()
    }

    func deleteCustom(id: UUID) {
        customPresets.removeAll { $0.id == id }
        lastUsedAt.removeValue(forKey: Self.customID(id))
        save()
    }

    func hideBuiltIn(_ p: ConversationPreset) {
        hiddenBuiltIns.insert(p.rawValue)
        save()
    }

    func restoreBuiltIn(_ p: ConversationPreset) {
        hiddenBuiltIns.remove(p.rawValue)
        save()
    }

    func restoreAllBuiltIns() {
        guard !hiddenBuiltIns.isEmpty else { return }
        hiddenBuiltIns.removeAll()
        save()
    }

    // MARK: - Persistence

    private func loadFromDefaults() {
        if let data = defaults.data(forKey: Self.customPresetsKey),
           let presets = try? Self.decoder.decode([CustomPreset].self, from: data) {
            customPresets = presets
        }
        if let data = defaults.data(forKey: Self.hiddenBuiltInsKey),
           let arr = try? Self.decoder.decode([String].self, from: data) {
            // Drop ids that no longer correspond to a real built-in (would
            // happen if we ever rename / remove a case in ConversationPreset).
            let valid = ConversationPreset.allCases.map(\.rawValue)
            hiddenBuiltIns = Set(arr.filter { valid.contains($0) })
        }
        if let data = defaults.data(forKey: Self.lastUsedAtKey),
           let map = try? Self.decoder.decode([String: Date].self, from: data) {
            lastUsedAt = map
        }
    }

    private func save() {
        if let data = try? Self.encoder.encode(customPresets) {
            defaults.set(data, forKey: Self.customPresetsKey)
        }
        if let data = try? Self.encoder.encode(Array(hiddenBuiltIns).sorted()) {
            defaults.set(data, forKey: Self.hiddenBuiltInsKey)
        }
        if let data = try? Self.encoder.encode(lastUsedAt) {
            defaults.set(data, forKey: Self.lastUsedAtKey)
        }
    }
}
