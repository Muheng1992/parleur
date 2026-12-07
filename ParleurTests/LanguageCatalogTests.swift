import XCTest
@testable import Parleur

final class LanguageCatalogTests: XCTestCase {
    func testAllTagsMatchEntries() {
        XCTAssertEqual(LanguageCatalog.allTags.count, LanguageCatalog.entries.count)
    }

    func testZhHantEntryContainsTaiwanVocabularyRule() {
        let desc = LanguageCatalog.promptDescription(for: "zh-Hant")
        XCTAssertTrue(desc.contains("Taiwan"))
        XCTAssertTrue(desc.contains("軟體"))
    }

    func testUnknownTagFallsBackToTag() {
        XCTAssertEqual(LanguageCatalog.displayName(for: "xx-YY"), "xx-YY")
    }

    func testBareLanguageTagsAreRejectedBySchema() {
        let forbiddenBare = ["zh", "en", "pt", "es", "fr", "de"]
        for tag in forbiddenBare {
            XCTAssertNil(LanguageCatalog.entry(for: tag),
                         "Bare \(tag) must not appear in the catalog — BCP 47 requires region/script subtag.")
        }
    }
}
