import Foundation
import CoreGraphics
import AppKit
import Vision
import ScreenCaptureKit

/// Captures a region around the cursor (constrained to the CURSOR'S DISPLAY,
/// not any particular window) and runs Apple Vision text recognition.
///
/// ## Why display-based instead of window-based
///
/// An earlier version filtered SCK by `SCContentFilter(desktopIndependentWindow:)`,
/// treating a single window as the capture source. That worked for AppKit
/// apps where the window's pixel bounds match `scWindow.frame`, but fell
/// apart on Electron apps (Slack, VS Code, Discord) whose windows include
/// transparent drag borders and shadows not in the SCK image. Every Vision
/// bbox reverse-mapped to the wrong Cocoa position.
///
/// The display-based pipeline avoids the ambiguity entirely: an `SCDisplay`
/// has a well-known fixed geometry matching `NSScreen.frame`, so the mapping
/// image pixels ↔ Cocoa screen coords is clean and app-agnostic.
///
/// ## Pipeline
///
/// 1. Locate the `NSScreen` the cursor is on.
/// 2. Find the matching `SCDisplay` via `SCShareableContent`.
/// 3. Build `SCContentFilter(display:excludingApplications:exceptingWindows:)`
///    that excludes our own app's windows (overlay + highlight panels).
/// 4. Compute `cocoaRect` = 1200×900 around cursor, clipped to screen frame.
/// 5. Convert that to a display-local Quartz rect for `SCStreamConfiguration.sourceRect`.
/// 6. `SCScreenshotManager.captureImage` returns a CGImage of exactly `cocoaRect`.
/// 7. Run Vision on that image.
/// 8. Vision's normalized bbox (0-1, bottom-left origin) maps back to Cocoa via
///    `cocoaRect.origin + normalized × cocoaRect.size`. Same axis convention,
///    no Y flip needed.
///
/// Availability: macOS 14+ (SCScreenshotManager). On macOS 13, returns nil.
struct VisionOCRProbe: OCRProbing {
    let baseSize = CGSize(width: 1200, height: 900)
    let expandedSize = CGSize(width: 1800, height: 1200)
    let maxLen = 4000
    let minLen = 4

    func probe(cocoaPoint: CGPoint) async -> HoverBlock? {
        guard CGPreflightScreenCaptureAccess() else {
            HoverLog.ocr.info("OCR skipped: no Screen Recording permission")
            return nil
        }
        if #available(macOS 14.0, *) {
            return await probeImpl(cocoaPoint: cocoaPoint)
        } else {
            HoverLog.ocr.info("OCR skipped: macOS < 14")
            return nil
        }
    }

    @available(macOS 14.0, *)
    private func probeImpl(cocoaPoint: CGPoint) async -> HoverBlock? {
        // WHY timing: the HoverSessionController only sees "probe = total
        // minus api", which lumps SCK catalog + capture + Vision + cluster
        // together. Instrumenting each stage here is what actually tells us
        // where the 500ms goes and what to optimise.
        let probeStart = DispatchTime.now()

        guard let screen = Self.screenContaining(cocoaPoint: cocoaPoint) else {
            HoverLog.ocr.info("OCR: no NSScreen contains cursor (\(cocoaPoint.x), \(cocoaPoint.y))")
            return nil
        }
        guard let displayID = Self.displayID(for: screen) else {
            HoverLog.ocr.info("OCR: NSScreen has no CGDirectDisplayID")
            return nil
        }
        let backingScale = screen.backingScaleFactor

        let shareableStart = DispatchTime.now()
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(
                false,
                onScreenWindowsOnly: true
            )
        } catch {
            HoverLog.ocr.error("OCR: SCShareableContent failed: \(error.localizedDescription, privacy: .private)")
            return nil
        }
        let shareableMs = Self.elapsedMs(from: shareableStart)

        guard let scDisplay = content.displays.first(where: { $0.displayID == displayID }) else {
            HoverLog.ocr.info("OCR: SCShareableContent has no SCDisplay matching id=\(displayID)")
            return nil
        }

        // Exclude our own app's windows so we don't re-capture the overlay /
        // highlight if they happen to overlap the cursor region.
        let myPID = ProcessInfo.processInfo.processIdentifier
        let ownApp = content.applications.first(where: { $0.processID == myPID })
        let filter: SCContentFilter
        if let ownApp = ownApp {
            filter = SCContentFilter(
                display: scDisplay,
                excludingApplications: [ownApp],
                exceptingWindows: []
            )
        } else {
            filter = SCContentFilter(display: scDisplay, excludingWindows: [])
        }

        HoverLog.ocr.debug("OCR display-capture screen=\(screen.frame.debugDescription, privacy: .public) displayID=\(displayID) scale=\(backingScale) cursor=(\(cocoaPoint.x), \(cocoaPoint.y))")

        let firstRect = captureRect(around: cocoaPoint, screenFrame: screen.frame, size: baseSize)
        let first = await captureAndRecognize(
            cocoaRect: firstRect,
            screenFrame: screen.frame,
            filter: filter,
            backingScale: backingScale
        )

        // Finalize is cheap but log it anyway so the sum matches the total —
        // otherwise a reader would wonder where the missing milliseconds went.
        func logBreakdown(passes: Int, finalizeMs: Int) {
            let total = Self.elapsedMs(from: probeStart)
            HoverLog.ocr.info(
                "OCR breakdown total=\(total)ms shareable=\(shareableMs)ms passes=\(passes) finalize=\(finalizeMs)ms"
            )
        }

        guard let result = first else {
            let widerRect = captureRect(around: cocoaPoint, screenFrame: screen.frame, size: expandedSize)
            guard let retry = await captureAndRecognize(
                cocoaRect: widerRect,
                screenFrame: screen.frame,
                filter: filter,
                backingScale: backingScale
            ) else {
                logBreakdown(passes: 2, finalizeMs: 0)
                return nil
            }
            let finalizeStart = DispatchTime.now()
            let block = finalize(result: retry, cursor: cocoaPoint)
            logBreakdown(passes: 2, finalizeMs: Self.elapsedMs(from: finalizeStart))
            return block
        }

        // WHY cluster-then-check: the original edge test looked at every line
        // in the capture, so a single paragraph at the page margin — nothing
        // to do with the one the user is hovering — would force a 1800×1200
        // retry. In practice that fired on 75% of probes and doubled OCR
        // time. Clustering first picks the paragraph actually under the
        // cursor (0ms per breakdown logs), then we only retry when THAT
        // paragraph's bounds touch the capture edge, which is the real
        // "content truncated, need wider view" signal.
        if let firstCluster = ParagraphClusterer.cluster(
            lines: result.lines,
            cursorPoint: cocoaPoint
        ), Self.clusterBoundsTouchesEdge(
            bounds: firstCluster.combinedBounds,
            captureRect: result.captureRect
        ) {
            let widerRect = captureRect(around: cocoaPoint, screenFrame: screen.frame, size: expandedSize)
            if let retry = await captureAndRecognize(
                cocoaRect: widerRect,
                screenFrame: screen.frame,
                filter: filter,
                backingScale: backingScale
            ) {
                let finalizeStart = DispatchTime.now()
                let block = finalize(result: retry, cursor: cocoaPoint)
                logBreakdown(passes: 2, finalizeMs: Self.elapsedMs(from: finalizeStart))
                return block
            }
        }

        let finalizeStart = DispatchTime.now()
        let block = finalize(result: result, cursor: cocoaPoint)
        logBreakdown(passes: 1, finalizeMs: Self.elapsedMs(from: finalizeStart))
        return block
    }

    // MARK: - Capture region math

    /// 1200×900 (or expanded) around cursor, clamped to the cursor's screen.
    /// Result is in global Cocoa coords.
    func captureRect(around cursor: CGPoint, screenFrame: CGRect, size: CGSize) -> CGRect {
        let rect = CGRect(
            x: cursor.x - size.width / 2,
            y: cursor.y - size.height / 2,
            width: size.width,
            height: size.height
        )
        return rect.intersection(screenFrame)
    }

    // MARK: - SCK capture + Vision

    @available(macOS 14.0, *)
    private func captureAndRecognize(
        cocoaRect: CGRect,
        screenFrame: CGRect,
        filter: SCContentFilter,
        backingScale: CGFloat
    ) async -> (lines: [ParagraphClusterer.Line], captureRect: CGRect)? {
        guard !cocoaRect.isEmpty, cocoaRect.width > 20, cocoaRect.height > 20 else {
            return nil
        }

        // SCStreamConfiguration.sourceRect is in display-LOCAL Quartz coords
        // (origin at the display's top-left, Y grows down). Convert from
        // global Cocoa.
        //
        // Given:
        //   screenFrame: Cocoa coords, origin = bottom-left of screen
        //   cocoaRect: sub-rect within screenFrame, Cocoa coords
        // Then display-local:
        //   localX = cocoaRect.minX - screenFrame.minX
        //   localTop (in display-local, Y down) = screenFrame.maxY - cocoaRect.maxY
        let localX = cocoaRect.origin.x - screenFrame.origin.x
        let localY = screenFrame.maxY - (cocoaRect.origin.y + cocoaRect.height)
        let sourceRect = CGRect(
            x: localX,
            y: localY,
            width: cocoaRect.width,
            height: cocoaRect.height
        )

        let config = SCStreamConfiguration()
        config.showsCursor = false
        config.capturesAudio = false
        config.sourceRect = sourceRect
        config.width = max(1, Int(cocoaRect.width * backingScale))
        config.height = max(1, Int(cocoaRect.height * backingScale))
        // WHY scalesToFit: without it, SCK can pillar/letterbox the image
        // inside the configured w×h, which would break our pixel-to-point
        // mapping. Forcing "scale to fit" guarantees the configured
        // dimensions fully cover the sourceRect with no padding.
        config.scalesToFit = true

        let capStart = DispatchTime.now()
        let cgImage: CGImage
        do {
            cgImage = try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: config
            )
        } catch {
            HoverLog.ocr.error("OCR capture threw: \(error.localizedDescription, privacy: .private) cocoaRect=\(cocoaRect.debugDescription, privacy: .public) sourceRect=\(sourceRect.debugDescription, privacy: .public)")
            return nil
        }
        let captureMs = Self.elapsedMs(from: capStart)

        HoverLog.ocr.debug("OCR capture ok: \(cgImage.width)x\(cgImage.height) for cocoaRect=\(cocoaRect.debugDescription, privacy: .public) sourceRect=\(sourceRect.debugDescription, privacy: .public) scale=\(backingScale)")

        // macOS 26+: use Apple's native paragraph detection. Paragraph
        // boundaries, reading order, and text grouping are done by Apple
        // instead of our hand-tuned clustering heuristics — strictly better
        // quality on real documents (articles, chat, code blocks).
        if #available(macOS 26.0, *) {
            let visionStart = DispatchTime.now()
            if let paragraphs = await recognizeParagraphsModern(
                cgImage: cgImage,
                captureRect: cocoaRect
            ) {
                let visionMs = Self.elapsedMs(from: visionStart)
                HoverLog.ocr.info(
                    "OCR pass path=modern capture=\(captureMs)ms vision=\(visionMs)ms image=\(cgImage.width)x\(cgImage.height) paragraphs=\(paragraphs.lines.count)"
                )
                return paragraphs
            }
            // If the new API returns nothing (no text in image), fall through
            // to legacy path instead of hard-failing — it occasionally picks
            // up text Documents missed.
        }

        // macOS 14-15 fallback: VNRecognizeTextRequest + ParagraphClusterer.
        let visionStart = DispatchTime.now()
        let observations = await recognizeText(cgImage: cgImage)
        let visionMs = Self.elapsedMs(from: visionStart)
        HoverLog.ocr.info(
            "OCR pass path=legacy capture=\(captureMs)ms vision=\(visionMs)ms image=\(cgImage.width)x\(cgImage.height) observations=\(observations.count)"
        )
        guard !observations.isEmpty else { return nil }

        let lines = observations.compactMap { obs -> ParagraphClusterer.Line? in
            guard let topCandidate = obs.topCandidates(1).first else { return nil }
            let text = topCandidate.string
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 else { return nil }
            let screenRect = CGRect(
                x: cocoaRect.origin.x + obs.boundingBox.origin.x * cocoaRect.width,
                y: cocoaRect.origin.y + obs.boundingBox.origin.y * cocoaRect.height,
                width: obs.boundingBox.width * cocoaRect.width,
                height: obs.boundingBox.height * cocoaRect.height
            )
            return ParagraphClusterer.Line(text: text, bounds: screenRect)
        }

        return lines.isEmpty ? nil : (lines, cocoaRect)
    }

    /// macOS 26+ path: let Apple's RecognizeDocumentsRequest group lines
    /// into paragraphs natively. Returns one `Line` per PARAGRAPH (bounds =
    /// paragraph bbox, text = paragraph transcript), so downstream clustering
    /// becomes a trivial seed-pick: find the paragraph under / nearest to
    /// cursor.
    @available(macOS 26.0, *)
    private func recognizeParagraphsModern(
        cgImage: CGImage,
        captureRect cocoaRect: CGRect
    ) async -> (lines: [ParagraphClusterer.Line], captureRect: CGRect)? {
        var request = RecognizeDocumentsRequest()
        request.textRecognitionOptions.recognitionLanguages = [
            Locale.Language(identifier: "zh-Hant"),
            Locale.Language(identifier: "zh-Hans"),
            Locale.Language(identifier: "ja"),
            Locale.Language(identifier: "ko"),
            Locale.Language(identifier: "en-US"),
            Locale.Language(identifier: "fr-FR"),
            Locale.Language(identifier: "de-DE"),
            Locale.Language(identifier: "es-ES"),
            Locale.Language(identifier: "pt-BR"),
            Locale.Language(identifier: "it"),
            Locale.Language(identifier: "ru")
        ]

        let observations: [DocumentObservation]
        do {
            observations = try await request.perform(on: cgImage)
        } catch {
            HoverLog.ocr.error("OCR RecognizeDocumentsRequest failed: \(error.localizedDescription, privacy: .private)")
            return nil
        }

        var paragraphs: [ParagraphClusterer.Line] = []
        for obs in observations {
            for para in obs.document.paragraphs {
                let text = para.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                guard text.count >= 2 else { continue }
                // Contour.boundingBox is a `NormalizedRect`; its `.cgRect` is
                // the 0-1 normalized rect (Vision's bottom-left origin).
                let normRect = para.boundingRegion.boundingBox.cgRect
                let screenRect = CGRect(
                    x: cocoaRect.origin.x + normRect.origin.x * cocoaRect.width,
                    y: cocoaRect.origin.y + normRect.origin.y * cocoaRect.height,
                    width: normRect.width * cocoaRect.width,
                    height: normRect.height * cocoaRect.height
                )
                paragraphs.append(ParagraphClusterer.Line(text: text, bounds: screenRect))
            }
        }
        HoverLog.ocr.debug("OCR RecognizeDocuments paragraphs: \(paragraphs.count)")
        return paragraphs.isEmpty ? nil : (paragraphs, cocoaRect)
    }

    private func recognizeText(cgImage: CGImage) async -> [VNRecognizedTextObservation] {
        await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, _ in
                let results = (request.results as? [VNRecognizedTextObservation]) ?? []
                continuation.resume(returning: results)
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = [
                "zh-Hant", "zh-Hans", "ja", "ko",
                "en-US", "fr-FR", "de-DE", "es-ES",
                "pt-BR", "it", "ru"
            ]

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(returning: [])
            }
        }
    }

    // MARK: - Result finalization

    private func finalize(
        result: (lines: [ParagraphClusterer.Line], captureRect: CGRect),
        cursor: CGPoint
    ) -> HoverBlock? {
        guard let cluster = ParagraphClusterer.cluster(lines: result.lines, cursorPoint: cursor) else {
            HoverLog.ocr.info("finalize: cluster returned nil (lines=\(result.lines.count))")
            return nil
        }
        let text = cluster.combinedText
        guard text.count >= minLen, text.count <= maxLen else {
            HoverLog.ocr.info("finalize: cluster text length \(text.count) out of [\(minLen), \(maxLen)] text=\(text.prefix(40), privacy: .private)")
            return nil
        }

        return HoverBlock(
            text: text,
            anchorRect: cluster.combinedBounds,
            source: .ocr,
            screenIndex: screenIndex(for: cluster.combinedBounds)
        )
    }

    /// Does the CHOSEN paragraph's bounding rect brush up against any edge of
    /// the capture region? That's the signal that the paragraph probably
    /// continues past our 1200×900 window and a wider retry is justified.
    /// Previously this checked every line in the whole capture; that made
    /// an unrelated margin paragraph trigger the retry, doubling OCR work
    /// on ~75% of probes. Checking only the cluster bounds narrows the
    /// signal to actual truncation of the paragraph the user is hovering.
    static func clusterBoundsTouchesEdge(bounds: CGRect, captureRect: CGRect) -> Bool {
        let tol: CGFloat = 4
        return abs(bounds.minX - captureRect.minX) < tol
            || abs(bounds.maxX - captureRect.maxX) < tol
            || abs(bounds.minY - captureRect.minY) < tol
            || abs(bounds.maxY - captureRect.maxY) < tol
    }

    private func screenIndex(for rect: CGRect) -> Int? {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        return NSScreen.screens.firstIndex(where: { $0.frame.contains(center) })
    }

    // MARK: - NSScreen helpers

    static func screenContaining(cocoaPoint: CGPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(cocoaPoint) }
            ?? NSScreen.main
    }

    static func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    static func elapsedMs(from started: DispatchTime) -> Int {
        Int((DispatchTime.now().uptimeNanoseconds &- started.uptimeNanoseconds) / 1_000_000)
    }
}
