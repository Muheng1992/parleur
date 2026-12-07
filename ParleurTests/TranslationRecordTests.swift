import XCTest
@testable import Parleur

final class TranslationRecordTests: XCTestCase {
    private func makeRecord(errorMessage: String? = nil) -> TranslationRecord {
        TranslationRecord(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            timestamp: Date(timeIntervalSince1970: 1_700_000_000),
            sourceText: "hello world",
            targetText: "你好世界",
            targetTag: "zh-Hant",
            model: "claude-haiku-4-5-20251001",
            provider: "anthropic",
            durationMs: 432,
            sourceApp: "com.apple.Safari",
            errorMessage: errorMessage
        )
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    func testCodableRoundTripPreservesAllFields() throws {
        let original = makeRecord(errorMessage: "rate limited")
        let data = try Self.encoder.encode(original)
        let decoded = try Self.decoder.decode(TranslationRecord.self, from: data)
        XCTAssertEqual(decoded, original)
        XCTAssertEqual(decoded.id, original.id)
        XCTAssertEqual(decoded.timestamp.timeIntervalSince1970,
                       original.timestamp.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(decoded.sourceText, original.sourceText)
        XCTAssertEqual(decoded.targetText, original.targetText)
        XCTAssertEqual(decoded.targetTag, original.targetTag)
        XCTAssertEqual(decoded.model, original.model)
        XCTAssertEqual(decoded.provider, original.provider)
        XCTAssertEqual(decoded.durationMs, original.durationMs)
        XCTAssertEqual(decoded.sourceApp, original.sourceApp)
        XCTAssertEqual(decoded.errorMessage, original.errorMessage)
    }

    func testJsonSchemaKeysAreStable() throws {
        let record = makeRecord(errorMessage: "boom")
        let data = try Self.encoder.encode(record)
        let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any]
        XCTAssertNotNil(json)
        let expected: Set<String> = [
            "id", "timestamp", "sourceText", "targetText", "targetTag",
            "model", "provider", "durationMs", "sourceApp", "errorMessage"
        ]
        XCTAssertEqual(Set(json?.keys.map { $0 } ?? []), expected)
    }

    func testIsSuccessTrueWhenErrorMessageNil() {
        XCTAssertTrue(makeRecord(errorMessage: nil).isSuccess)
    }

    func testIsSuccessFalseWhenErrorMessagePresent() {
        XCTAssertFalse(makeRecord(errorMessage: "network").isSuccess)
    }
}
