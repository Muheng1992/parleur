import Foundation
import Combine

@MainActor
final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()

    static let maxRecords = 1000
    static let debounceMs = 500

    @Published private(set) var records: [TranslationRecord] = []

    private let fileURL: URL
    private var pendingWrite: DispatchWorkItem?

    private static let isoEncoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    private static let isoDecoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            self.fileURL = Self.defaultFileURL()
            Self.mergeLegacyAccountBucketsIfNeeded(into: self.fileURL)
        }
        loadFromDisk()
    }

    // MARK: - Legacy account buckets

    /// 舊版有 Google 登入，歷史紀錄依帳號分存在 `Parleur/users/<hash>/history.json`。
    /// 本機版沒有帳號了，第一次啟動時把這些檔案合併成單一的 `Parleur/history.json`，
    /// 依時間新到舊排序、去重、套用上限。只在 `history.json` 還不存在時執行一次，
    /// 原檔保留不刪。
    private static func mergeLegacyAccountBucketsIfNeeded(into target: URL) {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: target.path) else { return }
        let usersDir = target.deletingLastPathComponent().appendingPathComponent("users", isDirectory: true)
        guard let buckets = try? fm.contentsOfDirectory(at: usersDir, includingPropertiesForKeys: nil) else { return }

        var merged: [UUID: TranslationRecord] = [:]
        for bucket in buckets {
            let file = bucket.appendingPathComponent("history.json")
            guard let data = try? Data(contentsOf: file),
                  let recs = try? isoDecoder.decode([TranslationRecord].self, from: data) else { continue }
            for r in recs { merged[r.id] = r }
        }
        guard !merged.isEmpty else { return }
        let sorted = merged.values.sorted { $0.timestamp > $1.timestamp }.prefix(maxRecords)
        guard let out = try? isoEncoder.encode(Array(sorted)) else { return }
        try? fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? out.write(to: target, options: .atomic)
    }

    // MARK: - Mutations

    func record(_ r: TranslationRecord) {
        records.insert(r, at: 0)
        if records.count > Self.maxRecords {
            records.removeLast(records.count - Self.maxRecords)
        }
        scheduleWrite()
    }

    func delete(id: UUID) {
        records.removeAll { $0.id == id }
        scheduleWrite()
    }

    func clearAll() {
        records.removeAll()
        pendingWrite?.cancel()
        pendingWrite = nil
        writeNow()
    }

    // MARK: - Queries

    func search(query: String, targetTag: String?) -> [TranslationRecord] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return records.filter { r in
            if let tag = targetTag, r.targetTag != tag { return false }
            if trimmed.isEmpty { return true }
            let q = trimmed.lowercased()
            return r.sourceText.lowercased().contains(q)
                || r.targetText.lowercased().contains(q)
        }
    }

    func counters(now: Date = Date()) -> HistoryCounters {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let successes = records.filter { $0.isSuccess }
        let failures = records.filter { !$0.isSuccess }

        var series = Array(repeating: 0, count: 14)
        for r in successes {
            let day = cal.startOfDay(for: r.timestamp)
            guard let delta = cal.dateComponents([.day], from: day, to: today).day else { continue }
            if delta >= 0 && delta < 14 {
                let index = 13 - delta
                series[index] += 1
            }
        }

        let todayCount = successes.filter { cal.isDate($0.timestamp, inSameDayAs: now) }.count

        let avg: Double
        if successes.isEmpty {
            avg = 0
        } else {
            let total = successes.reduce(0) { $0 + $1.durationMs }
            avg = Double(total) / Double(successes.count)
        }

        let lastFailure = failures.first

        // Hover telemetry slice — same record stream, filtered by mode.
        let hoverSuccesses = successes.filter { $0.isHover }
        let hoverToday = hoverSuccesses.filter { cal.isDate($0.timestamp, inSameDayAs: now) }.count
        let hoverAvg: Double
        if hoverSuccesses.isEmpty {
            hoverAvg = 0
        } else {
            let total = hoverSuccesses.reduce(0) { $0 + $1.durationMs }
            hoverAvg = Double(total) / Double(hoverSuccesses.count)
        }

        return HistoryCounters(
            totalSuccess: successes.count,
            totalFailures: failures.count,
            todaySuccess: todayCount,
            avgDurationMs: avg,
            dailySeries: series,
            lastErrorMessage: lastFailure?.errorMessage,
            lastErrorAt: lastFailure?.timestamp,
            hoverTodayCount: hoverToday,
            hoverAvgDurationMs: hoverAvg
        )
    }

    // MARK: - Testing hooks

    // WHY: Tests need to await the debounced write deterministically.
    internal func flushPendingWriteForTesting() {
        pendingWrite?.cancel()
        pendingWrite = nil
        writeNow()
    }

    // MARK: - Persistence

    private func scheduleWrite() {
        pendingWrite?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.writeNow()
            }
        }
        pendingWrite = item
        DispatchQueue.main.asyncAfter(
            deadline: .now() + .milliseconds(Self.debounceMs),
            execute: item
        )
    }

    private func writeNow() {
        // Don't materialise an empty file just because we cleared records
        // for an account swap — anonymous bucket should stay empty when
        // there's nothing to write.
        if records.isEmpty && !FileManager.default.fileExists(atPath: fileURL.path) {
            return
        }
        let dir = fileURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            // SECURITY: Lock the containing directory to owner-only (0o700) so
            // history.json cannot be enumerated or read by other local users,
            // and to close a TOCTOU window where a racing process could read
            // the file between creation and the 0o600 chmod below.
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o700],
                ofItemAtPath: dir.path
            )
            let data = try Self.isoEncoder.encode(records)
            let tmpURL = dir.appendingPathComponent(fileURL.lastPathComponent + ".tmp")
            try data.write(to: tmpURL, options: .atomic)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: tmpURL.path
            )

            if FileManager.default.fileExists(atPath: fileURL.path) {
                _ = try FileManager.default.replaceItemAt(fileURL, withItemAt: tmpURL)
            } else {
                try FileManager.default.moveItem(at: tmpURL, to: fileURL)
            }
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: fileURL.path
            )
        } catch {
            // WHY: A single failed write must not crash the app or lose in-memory
            // records — they'll be retried on the next mutation.
        }
    }

    private func loadFromDisk() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        guard let data = try? Data(contentsOf: fileURL) else { return }
        if data.isEmpty {
            records = []
            return
        }
        do {
            records = try Self.isoDecoder.decode([TranslationRecord].self, from: data)
        } catch {
            renameCorruptedFile()
            records = []
        }
    }

    private func renameCorruptedFile() {
        let epoch = Int(Date().timeIntervalSince1970)
        let dir = fileURL.deletingLastPathComponent()
        let target = dir.appendingPathComponent("history.corrupted.json.\(epoch)")
        try? FileManager.default.moveItem(at: fileURL, to: target)
    }

    /// `~/Library/Application Support/Parleur/history.json`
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
            .appendingPathComponent("history.json")
    }
}
