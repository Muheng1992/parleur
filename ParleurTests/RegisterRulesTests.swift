import XCTest
@testable import Parleur

final class RegisterRulesTests: XCTestCase {

    // (client, ja)
    func testClientJaContainsExternalOpenerAndBansOTsukaresama() {
        let r = RegisterRules.rules(preset: .client, targetTag: "ja")
        XCTAssertTrue(r.contains { $0.body.contains("お世話になっております") && $0.kind == .use })
        XCTAssertTrue(r.contains { $0.body.contains("お疲れ様です") && $0.kind == .avoid })
    }
    func testClientJaBansDeck() {
        let r = RegisterRules.rules(preset: .client, targetTag: "ja")
        XCTAssertTrue(r.contains { $0.body.contains("デッキ") && $0.kind == .prefer })
        XCTAssertTrue(r.contains { $0.body.contains("資料") })
    }

    // (manager, ja)
    func testManagerJaPrefersResourceOverDeck() {
        let r = RegisterRules.rules(preset: .manager, targetTag: "ja")
        XCTAssertTrue(r.contains { $0.body.contains("デッキ") && $0.kind == .prefer })
        XCTAssertTrue(r.contains { $0.body.contains("資料") })
    }
    func testManagerJaBansBareTitleVocative() {
        let r = RegisterRules.rules(preset: .manager, targetTag: "ja")
        XCTAssertTrue(r.contains { $0.body.contains("チームリーダー") && $0.kind == .avoid })
    }
    func testManagerJaBansSoftenedTitleVocative() {
        let r = RegisterRules.rules(preset: .manager, targetTag: "ja")
        XCTAssertTrue(r.contains { $0.body.contains("チームリーダーさん") && $0.kind == .avoid })
    }

    // (senior, ko)
    func testSeniorKoLocksJongkyolEomi() {
        let r = RegisterRules.rules(preset: .senior, targetTag: "ko")
        XCTAssertTrue(r.contains { $0.body.contains("합니다체") && $0.body.contains("해요체") && $0.kind == .avoid })
    }
    func testSeniorKoNamesConcreteMixingAntiPattern() {
        let r = RegisterRules.rules(preset: .senior, targetTag: "ko")
        XCTAssertTrue(r.contains { $0.body.contains("감사합니다") && $0.body.contains("됐어요") })
    }
    func testSeniorKoBansSugohaseyo() {
        let r = RegisterRules.rules(preset: .senior, targetTag: "ko")
        XCTAssertTrue(r.contains { $0.body.contains("수고하세요") && $0.kind == .avoid })
    }

    // (manager, ko)
    func testManagerKoBansSugohaseyo() {
        let r = RegisterRules.rules(preset: .manager, targetTag: "ko")
        XCTAssertTrue(r.contains { $0.body.contains("수고하세요") && $0.kind == .avoid })
    }
    func testManagerKoLocksHapnidache() {
        let r = RegisterRules.rules(preset: .manager, targetTag: "ko")
        XCTAssertTrue(r.contains { $0.body.contains("합니다체") && $0.kind == .note })
    }
    func testManagerKoBansBareTitleVocative() {
        let r = RegisterRules.rules(preset: .manager, targetTag: "ko")
        XCTAssertTrue(r.contains { $0.body.contains("팀장") && $0.kind == .avoid })
    }

    // (formalLetter, zh-Hant)
    func testFormalLetterZhHantUsesJingQiZhe() {
        let r = RegisterRules.rules(preset: .formalLetter, targetTag: "zh-Hant")
        XCTAssertTrue(r.contains { $0.body.contains("敬啟者") && $0.kind == .use })
        XCTAssertTrue(r.contains { $0.body.contains("尊敬的") && $0.kind == .avoid })
    }
    func testFormalLetterZhHantBansGuiSiAbbrev() {
        let r = RegisterRules.rules(preset: .formalLetter, targetTag: "zh-Hant")
        XCTAssertTrue(r.contains { $0.body.contains("貴司") })
        XCTAssertTrue(r.contains { $0.body.contains("貴公司") })
    }

    // (manager, en-US / en-GB)
    func testManagerEnBansHey() {
        let rUS = RegisterRules.rules(preset: .manager, targetTag: "en-US")
        XCTAssertTrue(rUS.contains { $0.body.contains("Hey") && $0.kind == .avoid })
        let rGB = RegisterRules.rules(preset: .manager, targetTag: "en-GB")
        XCTAssertTrue(rGB.contains { $0.body.contains("Hey") && $0.kind == .avoid })
    }

    // (parent, ja)
    func testParentJaBansOTsukaresama() {
        let r = RegisterRules.rules(preset: .parent, targetTag: "ja")
        XCTAssertTrue(r.contains { $0.body.contains("お疲れ様") && $0.kind == .avoid })
    }
    func testParentJaBansKeigoToParent() {
        let r = RegisterRules.rules(preset: .parent, targetTag: "ja")
        XCTAssertTrue(r.contains { $0.body.contains("敬語") && $0.kind == .avoid })
    }

    // Defaults: pairs with no rules return empty
    func testNoRulesForFriendEnUS() {
        XCTAssertEqual(RegisterRules.rules(preset: .friend, targetTag: "en-US"), [])
    }
    func testNoRulesForUnknownTargetTag() {
        XCTAssertEqual(RegisterRules.rules(preset: .client, targetTag: "xx-YY"), [])
    }

    // formatXML
    func testFormatXMLEmitsTaggedBlockWithLang() {
        let rules = RegisterRules.rules(preset: .client, targetTag: "ja")
        let xml = RegisterRules.formatXML(rules: rules, targetTag: "ja")!
        XCTAssertTrue(xml.hasPrefix("<recipient-spec lang=\"ja\">"))
        XCTAssertTrue(xml.hasSuffix("</recipient-spec>"))
        XCTAssertTrue(xml.contains("USE:"))
        XCTAssertTrue(xml.contains("AVOID:"))
    }
    func testFormatXMLReturnsNilForEmptyRules() {
        XCTAssertNil(RegisterRules.formatXML(rules: [], targetTag: "ja"))
    }
}
