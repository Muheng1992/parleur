import Foundation
import Combine

// CONTEXT: Per-user trigger entries. Layered ON TOP of the official packs
// shipped in the app bundle (`Parleur.app/Contents/Resources/packs/`).
// Stored locally at `~/Library/Application Support/Parleur/custom-triggers.json`
// — no cloud sync yet (Phase 4 if we ever build it; privacy-sensitive
// because vocabulary leaks what kind of writing the user does).
//
// Disabled-official-IDs is a parallel set: the user can toggle individual
// official entries off without deleting them. Stored alongside the custom
// entries.

/// One user-authored trigger entry. Mirrors `TriggerEntry` shape but
/// adds a UUID + display name so the management UI can reorder / list.
struct CustomTrigger: Codable, Identifiable, Equatable, Hashable {
    let id: UUID
    var name: String        // user-facing label, e.g. "Company brand names"
    var targetTag: String   // BCP 47 tag — "zh-Hant" / "ja" / "ko" / "en-US" etc.
    var keywords: [String]
    var body: String        // rule text injected when any keyword fires
    var enabled: Bool
    let createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        targetTag: String,
        keywords: [String],
        body: String,
        enabled: Bool = true,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.targetTag = targetTag
        self.keywords = keywords
        self.body = body
        self.enabled = enabled
        self.createdAt = createdAt
    }

    /// Convert to the shape `TriggerMatcher.match(...)` expects.
    func asTriggerEntry() -> TriggerEntry {
        TriggerEntry(
            id: "custom:\(id.uuidString)",
            keywords: keywords,
            body: body,
            caseSensitive: false
        )
    }
}

/// Sendable snapshot for off-main consumers running on background
/// actors. Updated wholesale by @MainActor mutations under a lock,
/// read via `CustomTriggerStore.snapshot()` from any thread.
struct CustomTriggerSnapshot: Sendable {
    let customs: [CustomTrigger]
    let disabledOfficial: Set<String>

    static let empty = CustomTriggerSnapshot(customs: [], disabledOfficial: [])

    /// Returns merged official + user entries for a target tag, ready for
    /// the matcher. Pure function — no I/O.
    func enabledEntries(forTarget targetTag: String) -> [TriggerEntry] {
        let official = TriggerPacks.pack(for: targetTag)
            .entries
            .filter { !disabledOfficial.contains($0.id) }
        let user = customs
            .filter { $0.enabled && $0.targetTag == targetTag }
            .map { $0.asTriggerEntry() }
        return official + user
    }
}

/// Disk-backed CRUD for user triggers + disabled-official-ID set.
/// Single source of truth: `~/Library/Application Support/Parleur/custom-triggers.json`.
@MainActor
final class CustomTriggerStore: ObservableObject {
    static let shared = CustomTriggerStore()

    @Published private(set) var customs: [CustomTrigger] = []
    @Published private(set) var disabledOfficial: Set<String> = []

    /// Off-main read path. Mutations on @MainActor replace this wholesale
    /// under a lock so background actors can call `snapshot()`
    /// synchronously without hopping.
    nonisolated(unsafe) private static var sharedSnapshot = CustomTriggerSnapshot.empty
    nonisolated(unsafe) private static let snapshotLock = NSLock()

    nonisolated static func snapshot() -> CustomTriggerSnapshot {
        snapshotLock.lock()
        defer { snapshotLock.unlock() }
        return sharedSnapshot
    }

    private let fileURL: URL
    private var pendingWrite: DispatchWorkItem?
    private static let debounceMs = 250

    private static let isoEncoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    private static let isoDecoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultFileURL()
        loadFromDisk()
        publishSnapshot()
    }

    /// Push the current in-memory state into the lock-guarded snapshot
    /// that off-main readers consume. Called after every mutation.
    private func publishSnapshot() {
        let snap = CustomTriggerSnapshot(
            customs: customs,
            disabledOfficial: disabledOfficial
        )
        Self.snapshotLock.lock()
        Self.sharedSnapshot = snap
        Self.snapshotLock.unlock()
    }

    // MARK: - Public CRUD

    @discardableResult
    func add(name: String, targetTag: String, keywords: [String], body: String) -> CustomTrigger {
        let trimmedKeywords = keywords
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let entry = CustomTrigger(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            targetTag: targetTag,
            keywords: trimmedKeywords,
            body: body
        )
        customs.append(entry)
        publishSnapshot()
        scheduleWrite()
        return entry
    }

    func update(id: UUID, name: String, keywords: [String], body: String, enabled: Bool) {
        guard let idx = customs.firstIndex(where: { $0.id == id }) else { return }
        customs[idx].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        customs[idx].keywords = keywords
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        customs[idx].body = body
        customs[idx].enabled = enabled
        publishSnapshot()
        scheduleWrite()
    }

    func delete(id: UUID) {
        customs.removeAll { $0.id == id }
        publishSnapshot()
        scheduleWrite()
    }

    func toggleOfficial(_ entryID: String) {
        if disabledOfficial.contains(entryID) {
            disabledOfficial.remove(entryID)
        } else {
            disabledOfficial.insert(entryID)
        }
        publishSnapshot()
        scheduleWrite()
    }

    // MARK: - Queries

    /// Returns the user's custom + still-enabled state of official entries
    /// for `targetTag`, packaged as TriggerEntry list ready to feed the
    /// matcher. Custom entries come AFTER official so they don't suppress
    /// official rules — both fire if both keywords match.
    func enabledEntries(forTarget targetTag: String) -> [TriggerEntry] {
        let official = TriggerPacks.pack(for: targetTag)
            .entries
            .filter { !disabledOfficial.contains($0.id) }
        let user = customs
            .filter { $0.enabled && $0.targetTag == targetTag }
            .map { $0.asTriggerEntry() }
        return official + user
    }

    // MARK: - Persistence

    private func scheduleWrite() {
        pendingWrite?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.writeNow() }
        }
        pendingWrite = item
        DispatchQueue.main.asyncAfter(
            deadline: .now() + .milliseconds(Self.debounceMs),
            execute: item
        )
    }

    /// Test seam — flushes any debounced write synchronously.
    internal func flushPendingWriteForTesting() {
        pendingWrite?.cancel()
        pendingWrite = nil
        writeNow()
    }

    private func writeNow() {
        let dir = fileURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o700],
                ofItemAtPath: dir.path
            )
            let snapshot = OnDiskShape(
                customs: customs,
                disabledOfficial: Array(disabledOfficial).sorted()
            )
            let data = try Self.isoEncoder.encode(snapshot)
            try data.write(to: fileURL, options: .atomic)
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: fileURL.path
            )
        } catch {
            // Single-write failures don't crash; in-memory state is still
            // valid and the next mutation retries.
        }
    }

    private func loadFromDisk() {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL) else {
            return
        }
        if data.isEmpty { return }
        guard let decoded = try? Self.isoDecoder.decode(OnDiskShape.self, from: data) else {
            return
        }
        customs = decoded.customs
        disabledOfficial = Set(decoded.disabledOfficial)
    }

    private struct OnDiskShape: Codable {
        let customs: [CustomTrigger]
        let disabledOfficial: [String]
    }

    private static func defaultFileURL() -> URL {
        let fm = FileManager.default
        let base: URL
        do {
            base = try fm.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
        } catch {
            base = fm.temporaryDirectory
        }
        return base
            .appendingPathComponent("Parleur", isDirectory: true)
            .appendingPathComponent("custom-triggers.json")
    }
}
