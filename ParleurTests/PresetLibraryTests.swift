import XCTest
@testable import Parleur

@MainActor
final class PresetLibraryTests: XCTestCase {
    private var defaults: UserDefaults!
    private var library: PresetLibrary!

    override func setUp() async throws {
        // Isolated UserDefaults suite per test to avoid bleed across cases
        // and to keep the developer's actual preset library untouched.
        let suiteName = "PresetLibraryTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
        library = PresetLibrary(defaults: defaults)
    }

    // MARK: - ID conventions

    func testBuiltinIDRoundTrip() {
        let preset = ConversationPreset.manager
        let id = PresetLibrary.builtinID(preset)
        XCTAssertEqual(id, "builtin:manager")
        XCTAssertEqual(PresetLibrary.builtin(forID: id), preset)
        XCTAssertNil(PresetLibrary.builtin(forID: "custom:abc"))
    }

    func testCustomIDRoundTripResolvesViaInstance() {
        let preset = library.addCustom(name: "PM tone", instruction: "be concise")
        let id = PresetLibrary.customID(preset.id)
        XCTAssertTrue(id.hasPrefix("custom:"))
        XCTAssertEqual(library.custom(forID: id)?.id, preset.id)
        XCTAssertNil(library.custom(forID: "custom:not-a-uuid"))
    }

    // MARK: - Custom CRUD

    func testAddCustomPersistsAcrossInstances() {
        library.addCustom(name: "Slack manager", instruction: "instruction body")

        let reloaded = PresetLibrary(defaults: defaults)
        XCTAssertEqual(reloaded.customPresets.count, 1)
        XCTAssertEqual(reloaded.customPresets.first?.name, "Slack manager")
        XCTAssertEqual(reloaded.customPresets.first?.instruction, "instruction body")
    }

    func testAddCustomNormalizesEmptyName() {
        let preset = library.addCustom(name: "   ", instruction: "x")
        XCTAssertEqual(preset.name, "Untitled preset")
    }

    func testUpdateCustomKeepsNameWhenBlanked() {
        let preset = library.addCustom(name: "Original", instruction: "x")
        library.updateCustom(id: preset.id, name: "  ", instruction: "y")
        XCTAssertEqual(library.customPresets.first?.name, "Original")
        XCTAssertEqual(library.customPresets.first?.instruction, "y")
    }

    func testDeleteCustomRemovesUsageStamp() {
        let preset = library.addCustom(name: "X", instruction: "y")
        let id = PresetLibrary.customID(preset.id)
        library.recordUsage(forID: id)
        XCTAssertNotNil(library.lastUsedAt[id])

        library.deleteCustom(id: preset.id)
        XCTAssertNil(library.lastUsedAt[id])
        XCTAssertTrue(library.customPresets.isEmpty)
    }

    // MARK: - Hidden built-ins

    func testHideAndRestoreBuiltIn() {
        XCTAssertTrue(library.visibleBuiltIns.contains(.manager))
        library.hideBuiltIn(.manager)
        XCTAssertFalse(library.visibleBuiltIns.contains(.manager))
        library.restoreBuiltIn(.manager)
        XCTAssertTrue(library.visibleBuiltIns.contains(.manager))
    }

    func testRestoreAllBuiltIns() {
        library.hideBuiltIn(.manager)
        library.hideBuiltIn(.client)
        XCTAssertEqual(library.hiddenBuiltIns.count, 2)
        library.restoreAllBuiltIns()
        XCTAssertTrue(library.hiddenBuiltIns.isEmpty)
    }

    // MARK: - Recent

    func testRecentTopOrdersByLastUsedDesc() {
        let a = library.addCustom(name: "A", instruction: "a")
        let b = library.addCustom(name: "B", instruction: "b")
        library.recordUsage(forID: PresetLibrary.builtinID(.manager))
        library.recordUsage(forID: PresetLibrary.customID(a.id))
        library.recordUsage(forID: PresetLibrary.customID(b.id))

        let recent = library.recentTopIDs(limit: 3)
        XCTAssertEqual(recent.count, 3)
        XCTAssertEqual(recent.first, PresetLibrary.customID(b.id))
        XCTAssertEqual(recent.last, PresetLibrary.builtinID(.manager))
    }

    func testRecentExcludesHiddenBuiltIns() {
        library.recordUsage(forID: PresetLibrary.builtinID(.manager))
        library.recordUsage(forID: PresetLibrary.builtinID(.friend))
        library.hideBuiltIn(.manager)

        let recent = library.recentTopIDs(limit: 3)
        XCTAssertEqual(recent, [PresetLibrary.builtinID(.friend)])
    }

    func testRecentExcludesDeletedCustom() {
        let preset = library.addCustom(name: "X", instruction: "y")
        library.recordUsage(forID: PresetLibrary.customID(preset.id))
        library.deleteCustom(id: preset.id)

        XCTAssertTrue(library.recentTopIDs(limit: 3).isEmpty)
    }

    func testRecordUsageIgnoresUnresolvableIDs() {
        library.recordUsage(forID: "builtin:does-not-exist")
        XCTAssertTrue(library.lastUsedAt.isEmpty)
    }

    // MARK: - Match / active label

    func testMatchIDFindsBuiltInByInstructionText() {
        let id = library.matchID(forInstruction: ConversationPreset.manager.instruction)
        XCTAssertEqual(id, PresetLibrary.builtinID(.manager))
    }

    func testMatchIDPrefersCustomOverBuiltinDuplicate() {
        let preset = library.addCustom(
            name: "My manager",
            instruction: ConversationPreset.manager.instruction
        )
        let id = library.matchID(forInstruction: ConversationPreset.manager.instruction)
        XCTAssertEqual(id, PresetLibrary.customID(preset.id))
    }

    func testMatchIDSkipsHiddenBuiltIn() {
        library.hideBuiltIn(.manager)
        let id = library.matchID(forInstruction: ConversationPreset.manager.instruction)
        XCTAssertNil(id)
    }

    func testActiveLabelNoneOnEmpty() {
        XCTAssertEqual(library.activeLabel(forInstruction: ""), "None")
        XCTAssertEqual(library.activeLabel(forInstruction: "  \n  "), "None")
    }

    func testActiveLabelCustomFallback() {
        XCTAssertEqual(library.activeLabel(forInstruction: "totally arbitrary text"), "Custom")
    }

    func testActiveLabelUsesPresetName() {
        XCTAssertEqual(
            library.activeLabel(forInstruction: ConversationPreset.friend.instruction),
            "Friend"
        )
    }
}
