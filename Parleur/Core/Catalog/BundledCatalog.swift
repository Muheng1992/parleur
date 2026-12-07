import Foundation

// CONTEXT: 本機版 —— 取代原本的 RemoteCatalog。以前的啟動流程是
// bundle baseline → disk cache → server `/catalog/*`（ETag 條件式 GET），
// 現在沒有 server 了，catalog 只來自 App bundle 內的 JSON
// （Core/Catalog/Bundled/*.json），啟動時同步載入一次。
//
// AI-INVARIANT: `CatalogAccess` 在翻譯 hot path 上同步讀取這裡的 snapshot，
// 讀取必須是單純的記憶體存取，不可觸發任何 I/O。

/// 三份 catalog 在某一時間點的不可變 snapshot。Sendable，可在任何 actor 讀取。
struct CatalogSnapshot: Sendable, Equatable {
    let prompts: PromptCatalog
    let presets: PresetCatalog
    let models: ModelCatalogV2
}

enum BundledCatalog {
    /// 從任何 actor 讀取目前的 snapshot。
    static func snapshot() -> CatalogSnapshot {
        lock.lock()
        defer { lock.unlock() }
        if let current { return current }
        let loaded = load(bundle: .main)
        current = loaded
        return loaded
    }

    /// 測試用：換成指定的 snapshot。
    static func install(_ snap: CatalogSnapshot) {
        lock.lock()
        current = snap
        lock.unlock()
    }

    static func load(bundle: Bundle) -> CatalogSnapshot {
        CatalogSnapshot(
            prompts: CatalogBundleLoader.loadPrompts(bundle: bundle),
            presets: CatalogBundleLoader.loadPresets(bundle: bundle),
            models: CatalogBundleLoader.loadModels(bundle: bundle)
        )
    }

    nonisolated(unsafe) private static let lock = NSLock()
    nonisolated(unsafe) private static var current: CatalogSnapshot?
}
