import Foundation
import WhisperKit

// WHY: WhisperKit 模型載入是 ~500MB 的 lazy 動作，第一次用會延遲幾秒。包成
// actor 確保多次同時呼叫共用同一個 instance、不會 race 重複下載。
// 模型選擇硬編在 `modelName` 不開放給 user — product 決策（指令明示）。

enum WhisperKitTranscriberError: Error, LocalizedError {
    /// 模型還沒載完就被 transcribe — 第一次冷啟動可能 happen，caller 應該
    /// 先 await `prepare()`。
    case modelNotReady
    /// WhisperKit 內部 init 失敗——通常是磁碟空間不足或網路下載斷掉。
    case loadFailed(underlying: Error?)
    /// 辨識成功但結果空白——通常是錄音太短或全是靜音。
    case emptyTranscript

    var errorDescription: String? {
        switch self {
        case .modelNotReady:
            return "Speech model is still loading. Try again in a moment."
        case .loadFailed(let underlying):
            if let u = underlying { return "Couldn't load speech model: \(u.localizedDescription)" }
            return "Couldn't load speech model."
        case .emptyTranscript:
            return "Couldn't hear anything to transcribe."
        }
    }
}

/// WhisperKit wrapper。負責 lazy load 模型 + 一個 transcribe 方法。
/// CONTEXT: 用 actor 而非 @MainActor class —— 模型推理是 CPU/GPU 重活，
/// 不該佔住 main。caller 從 main 走 `await transcriber.transcribe(...)`
/// 自然會 hop 過來。
actor WhisperKitTranscriber {
    /// 硬編的模型名。**必須是 WhisperKit ModelVariant enum 認可的字串**：
    ///   tiny / base / small / medium / large / large-v2 / large-v3
    /// (WhisperKit 0.10.x 不認 turbo 變體，傳 "large-v3-turbo" 會 modelsUnavailable)
    /// WhisperKit 內部會把這個 friendly name 解析成 HF repo 對應 folder
    /// (`openai_whisper-large-v3` 這種)，自動下載 + 編譯 CoreML。caller 不該
    /// 自己去拼 path 或硬寫前綴——失敗就是 enum 沒這個 case。
    /// 不暴露給 user 選 — product 決策。
    private static let modelName = "large-v3"

    /// 已載入的 WhisperKit instance。第一次 transcribe 才實體化；之後共用。
    private var pipe: WhisperKit?
    /// 載入中的 task — 用來 dedupe 並發呼叫。
    private var loadingTask: Task<WhisperKit, Error>?

    init() {}

    /// 提前觸發模型下載 / 載入。UI 可以在「使用者打開 Voice Input toggle」
    /// 那刻呼叫一次，避免第一次按 Fn 時等很久。
    func prepare() async throws {
        _ = try await ensurePipe()
    }

    /// 把 16kHz mono Float32 PCM 餵進 Whisper，回傳完整字串。
    /// - language: BCP-47 / ISO 639-1 風格的語言碼（"zh"、"en"、"ja"...），
    ///   nil 時 Whisper 會自動偵測。我們 default "zh" 因為主要 use case
    ///   是中文使用者講中文。
    func transcribe(samples: [Float], language: String?) async throws -> String {
        guard !samples.isEmpty else { throw WhisperKitTranscriberError.emptyTranscript }
        let pipe = try await ensurePipe()

        // WHY task=.transcribe (不是 .translate)：.translate 強制輸出英文，
        // 把語言鎖死。我們要的是「把講的話原樣轉成文字」，翻譯交給 downstream
        // TranslationProvider 處理，這樣才能支援 zh→ja、ja→en 等任意語對。
        let options = DecodingOptions(
            task: .transcribe,
            language: language ?? "zh",
            temperature: 0
        )

        let results = try await pipe.transcribe(audioArray: samples, decodeOptions: options)
        // WhisperKit 在新版本回 [TranscriptionResult]；多段時把每段 segment 串起來。
        let combined = results
            .flatMap { $0.segments }
            .map { $0.text }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !combined.isEmpty else { throw WhisperKitTranscriberError.emptyTranscript }
        return combined
    }

    // MARK: - Internal

    private func ensurePipe() async throws -> WhisperKit {
        if let pipe { return pipe }
        if let loadingTask {
            return try await loadingTask.value
        }
        let task = Task<WhisperKit, Error> {
            do {
                // CONTEXT: WhisperKit(model:) 是 async throws — 第一次會去
                // HuggingFace 下載 model.mlmodelc 套件，後續從本地 cache 載。
                let kit = try await WhisperKit(model: Self.modelName)
                return kit
            } catch {
                throw WhisperKitTranscriberError.loadFailed(underlying: error)
            }
        }
        loadingTask = task
        do {
            let kit = try await task.value
            self.pipe = kit
            self.loadingTask = nil
            return kit
        } catch {
            self.loadingTask = nil
            throw error
        }
    }
}
