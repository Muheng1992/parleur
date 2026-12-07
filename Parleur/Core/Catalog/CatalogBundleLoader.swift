import Foundation

// CONTEXT: Wave 2 — adapter that loads `prompts-v*.json`, `presets-v*.json`,
// and `models-v*.json` from the app bundle. The bundle baseline is the
// hard zero — first-launch with no network MUST produce usable prompts
// from here. See wave2-architecture.md §4.4.
//
// Versioning convention: filenames carry a `-v<N>` suffix; this loader
// picks the highest N it finds. New release ships `prompts-v2.json`
// alongside `prompts-v1.json` until we're sure the v1 was good enough to
// remove (parallel to how server publishes a higher version number).
enum CatalogBundleLoader {
    /// Hard-coded baseline names — generators emit these specific files.
    /// Adding a new version means adding a file alongside the existing one;
    /// the loader picks the highest-versioned that decodes successfully.
    private static let promptsPrefix = "prompts-v"
    private static let presetsPrefix = "presets-v"
    private static let modelsPrefix  = "models-v"
    private static let suffix = ".json"

    static func loadPrompts(bundle: Bundle = .main) -> PromptCatalog {
        load(prefix: promptsPrefix, bundle: bundle, fallback: PromptCatalog.empty)
    }

    static func loadPresets(bundle: Bundle = .main) -> PresetCatalog {
        load(prefix: presetsPrefix, bundle: bundle, fallback: PresetCatalog.empty)
    }

    static func loadModels(bundle: Bundle = .main) -> ModelCatalogV2 {
        load(prefix: modelsPrefix, bundle: bundle, fallback: ModelCatalogV2.empty)
    }

    // MARK: - Generic decode

    private static func load<T: Decodable>(
        prefix: String,
        bundle: Bundle,
        fallback: T
    ) -> T {
        // Walk the bundle's resource directory looking for any file matching
        // `<prefix><N>.json`. We don't enumerate via FileManager because
        // bundles flatten resources at copy time; `Bundle.urls(forResources)`
        // is the supported API. The `Bundled/` subdir is shipped as an
        // Xcode "folder reference" so its contents land at
        // `Parleur.app/Contents/Resources/Bundled/...`.
        let urls: [URL]
        if let inSubdir = bundle.urls(
            forResourcesWithExtension: "json",
            subdirectory: "Bundled"
        ) {
            urls = inSubdir
        } else if let topLevel = bundle.urls(
            forResourcesWithExtension: "json",
            subdirectory: nil
        ) {
            // CONTEXT: test bundle path — XCTest can flatten resources
            // depending on how the test runner copies them.
            urls = topLevel
        } else {
            return fallback
        }

        // Pick the highest version that decodes cleanly.
        var bestVersion: Int = -1
        var best: T = fallback
        let decoder = makeDecoder()
        for url in urls {
            let name = url.deletingPathExtension().lastPathComponent
            guard name.hasPrefix(prefix) else { continue }
            let versionPart = String(name.dropFirst(prefix.count))
            guard let v = Int(versionPart), v > bestVersion else { continue }
            guard let data = try? Data(contentsOf: url) else { continue }
            guard let decoded = try? decoder.decode(T.self, from: data) else {
                // CONTEXT: a malformed bundle JSON would normally be a
                // build-time bug — but we don't crash the app on it; we
                // simply skip and keep the previous best (or the empty
                // fallback). BundleConsistencyTests catches drift early.
                continue
            }
            bestVersion = v
            best = decoded
        }
        return best
    }

    static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
