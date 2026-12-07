import XCTest
@testable import Parleur

@MainActor
final class HistoryStoreTests: XCTestCase {
    private var tempURL: URL!

    override func setUp() {
        super.setUp()
        tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("hover-history-\(UUID().uuidString).json")
    }

    override func tearDown() {
        if let u = tempURL {
            try? FileManager.default.removeItem(at: u)
            // Cleanup possible corrupted sibling files.
            let dir = u.deletingLastPathComponent()
            if let contents = try? FileManager.default.contentsOfDirectory(atPath: dir.path) {
                for name in contents where name.hasPrefix("history.corrupted.json.") {
                    try? FileManager.default.removeItem(atPath: dir.appendingPathComponent(name).path)
                }
            }
        }
        tempURL = nil
        super.tearDown()
    }

    private func makeStore() -> HistoryStore {
        HistoryStore(fileURL: tempURL)
    }

    private func makeRecord(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        sourceText: String = "hello",
        targetText: String = "你好",
        targetTag: String = "zh-Hant",
        durationMs: Int = 100,
        errorMessage: String? = nil
    ) -> TranslationRecord {
        TranslationRecord(
            id: id,
            timestamp: timestamp,
            sourceText: sourceText,
            targetText: targetText,
            targetTag: targetTag,
            model: "claude-haiku-4-5-20251001",
            provider: "anthropic",
            durationMs: durationMs,
            sourceApp: nil,
            errorMessage: errorMessage
        )
    }

    // MARK: - Mutation / Cap

    func testRecordInsertsAtFrontAndPublishes() {
        let store = makeStore()
        let a = makeRecord(sourceText: "a")
        let b = makeRecord(sourceText: "b")
        store.record(a)
        store.record(b)
        XCTAssertEqual(store.records.count, 2)
        XCTAssertEqual(store.records[0].sourceText, "b")
        XCTAssertEqual(store.records[1].sourceText, "a")
    }

    func testRecordEnforcesCapDroppingOldest() {
        let store = makeStore()
        let oldest = makeRecord(sourceText: "OLDEST")
        store.record(oldest)
        for i in 0..<HistoryStore.maxRecords {
            store.record(makeRecord(sourceText: "r\(i)"))
        }
        XCTAssertEqual(store.records.count, HistoryStore.maxRecords)
        XCTAssertFalse(store.records.contains(where: { $0.sourceText == "OLDEST" }))
        XCTAssertEqual(store.records.first?.sourceText, "r\(HistoryStore.maxRecords - 1)")
    }

    func testDeleteRemovesById() {
        let store = makeStore()
        let a = makeRecord(sourceText: "a")
        let b = makeRecord(sourceText: "b")
        store.record(a)
        store.record(b)
        store.delete(id: a.id)
        XCTAssertEqual(store.records.count, 1)
        XCTAssertEqual(store.records.first?.id, b.id)
    }

    func testClearAllEmptiesMemoryAndFile() throws {
        let store = makeStore()
        store.record(makeRecord(sourceText: "a"))
        store.flushPendingWriteForTesting()
        store.clearAll()
        XCTAssertTrue(store.records.isEmpty)
        // clearAll writes synchronously.
        let data = try Data(contentsOf: tempURL)
        let decoded = try JSONDecoder().decode([TranslationRecord].self, from: data)
        XCTAssertTrue(decoded.isEmpty)
    }

    // MARK: - Search

    func testSearchByQueryCaseInsensitive() {
        let store = makeStore()
        store.record(makeRecord(sourceText: "Hello There", targetText: "嗨"))
        store.record(makeRecord(sourceText: "good bye", targetText: "再見"))
        let hits = store.search(query: "hello", targetTag: nil)
        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits.first?.sourceText, "Hello There")
    }

    func testSearchByTargetTagFilter() {
        let store = makeStore()
        store.record(makeRecord(sourceText: "a", targetTag: "zh-Hant"))
        store.record(makeRecord(sourceText: "b", targetTag: "ja"))
        let hits = store.search(query: "", targetTag: "ja")
        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits.first?.sourceText, "b")
    }

    func testSearchQueryAndTagCombined() {
        let store = makeStore()
        store.record(makeRecord(sourceText: "hello world", targetTag: "zh-Hant"))
        store.record(makeRecord(sourceText: "hello there", targetTag: "ja"))
        store.record(makeRecord(sourceText: "goodbye", targetTag: "zh-Hant"))
        let hits = store.search(query: "hello", targetTag: "zh-Hant")
        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits.first?.sourceText, "hello world")
    }

    // MARK: - Counters

    func testCountersSplitSuccessAndFailureByErrorMessage() {
        let store = makeStore()
        store.record(makeRecord(sourceText: "s1"))
        store.record(makeRecord(sourceText: "s2"))
        store.record(makeRecord(sourceText: "s3"))
        store.record(makeRecord(sourceText: "f1", errorMessage: "x"))
        store.record(makeRecord(sourceText: "f2", errorMessage: "y"))
        let c = store.counters()
        XCTAssertEqual(c.totalSuccess, 3)
        XCTAssertEqual(c.totalFailures, 2)
    }

    func testCountersDailySeriesBucketsByStartOfDay() {
        let store = makeStore()
        let cal = Calendar.current
        let now = cal.startOfDay(for: Date()).addingTimeInterval(12 * 3600)
        // Today + day 13 ago, each one success. Plus one 20-day-old (outside window).
        let today = now
        let thirteenDaysAgo = cal.date(byAdding: .day, value: -13, to: now)!
        let twentyDaysAgo = cal.date(byAdding: .day, value: -20, to: now)!
        store.record(makeRecord(timestamp: today, sourceText: "today-1"))
        store.record(makeRecord(timestamp: today, sourceText: "today-2"))
        store.record(makeRecord(timestamp: thirteenDaysAgo, sourceText: "old"))
        store.record(makeRecord(timestamp: twentyDaysAgo, sourceText: "ancient"))

        let c = store.counters(now: now)
        XCTAssertEqual(c.dailySeries.count, 14)
        XCTAssertEqual(c.dailySeries[13], 2, "today bucket")
        XCTAssertEqual(c.dailySeries[0], 1, "13 days ago bucket")
        // Ancient should not appear in any bucket.
        let sum = c.dailySeries.reduce(0, +)
        XCTAssertEqual(sum, 3)
    }

    func testCountersAvgDurationExcludesFailures() {
        let store = makeStore()
        store.record(makeRecord(sourceText: "s1", durationMs: 100))
        store.record(makeRecord(sourceText: "s2", durationMs: 300))
        store.record(makeRecord(sourceText: "f1", durationMs: 9999, errorMessage: "nope"))
        let c = store.counters()
        XCTAssertEqual(c.avgDurationMs, 200.0, accuracy: 0.001)
    }

    // MARK: - Persistence / corruption / atomic

    func testLoadCorruptedFileRenamesAndStartsFresh() throws {
        let dir = tempURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try "not valid json".data(using: .utf8)!.write(to: tempURL)

        let store = makeStore()
        XCTAssertTrue(store.records.isEmpty)
        let siblings = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(siblings.contains(where: { $0.hasPrefix("history.corrupted.json.") }),
                      "Expected corrupted sibling file, found: \(siblings)")
    }

    func testAtomicWriteUsesTmpThenRename() throws {
        let store = makeStore()
        store.record(makeRecord(sourceText: "a"))
        store.flushPendingWriteForTesting()
        let dir = tempURL.deletingLastPathComponent()
        let tmp = dir.appendingPathComponent(tempURL.lastPathComponent + ".tmp")
        XCTAssertFalse(FileManager.default.fileExists(atPath: tmp.path),
                       "tmp file must not linger after flush")
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempURL.path),
                      "target file must exist after flush")
        let attrs = try FileManager.default.attributesOfItem(atPath: tempURL.path)
        // WHY: Hard-fail if the permission key is missing. A silent `if let`
        // would let a future regression that drops setAttributes slip through.
        let perms = try XCTUnwrap(
            attrs[.posixPermissions] as? NSNumber,
            "history file missing .posixPermissions attribute"
        )
        XCTAssertEqual(perms.intValue & 0o777, 0o600, "history file must be 0o600")
    }

    // WHY: Security hardening — parent directory must be owner-only so sibling
    // users cannot enumerate history.json (and cannot win a TOCTOU race before
    // the 0o600 chmod completes on the file itself).
    func testParentDirectoryIsOwnerOnly() throws {
        // Use a nested subdir that the store will have to create itself.
        let nestedDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hover-history-parent-\(UUID().uuidString)", isDirectory: true)
        let nestedURL = nestedDir.appendingPathComponent("history.json")
        defer { try? FileManager.default.removeItem(at: nestedDir) }

        let store = HistoryStore(fileURL: nestedURL)
        store.record(makeRecord(sourceText: "a"))
        store.flushPendingWriteForTesting()

        let attrs = try FileManager.default.attributesOfItem(atPath: nestedDir.path)
        let perms = try XCTUnwrap(
            attrs[.posixPermissions] as? NSNumber,
            "history parent dir missing .posixPermissions attribute"
        )
        XCTAssertEqual(perms.intValue & 0o777, 0o700,
                       "history parent directory must be 0o700")
    }

    // WHY: clearAll() must also scrub the on-disk file, not only the in-memory
    // array, otherwise a user who asked to clear history would leave plaintext
    // of every prior translation on disk until the next mutation fires.
    func testClearAllRemovesDiskData() throws {
        let store = makeStore()
        store.record(makeRecord(sourceText: "secret-source", targetText: "secret-target"))
        store.flushPendingWriteForTesting()

        // Verify plaintext is on disk before clearAll.
        let before = try String(contentsOf: tempURL, encoding: .utf8)
        XCTAssertTrue(before.contains("secret-source"))

        store.clearAll()

        XCTAssertTrue(FileManager.default.fileExists(atPath: tempURL.path),
                      "clearAll should rewrite file as empty array, not delete it")
        let after = try Data(contentsOf: tempURL)
        let decoded = try JSONDecoder().decode([TranslationRecord].self, from: after)
        XCTAssertTrue(decoded.isEmpty, "disk array must be empty after clearAll")
        let asString = try String(contentsOf: tempURL, encoding: .utf8)
        XCTAssertFalse(asString.contains("secret-source"),
                       "disk must not retain any source plaintext after clearAll")
        XCTAssertFalse(asString.contains("secret-target"),
                       "disk must not retain any target plaintext after clearAll")
    }
}
