import XCTest
import AppKit
@testable import Parleur

@MainActor
final class ClipboardCaptureServiceTests: XCTestCase {
    private var pasteboard: NSPasteboard!

    override func setUp() {
        super.setUp()
        pasteboard = NSPasteboard(name: NSPasteboard.Name(rawValue: "parleur-test-\(UUID().uuidString)"))
    }

    override func tearDown() {
        pasteboard.releaseGlobally()
        pasteboard = nil
        super.tearDown()
    }

    // MARK: - Fakes

    final class FakeSynthesizer: KeyEventSynthesizing {
        var onPostCopy: () -> Void
        var onPostPaste: () -> Void
        var postCopyCalls = 0
        var postPasteCalls = 0

        init(onPostCopy: @escaping () -> Void = {}, onPostPaste: @escaping () -> Void = {}) {
            self.onPostCopy = onPostCopy
            self.onPostPaste = onPostPaste
        }

        func postCopy() throws {
            postCopyCalls += 1
            onPostCopy()
        }

        func postPaste() throws {
            postPasteCalls += 1
            onPostPaste()
        }

        var postSelectAllCalls = 0
        var onPostSelectAll: () -> Void = {}
        func postSelectAll() throws {
            postSelectAllCalls += 1
            onPostSelectAll()
        }

        var postDeleteCalls = 0
        func postDelete() throws { postDeleteCalls += 1 }

        var typedText: [String] = []
        func typeText(_ s: String) throws { typedText.append(s) }

        func postBeginningOfLine() throws {}
        func postSelectToEndOfLine() throws {}
    }

    // MARK: - Tests

    func testCaptureReturnsStringAfterFakeCopy() async throws {
        let pb = pasteboard!
        let synth = FakeSynthesizer(onPostCopy: {
            pb.clearContents()
            pb.setString("HELLO", forType: .string)
        })
        let service = ClipboardCaptureService(
            pasteboard: pb,
            synthesizer: synth,
            secureInputProbe: { false }
        )

        let out = try await service.capture()
        XCTAssertEqual(out.text, "HELLO")
        XCTAssertFalse(out.usedSelectAllFallback, "Plain ⌘C succeeded — fallback should not have fired")
        XCTAssertEqual(synth.postCopyCalls, 1)
        XCTAssertEqual(synth.postSelectAllCalls, 0)
    }

    func testCaptureUsesSelectAllFallbackWhenFirstCopyProducesNothing() async throws {
        let pb = pasteboard!
        var selectAllFired = false
        let synth = FakeSynthesizer()
        synth.onPostCopy = {
            // WHY: emulate Notion — first ⌘C without a selection does not bump
            // changeCount; only after the ⌘A fallback does ⌘C read text.
            if selectAllFired {
                pb.clearContents()
                pb.setString("WHOLE FIELD", forType: .string)
            }
        }
        synth.onPostSelectAll = { selectAllFired = true }

        let service = ClipboardCaptureService(
            pasteboard: pb,
            synthesizer: synth,
            secureInputProbe: { false }
        )

        let out = try await service.capture()
        XCTAssertEqual(out.text, "WHOLE FIELD")
        XCTAssertTrue(out.usedSelectAllFallback)
        XCTAssertEqual(synth.postSelectAllCalls, 1)
        XCTAssertEqual(synth.postCopyCalls, 2)
    }

    func testCaptureReturnsNoSelectionWhenChangeCountUnchanged() async {
        let synth = FakeSynthesizer()
        let service = ClipboardCaptureService(
            pasteboard: pasteboard,
            synthesizer: synth,
            secureInputProbe: { false }
        )

        do {
            _ = try await service.capture()
            XCTFail("Expected ClipboardCaptureError.noSelection")
        } catch ClipboardCaptureError.noSelection {
            // ok
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testCaptureThrowsSecureInputActiveWhenProbeTrue() async {
        let synth = FakeSynthesizer()
        let service = ClipboardCaptureService(
            pasteboard: pasteboard,
            synthesizer: synth,
            secureInputProbe: { true }
        )

        do {
            _ = try await service.capture()
            XCTFail("Expected ClipboardCaptureError.secureInputActive")
        } catch ClipboardCaptureError.secureInputActive {
            XCTAssertEqual(synth.postCopyCalls, 0,
                           "No ⌘C synthesis should occur when secure input blocks capture")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testSnapshotAndRestoreRoundTrip() {
        let pb = pasteboard!
        pb.clearContents()
        let original = "hello world"
        let rtfData = Data("{\\rtf1 sample}".utf8)
        let item = NSPasteboardItem()
        item.setString(original, forType: .string)
        item.setData(rtfData, forType: .rtf)
        pb.writeObjects([item])

        let service = ClipboardCaptureService(
            pasteboard: pb,
            synthesizer: FakeSynthesizer(),
            secureInputProbe: { false }
        )

        let snap = service.snapshot()

        pb.clearContents()
        pb.setString("OTHER", forType: .string)
        XCTAssertEqual(pb.string(forType: .string), "OTHER")

        let beforeRestore = pb.changeCount
        service.restore(snap)
        let afterRestore = pb.changeCount

        XCTAssertEqual(afterRestore - beforeRestore, 1,
                       "restore() should bump changeCount exactly once")
        XCTAssertEqual(pb.string(forType: .string), original)
        XCTAssertEqual(pb.data(forType: .rtf), rtfData)
    }

    func testSnapshotIsIndependentOfSubsequentPasteboardMutations() {
        // WHY: Regression guard against shallow-copy drift. If snapshot() ever
        // stops copying bytes and starts retaining NSPasteboardItem references
        // from the live pasteboard, a subsequent clearContents()+setString()
        // would corrupt the snapshot and make restore() write garbage.
        let pb = pasteboard!
        pb.clearContents()
        let original = "PROTECTED_BYTES"
        let rtfData = Data("{\\rtf1 original}".utf8)
        let seed = NSPasteboardItem()
        seed.setString(original, forType: .string)
        seed.setData(rtfData, forType: .rtf)
        pb.writeObjects([seed])

        let service = ClipboardCaptureService(
            pasteboard: pb,
            synthesizer: FakeSynthesizer(),
            secureInputProbe: { false }
        )
        let snap = service.snapshot()

        // Pollute the live pasteboard aggressively.
        pb.clearContents()
        pb.setString("polluter", forType: .string)

        // The snapshot item's bytes must still be the pre-pollution bytes.
        XCTAssertEqual(snap.count, 1)
        XCTAssertEqual(snap.first?.string(forType: .string), original,
                       "Snapshot string must be independent of live pasteboard mutation")
        XCTAssertEqual(snap.first?.data(forType: .string),
                       Data(original.utf8),
                       "Raw string bytes of the snapshot must be frozen at snapshot time")
        XCTAssertEqual(snap.first?.data(forType: .rtf), rtfData,
                       "Snapshot RTF bytes must be independent of live pasteboard mutation")
    }

    func testWriteStringClearsOtherTypes() {
        let pb = pasteboard!
        pb.clearContents()
        let item = NSPasteboardItem()
        item.setString("old", forType: .string)
        item.setData(Data("{\\rtf1 old}".utf8), forType: .rtf)
        pb.writeObjects([item])

        let service = ClipboardCaptureService(
            pasteboard: pb,
            synthesizer: FakeSynthesizer(),
            secureInputProbe: { false }
        )
        service.writeString("new")

        XCTAssertEqual(pb.string(forType: .string), "new")
        XCTAssertNil(pb.data(forType: .rtf),
                     "writeString should clear the board; RTF type must not linger")
    }
}
