import XCTest
@testable import Parleur

// CONTEXT: Wave 2 added `requirePromptsVersion` to ParagraphPlanner.plan
// so a server-pushed catalog version bump invalidates older cached
// paragraph translations. These tests pin that semantic — same source
// + same setting + different prompts version MUST miss the cache.
final class ParagraphPlannerTests: XCTestCase {

    private func makeRecord(
        source: String,
        target: String,
        targetTag: String = "ja",
        setting: String? = nil,
        promptsVersion: Int? = nil
    ) -> TranslationRecord {
        TranslationRecord(
            id: UUID(),
            timestamp: Date(),
            sourceText: source,
            targetText: target,
            targetTag: targetTag,
            model: "test",
            provider: "anthropic",
            durationMs: 0,
            sourceApp: nil,
            errorMessage: nil,
            mode: "write",
            conversationSetting: setting,
            promptsVersion: promptsVersion
        )
    }

    // MARK: - Baseline cache hit

    func testCacheHitWhenAllKeysMatch() {
        let history = [makeRecord(
            source: "Hello",
            target: "こんにちは",
            setting: "casual",
            promptsVersion: 1
        )]
        let segments = ParagraphPlanner.plan(
            paragraphs: ["Hello"],
            history: history,
            targetTag: "ja",
            requireConversationSetting: "casual",
            requirePromptsVersion: 1
        )
        XCTAssertEqual(segments.count, 1)
        if case .cachedTranslation(let t) = segments[0].kind {
            XCTAssertEqual(t, "こんにちは")
        } else {
            XCTFail("expected cachedTranslation, got \(segments[0].kind)")
        }
    }

    // MARK: - Different prompts version → cache miss

    func testCacheMissWhenPromptsVersionDiffers() {
        let history = [makeRecord(
            source: "Hello",
            target: "こんにちは",
            setting: "casual",
            promptsVersion: 1
        )]
        let segments = ParagraphPlanner.plan(
            paragraphs: ["Hello"],
            history: history,
            targetTag: "ja",
            requireConversationSetting: "casual",
            requirePromptsVersion: 2
        )
        XCTAssertEqual(segments.count, 1)
        XCTAssertEqual(segments[0].kind, .needsTranslation,
            "newer prompts version must invalidate older cached entry")
    }

    // MARK: - Legacy records (no promptsVersion) treated as version 0

    func testLegacyRecordTreatedAsVersionZero() {
        let history = [makeRecord(
            source: "Hello",
            target: "こんにちは",
            setting: "casual",
            promptsVersion: nil
        )]
        // Caller asks for version 5 — legacy records (promptsVersion=nil
        // → coerced to 0) shouldn't match.
        let segments = ParagraphPlanner.plan(
            paragraphs: ["Hello"],
            history: history,
            targetTag: "ja",
            requireConversationSetting: "casual",
            requirePromptsVersion: 5
        )
        XCTAssertEqual(segments[0].kind, .needsTranslation,
            "legacy record (no promptsVersion) must not match required version 5")
    }

    // MARK: - When caller doesn't pin a version, prompts version is ignored

    func testNoVersionRequiredMatchesAnyRecord() {
        let history = [makeRecord(
            source: "Hello",
            target: "こんにちは",
            setting: "casual",
            promptsVersion: 999
        )]
        let segments = ParagraphPlanner.plan(
            paragraphs: ["Hello"],
            history: history,
            targetTag: "ja",
            requireConversationSetting: "casual",
            requirePromptsVersion: nil
        )
        if case .cachedTranslation = segments[0].kind {
            // expected
        } else {
            XCTFail("nil requirePromptsVersion should ignore version constraint")
        }
    }

    // MARK: - Conversation setting constraint still works alongside version

    func testConversationSettingMismatchStillBlocksReuse() {
        let history = [makeRecord(
            source: "Hello",
            target: "こんにちは",
            setting: "client",
            promptsVersion: 1
        )]
        let segments = ParagraphPlanner.plan(
            paragraphs: ["Hello"],
            history: history,
            targetTag: "ja",
            requireConversationSetting: "friend",
            requirePromptsVersion: 1
        )
        XCTAssertEqual(segments[0].kind, .needsTranslation,
            "different conversation setting must still cause a miss even when version matches")
    }
}
