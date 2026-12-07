import AppKit
import Combine
import Foundation

// WHY: 並行於 TranslateOrchestrator —— 兩條 pipeline 結構相似（capture →
// translate → paste），但語音輸入不需要 paragraph planner / streaming
// overlay / history 等複雜度。把它獨立成一個 controller 比改 orchestrator
// 加分支簡單也比較不會破壞 ⌘⇧T 的既有行為。
//
// State machine:
//   idle ──Fn↓──▶ recording ──Fn↑──▶ transcribing ──▶ translating ──▶ inserting ──▶ idle
//                                          ↘                ↘             ↘
//                                           └────── error ──┴──── idle ───┘

@MainActor
final class VoiceInputController: ObservableObject {
    enum State: Equatable {
        case idle
        case recording
        case transcribing
        case translating
        case inserting
        case error(message: String)

        var isBusy: Bool {
            switch self {
            case .idle, .error: return false
            default: return true
            }
        }
    }

    @Published private(set) var state: State = .idle
    /// 0...1，給 RecordingPanelWindow 拉 level bar。在 recording 狀態 polling，
    /// 其他狀態保持 0。
    @Published private(set) var audioLevel: Float = 0

    private let microphone: MicrophoneCapturer
    private let transcriber: WhisperKitTranscriber
    private let provider: TranslationProvider
    private let synthesizer: KeyEventSynthesizing
    private let pasteboard: NSPasteboard
    private let settings: AppSettings
    private let panel: RecordingPanelWindow
    private let notify: (String, String) -> Void

    private var levelPollingTimer: Timer?
    private var releaseTask: Task<Void, Never>?

    // WHY: 不用 `= MicrophoneCapturer()` 之類的預設值——@MainActor init 在預設值
    // 求值時是 nonisolated context，會觸發 actor-isolation error。改成
    // `Optional?=nil` 在 body 裡 fallback，求值就安全在 init body 裡（@MainActor）。
    init(
        microphone: MicrophoneCapturer? = nil,
        transcriber: WhisperKitTranscriber? = nil,
        provider: TranslationProvider,
        synthesizer: KeyEventSynthesizing,
        pasteboard: NSPasteboard = .general,
        settings: AppSettings? = nil,
        panel: RecordingPanelWindow? = nil,
        notify: @escaping (String, String) -> Void = { title, body in
            Task { @MainActor in await NotificationPresenter.post(title: title, body: body) }
        }
    ) {
        self.microphone = microphone ?? MicrophoneCapturer()
        self.transcriber = transcriber ?? WhisperKitTranscriber()
        self.provider = provider
        self.synthesizer = synthesizer
        self.pasteboard = pasteboard
        self.settings = settings ?? AppSettings.shared
        self.panel = panel ?? RecordingPanelWindow()
        self.notify = notify
    }

    /// 提前觸發 WhisperKit 載入。建議在 user 開啟 Voice Input toggle 時呼叫，
    /// 第一次按 Fn 不會等 ~5s 模型下載。
    func warmUp() {
        Task.detached { [transcriber] in
            try? await transcriber.prepare()
        }
    }

    /// Fn 按下時呼叫，開始錄音。
    func handleFnPress() {
        // 保護重入：上一輪還沒走完（recording / transcribing / translating /
        // inserting）就不要重啟。idle / error 兩種閒置態才允許重新進入。
        if state.isBusy { return }
        if case .error = state { state = .idle }


        do {
            try microphone.startRecording()
        } catch MicrophoneError.permissionDenied {
            // 帶 user 直接去 System Settings 開麥權限——比 toast 訊息有用很多。
            handleError("Microphone access denied. Opening System Settings…")
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                NSWorkspace.shared.open(url)
            }
            return
        } catch let e as MicrophoneError {
            handleError(e.localizedDescription)
            return
        } catch {
            handleError("Couldn't start microphone.")
            return
        }

        state = .recording
        panel.show()
        startLevelPolling()
    }

    /// Fn 放開時呼叫。停麥 → transcribe → translate → 寫剪貼簿 → ⌘V。
    /// 任何階段 throw 都會 reset 到 idle 並 toast 通知 user。
    func handleFnRelease() {
        // 若收到 release 但根本沒在 recording（race condition、權限沒過、
        // FnKeyMonitor.stop() 觸發的補齊 release），直接收尾。
        guard state == .recording else {
            stopLevelPolling()
            panel.hide()
            return
        }
        stopLevelPolling()

        let samples = microphone.stopRecording()
        // WHY: 太短的錄音直接視為無效（< 0.3s）—— Whisper 對 < ~200ms 的
        // 片段傾向產生幻覺文字。0.3s @ 16kHz = 4800 samples。
        let minSamples = Int(0.3 * MicrophoneCapturer.targetSampleRate)
        guard samples.count >= minSamples else {
            panel.hide()
            state = .idle
            return
        }

        releaseTask?.cancel()
        releaseTask = Task { [weak self] in
            await self?.runPipeline(samples: samples)
        }
    }

    // MARK: - Pipeline

    private func runPipeline(samples: [Float]) async {
        defer { panel.hide() }
        do {
            state = .transcribing
            panel.showProcessing()
            // 把使用者目前介面語言當 Whisper 的提示——他們大概率講的是同語言。
            // 沒對應到 ISO code 時降回 nil，由 Whisper 自動偵測。
            let hintLang = Self.whisperLanguageHint()
            let transcript = try await transcriber.transcribe(samples: samples, language: hintLang)
            try Task.checkCancellation()

            state = .translating
            let targetTag = settings.voiceInputTargetTag
            let result = try await provider.translate(
                TranslationRequest(
                    text: transcript,
                    targetTag: targetTag,
                    intent: .voice,
                    conversationSetting: nil,
                    preset: nil
                )
            )
            try Task.checkCancellation()

            state = .inserting
            // CONTEXT: NSPasteboard.declareTypes 必填 —— 沒 declare 直接 setString
            // 在某些 build 上會被當成 raw 資料漏掉 plain text reader。
            pasteboard.declareTypes([.string], owner: nil)
            pasteboard.setString(result.translatedText, forType: .string)
            try synthesizer.postPaste()

            state = .idle
        } catch is CancellationError {
            state = .idle
        } catch let e as MicrophoneError {
            handleError(e.localizedDescription)
        } catch let e as WhisperKitTranscriberError {
            handleError(e.localizedDescription)
        } catch let e as TranslationError {
            handleError(e.userMessage)
        } catch let e as KeyEventSynthesizerError {
            // ⌘V synthesis 失敗——剪貼簿上仍有結果，提示 user 自己貼。
            handleError("Translated text is on your clipboard — press ⌘V to paste. (\(String(describing: e)))")
        } catch {
            handleError(error.localizedDescription)
        }
    }

    // MARK: - Level meter

    private func startLevelPolling() {
        stopLevelPolling()
        // 30Hz 對 UI 動畫夠順又不浪費 CPU。MicrophoneCapturer.lastLevel
        // 已經在 audio buffer hop 時更新，這裡只是搬到 @Published。
        levelPollingTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.audioLevel = self.microphone.lastLevel
                self.panel.updateLevel(self.audioLevel)
            }
        }
    }

    private func stopLevelPolling() {
        levelPollingTimer?.invalidate()
        levelPollingTimer = nil
        audioLevel = 0
    }

    // MARK: - Helpers

    private func handleError(_ message: String) {
        state = .error(message: message)
        notify("Voice input failed", message)
        // 1.5s 後回 idle 讓 UI 不要卡在 error。state 機本身會被下一個按鍵
        // 重設，這裡只是 best-effort。
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if case .error = self?.state { self?.state = .idle }
        }
    }

    /// 把 UI 語言映射到 Whisper 接受的 ISO 639-1 code。沒對應就回 nil
    /// 走 Whisper 自動偵測。CONTEXT: UIPrefs 用 BCP-47 像 "zh-Hant"，
    /// Whisper 只認前段。
    private static func whisperLanguageHint() -> String? {
        let raw = UIPrefs.current.rawValue.lowercased()
        if raw.hasPrefix("zh") { return "zh" }
        if raw.hasPrefix("en") { return "en" }
        if raw.hasPrefix("ja") { return "ja" }
        if raw.hasPrefix("ko") { return "ko" }
        if raw.hasPrefix("fr") { return "fr" }
        if raw.hasPrefix("de") { return "de" }
        if raw.hasPrefix("es") { return "es" }
        return nil
    }
}
