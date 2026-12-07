import Foundation
import AVFoundation

// WHY: WhisperKit 期望 16kHz mono Float32 PCM，但 macOS 預設 input node
// 通常是 44.1kHz 或 48kHz。這層 wrapper 負責 sample rate conversion + tap
// 累積，讓上層拿到一個乾淨的 [Float] buffer 不用煩 audio format 細節。

enum MicrophoneError: Error, LocalizedError {
    /// 使用者尚未授予麥克風權限（或在系統設定撤回）。
    case permissionDenied
    /// AVAudioEngine 啟動失敗，通常是 input device 不可用或 format 拒絕。
    case startFailed(underlying: Error?)
    /// AVAudioConverter 建立失敗（極罕見，only when format 完全不相容）。
    case converterUnavailable

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Microphone access was denied. Open System Settings → Privacy → Microphone."
        case .startFailed(let underlying):
            if let underlying { return "Couldn't start microphone: \(underlying.localizedDescription)" }
            return "Couldn't start microphone."
        case .converterUnavailable:
            return "Couldn't prepare audio converter."
        }
    }
}

/// 麥克風錄音 wrapper。內部用 AVAudioEngine 從 input node 取 PCM，
/// 透過 AVAudioConverter 即時轉成 16kHz mono Float32，累積在 buffer 裡。
///
/// AI-CAUTION: 不是 thread-safe — start / stop / level 都得在同一個 actor /
/// queue 上呼叫。VoiceInputController 是 @MainActor，所以這裡也假設 main。
@MainActor
final class MicrophoneCapturer {
    /// WhisperKit 需要的 sample rate，硬編在這裡而不暴露給 caller — 上層不該
    /// 也不會想關心 audio format。
    static let targetSampleRate: Double = 16_000

    private let engine: AVAudioEngine
    /// 從 input node format 轉到 16kHz mono Float32 用的 converter。lazy
    /// 建立，因為 input format 直到 start 之後才穩定。
    private var converter: AVAudioConverter?
    /// 累積轉換後的 Float32 samples — 整段錄音結束才被 stopRecording() 取走。
    private var samples: [Float] = []
    /// 最近一段 buffer 的能量值，0...1，給 UI 拉 level bar 用。
    private(set) var lastLevel: Float = 0

    init() {
        self.engine = AVAudioEngine()
    }

    /// 請求麥克風權限。系統第一次呼叫會跳出 prompt，之後直接回傳 cached 結果。
    /// CONSTRAINT: macOS 的 AVCaptureDevice.requestAccess(for: .audio) 是
    /// async；用 continuation 包成 throwing async function 給 caller。
    static func requestPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .denied, .restricted:
            return false
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        @unknown default:
            return false
        }
    }

    /// 同步檢查目前授權狀態。用在「按 Fn 之前」這種無法 await 的點 ——
    /// 實際 prompt 由 controller 在閒置時提前要過。
    static var hasPermission: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    /// 開始錄音。若沒權限直接 throw `.permissionDenied`，避免靜默 no-op。
    func startRecording() throws {
        guard Self.hasPermission else {
            throw MicrophoneError.permissionDenied
        }

        samples.removeAll(keepingCapacity: true)
        lastLevel = 0

        let input = engine.inputNode
        // CONTEXT: inputFormat(forBus:) 回傳 hardware format（通常 44.1k/48k
        // stereo Float32）。bus 0 是預設輸入。
        let inputFormat = input.inputFormat(forBus: 0)

        // 如果 input 已經是 16k mono — 罕見 — 也走同一條路徑沒差，AVAudioConverter
        // 會 noop。但要 guard sampleRate > 0 防 simulator 之類的退化 device。
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw MicrophoneError.startFailed(underlying: nil)
        }

        guard let outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: Self.targetSampleRate,
            channels: 1,
            interleaved: false
        ) else {
            throw MicrophoneError.converterUnavailable
        }

        guard let converter = AVAudioConverter(from: inputFormat, to: outputFormat) else {
            throw MicrophoneError.converterUnavailable
        }
        self.converter = converter

        // tap buffer size: 1024 frames at 48k 約 21ms，足夠平滑 level meter
        // 又不會頻繁喚醒。WhisperKit 不在意分塊 — 上層 stop 時整段送進去。
        input.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            guard let self else { return }
            // CONTEXT: tap callback 在 audio thread 上跑。我們把 raw buffer
            // hop 回 MainActor 處理 — 序列化到 controller 的 actor，避免
            // samples / lastLevel 競態。size <= 4KB，hop 成本可忽略。
            let copied = Self.copyPCMBuffer(buffer)
            Task { @MainActor [weak self] in
                self?.processInputBuffer(copied, converter: converter, outputFormat: outputFormat)
            }
        }

        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            self.converter = nil
            throw MicrophoneError.startFailed(underlying: error)
        }
    }

    /// 停止錄音，回傳累積的 16k mono Float32 samples。caller 拿到後可以直接
    /// 餵 WhisperKit。內部 buffer 清空。
    func stopRecording() -> [Float] {
        if engine.isRunning {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        converter = nil
        let result = samples
        samples.removeAll(keepingCapacity: false)
        lastLevel = 0
        return result
    }

    // MARK: - Internal

    /// 在 audio thread 拷一份 raw PCM 出來，避免 buffer 在 hop 過程被回收。
    /// 回傳 (channelData, frameLength, format) 三元組——dispatch-friendly。
    private static func copyPCMBuffer(_ buffer: AVAudioPCMBuffer) -> CapturedPCM {
        let channels = Int(buffer.format.channelCount)
        let frames = Int(buffer.frameLength)
        var copies: [[Float]] = []
        copies.reserveCapacity(channels)
        if let raw = buffer.floatChannelData {
            for ch in 0..<channels {
                let ptr = raw[ch]
                copies.append(Array(UnsafeBufferPointer(start: ptr, count: frames)))
            }
        }
        return CapturedPCM(channels: copies, sampleRate: buffer.format.sampleRate, frames: frames)
    }

    private func processInputBuffer(_ pcm: CapturedPCM, converter: AVAudioConverter, outputFormat: AVAudioFormat) {
        guard pcm.frames > 0, let inputFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: pcm.sampleRate,
            channels: AVAudioChannelCount(max(1, pcm.channels.count)),
            interleaved: false
        ) else { return }

        guard let inputBuffer = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: AVAudioFrameCount(pcm.frames)) else {
            return
        }
        inputBuffer.frameLength = AVAudioFrameCount(pcm.frames)
        if let dst = inputBuffer.floatChannelData {
            for ch in 0..<pcm.channels.count {
                pcm.channels[ch].withUnsafeBufferPointer { src in
                    if let base = src.baseAddress {
                        dst[ch].update(from: base, count: pcm.frames)
                    }
                }
            }
        }

        // 預估輸出 frame 數：input frames * (target / input sampleRate)。
        // 多 buffer 一點點容錯，AVAudioConverter 自己會回正確 frameLength。
        let ratio = outputFormat.sampleRate / inputFormat.sampleRate
        let outFrames = AVAudioFrameCount(Double(pcm.frames) * ratio + 16)
        guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: outFrames) else {
            return
        }

        var error: NSError?
        var inputProvided = false
        let status = converter.convert(to: outputBuffer, error: &error) { _, outStatus in
            if inputProvided {
                outStatus.pointee = .noDataNow
                return nil
            }
            inputProvided = true
            outStatus.pointee = .haveData
            return inputBuffer
        }

        guard status != .error, let dst = outputBuffer.floatChannelData?[0] else { return }
        let n = Int(outputBuffer.frameLength)
        guard n > 0 else { return }

        // 累積 samples + 順手算 RMS 給 UI level bar。
        var sumSq: Float = 0
        samples.reserveCapacity(samples.count + n)
        for i in 0..<n {
            let v = dst[i]
            samples.append(v)
            sumSq += v * v
        }
        let rms = sqrtf(sumSq / Float(n))
        // 把 RMS 映射到 0...1 的視覺範圍。-50 dBFS 算很安靜，0 dBFS 滿格。
        let db = 20 * log10f(max(rms, 1e-7))
        let normalized = max(0, min(1, (db + 50) / 50))
        lastLevel = normalized
    }

    /// audio thread 把 buffer 內容剝離成 plain Swift 結構之後，跨 actor 傳輸。
    private struct CapturedPCM: Sendable {
        let channels: [[Float]]
        let sampleRate: Double
        let frames: Int
    }
}
