import Foundation

// CONTEXT: Official rule packs are loaded from JSON files bundled at
// `Parleur.app/Contents/Resources/packs/{lang}.json` (source:
// `Parleur/Resources/packs/`). Adding a trigger entry = editing one JSON.
//
// AI-INVARIANT: keep entry IDs stable. Renaming silently breaks eval
// reproducibility.

enum TriggerPacks {

    /// Bundle version. Pack files each carry their own version field;
    /// this constant should equal the max across them.
    static let version = 1

    /// All packs loaded once at app launch from the JSON bundle. The
    /// computed property is private so callers go through `pack(for:)`
    /// — keeps the lookup contract narrow.
    private static let loadedPacks: [String: TriggerPack] = loadAll()

    static func pack(for targetTag: String) -> TriggerPack {
        if let p = loadedPacks[targetTag] {
            return p
        }
        return TriggerPack(targetTag: targetTag, version: version, entries: [])
    }

    /// Snapshot of every loaded pack — used by future RemoteCatalog
    /// mirroring and by tests.
    static var allPacks: [TriggerPack] {
        loadedPacks.values
            .sorted { $0.targetTag < $1.targetTag }
    }

    // MARK: - Loader

    private static func loadAll() -> [String: TriggerPack] {
        var out: [String: TriggerPack] = [:]
        // The xcodegen `type: folder` entry copies the directory verbatim
        // into Resources, preserving the folder name. We match what the
        // resource entry produced — `packs` (last path component of the
        // source folder).
        guard let urls = Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: "packs") else {
            return out
        }
        let decoder = JSONDecoder()
        for url in urls {
            guard let data = try? Data(contentsOf: url),
                  let pack = try? decoder.decode(WirePack.self, from: data) else {
                continue
            }
            out[pack.target_tag] = TriggerPack(
                targetTag: pack.target_tag,
                version: pack.version,
                entries: pack.entries.map {
                    TriggerEntry(
                        id: $0.id,
                        keywords: $0.keywords,
                        body: $0.body,
                        caseSensitive: $0.case_sensitive ?? false
                    )
                }
            )
        }
        return out
    }

    // Wire-format mirrors the JSON shape (snake_case to match Go side).
    // Kept private so the public type stays `TriggerPack` from
    // TriggerMatcher.swift.
    private struct WirePack: Decodable {
        let target_tag: String
        let version: Int
        let entries: [WireEntry]
    }

    private struct WireEntry: Decodable {
        let id: String
        let keywords: [String]
        let body: String
        let case_sensitive: Bool?
    }
}
