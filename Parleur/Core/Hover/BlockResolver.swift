import Foundation
import CoreGraphics

/// Two-tier capture: ask AX first (fast, accurate, free), fall back to Vision
/// OCR when AX turns up nothing (PDFs without a text layer, raw images,
/// Electron apps with broken accessibility).
///
/// Kept as an actor so that probes don't trample each other if the session
/// controller issues back-to-back requests during fast cursor motion.
actor BlockResolver {
    private let ax: AXTextProbe
    private let ocrEnabled: @Sendable () -> Bool
    private let ocr: OCRProbing

    init(
        ax: AXTextProbe = AXTextProbe(),
        ocr: OCRProbing = VisionOCRProbe(),
        ocrEnabled: @escaping @Sendable () -> Bool
    ) {
        self.ax = ax
        self.ocr = ocr
        self.ocrEnabled = ocrEnabled
    }

    /// Returns the block under the given Cocoa point, or nil if neither AX
    /// nor OCR produced a usable result.
    func resolve(cocoaPoint: CGPoint) async -> HoverBlock? {
        if let axBlock = ax.probe(cocoaPoint: cocoaPoint) {
            return axBlock
        }
        guard ocrEnabled() else { return nil }
        return await ocr.probe(cocoaPoint: cocoaPoint)
    }
}

/// Protocol so tests can inject a fake OCR probe without Vision.
protocol OCRProbing: Sendable {
    func probe(cocoaPoint: CGPoint) async -> HoverBlock?
}
