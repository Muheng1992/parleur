import Foundation

// CONTEXT: 本機自用版 —— 不打任何 HTTP API，直接在本機啟動 Claude Code CLI
// （`claude -p`），用使用者自己的 Claude 登入額度翻譯。
//
//   CatalogAccess.systemPrompt + SystemPrompt.wrap → 組 prompt（本機）
//   claude -p --output-format stream-json --include-partial-messages
//     → 逐行讀 stdout 的 JSON，把 text_delta 轉成串流 delta
//
// 為什麼這些參數：
// - `--tools ""` / `--strict-mcp-config` / `--setting-sources ""` /
//   `--disable-slash-commands`：純文字翻譯，不需要工具、MCP、使用者設定、hooks，
//   關掉可以減少啟動時間，也避免模型去讀檔或執行指令。
// - `--no-session-persistence`：每次翻譯都是一次性對話，不存 session。
// - 不能用 `--bare`：它會跳過 Keychain，CLI 就讀不到 Claude 的登入資訊。
// - 工作目錄設在 App 專屬的空資料夾，避免 CLI 撿到某個專案的 CLAUDE.md。
//
// AI-INVARIANT: user message 一律走 stdin，不放在命令列參數，避免長文超過
// ARG_MAX，也避免出現在 `ps` 的輸出裡。

final class ClaudeCLIProvider: TranslationProvider, @unchecked Sendable {
    /// Haiku：翻譯品質足夠且啟動後回應最快。實測一句話含 CLI 啟動約 2–3 秒。
    static let model = "haiku"
    static let providerId = "claude-cli"

    private let executableURL: URL?

    init(executableURL: URL? = ClaudeCLIProvider.locateExecutable()) {
        self.executableURL = executableURL
    }

    // MARK: - TranslationProvider

    func translate(_ request: TranslationRequest) async throws -> TranslationResult {
        var accumulated = ""
        for try await delta in translateStreaming(request) {
            accumulated += delta
        }
        let trimmed = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw TranslationError.emptyResponse }
        return TranslationResult(translatedText: trimmed)
    }

    func translateStreaming(_ request: TranslationRequest) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            guard let executableURL = self.executableURL else {
                continuation.finish(throwing: TranslationError.cliNotFound)
                return
            }
            let prompt = Self.buildPrompt(for: request)
            let process = Process()
            process.executableURL = executableURL
            process.arguments = Self.arguments(systemPrompt: prompt.system)
            process.currentDirectoryURL = Self.workingDirectory()
            process.environment = Self.environment()

            let stdin = Pipe()
            let stdout = Pipe()
            let stderr = Pipe()
            process.standardInput = stdin
            process.standardOutput = stdout
            process.standardError = stderr

            // 並行讀 stderr，避免輸出超過 pipe buffer（64KB）時子行程卡住。
            let stderrBuffer = StderrBuffer()
            stderr.fileHandleForReading.readabilityHandler = { handle in
                stderrBuffer.append(handle.availableData)
            }

            let task = Task {
                do {
                    try process.run()
                } catch {
                    continuation.finish(throwing: TranslationError.cliFailed(message: error.localizedDescription))
                    return
                }
                // 寫完 stdin 立刻關閉，CLI 才知道輸入結束。
                stdin.fileHandleForWriting.write(Data(prompt.user.utf8))
                try? stdin.fileHandleForWriting.close()

                var anyDelta = false
                var resultError: String?
                var resultText: String?
                do {
                    for try await line in stdout.fileHandleForReading.bytes.lines {
                        try Task.checkCancellation()
                        switch Self.parseLine(line) {
                        case .delta(let text):
                            anyDelta = true
                            continuation.yield(text)
                        case .result(let text, let isError):
                            if isError { resultError = text } else { resultText = text }
                        case .ignore:
                            continue
                        }
                    }
                } catch is CancellationError {
                    process.terminate()
                    continuation.finish(throwing: CancellationError())
                    return
                } catch {
                    process.terminate()
                    continuation.finish(throwing: TranslationError.cliFailed(message: error.localizedDescription))
                    return
                }

                process.waitUntilExit()
                stderr.fileHandleForReading.readabilityHandler = nil

                if let resultError {
                    continuation.finish(throwing: TranslationError.cliFailed(message: resultError))
                    return
                }
                // 沒收到 partial delta（例如 CLI 版本不支援）但有最終結果時，一次吐出。
                if !anyDelta, let resultText, !resultText.isEmpty {
                    continuation.yield(resultText)
                    anyDelta = true
                }
                if process.terminationStatus != 0 && !anyDelta {
                    let msg = String(decoding: stderrBuffer.data, as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.finish(throwing: TranslationError.cliFailed(
                        message: msg.isEmpty ? "claude exited with status \(process.terminationStatus)" : String(msg.prefix(300))
                    ))
                    return
                }
                if !anyDelta {
                    continuation.finish(throwing: TranslationError.emptyResponse)
                    return
                }
                continuation.finish()
            }
            continuation.onTermination = { @Sendable _ in
                task.cancel()
                if process.isRunning { process.terminate() }
            }
        }
    }

    // MARK: - Prompt / arguments

    static func buildPrompt(for request: TranslationRequest) -> (system: String, user: String) {
        PromptBuilder.build(for: request)
    }

    static func arguments(systemPrompt: String) -> [String] {
        [
            "-p",
            "--model", model,
            "--system-prompt", systemPrompt,
            "--output-format", "stream-json",
            "--include-partial-messages",
            "--verbose",
            "--tools", "",
            "--strict-mcp-config",
            "--setting-sources", "",
            "--disable-slash-commands",
            "--no-session-persistence"
        ]
    }

    // MARK: - stream-json parsing

    enum ParsedLine: Equatable {
        case delta(String)
        case result(String, isError: Bool)
        case ignore
    }

    /// 解析 `--output-format stream-json` 的一行。只關心兩種事件：
    /// - `stream_event` 內的 `content_block_delta` / `text_delta` → 串流文字
    /// - `result` → 最終結果或錯誤訊息
    static func parseLine(_ line: String) -> ParsedLine {
        guard let data = line.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else {
            return .ignore
        }
        switch type {
        case "stream_event":
            guard let event = obj["event"] as? [String: Any],
                  event["type"] as? String == "content_block_delta",
                  let delta = event["delta"] as? [String: Any],
                  delta["type"] as? String == "text_delta",
                  let text = delta["text"] as? String, !text.isEmpty else {
                return .ignore
            }
            return .delta(text)
        case "result":
            let isError = (obj["is_error"] as? Bool) ?? (obj["subtype"] as? String != "success")
            let text = (obj["result"] as? String) ?? (obj["subtype"] as? String) ?? ""
            return .result(text, isError: isError)
        default:
            return .ignore
        }
    }

    // MARK: - Environment

    /// GUI App 啟動時拿不到 shell 的 PATH，所以依序找常見安裝位置。
    /// 可用環境變數 `CLAUDE_CLI_PATH` 指定。
    static func locateExecutable(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> URL? {
        let home = fileManager.homeDirectoryForCurrentUser.path
        var candidates: [String] = []
        if let override = environment["CLAUDE_CLI_PATH"], !override.isEmpty {
            candidates.append(override)
        }
        candidates += [
            "\(home)/.local/bin/claude",
            "\(home)/.claude/local/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude"
        ]
        for path in candidates where fileManager.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    /// 繼承 App 的環境變數，補上常見 PATH（CLI 內部可能需要找 node / git 等）。
    ///
    /// SECURITY: 移除所有 LLM API key。CLI 模式應該使用 Claude Code 的登入
    /// （訂閱額度）；若繼承 ANTHROPIC_API_KEY，claude 會改用 API 計費，
    /// 其他家的 key 也沒有理由傳給子行程。
    static let strippedEnvironmentKeys = [
        "ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "OPENAI_API_KEY", "GEMINI_API_KEY"
    ]

    static func environment(base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var env = base
        for key in strippedEnvironmentKeys { env.removeValue(forKey: key) }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let extra = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        let existing = env["PATH"].map { [$0] } ?? []
        env["PATH"] = (extra + existing).joined(separator: ":")
        return env
    }

    /// `~/Library/Application Support/Parleur/cli-workdir`，空資料夾。
    private static func workingDirectory() -> URL {
        let fm = FileManager.default
        let base = (try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? fm.temporaryDirectory
        let dir = base.appendingPathComponent("Parleur/cli-workdir", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

/// stderr 累積用，readabilityHandler 在背景 thread 呼叫。
private final class StderrBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = Data()
    private let limit = 16 * 1024

    func append(_ chunk: Data) {
        lock.lock(); defer { lock.unlock() }
        guard storage.count < limit else { return }
        storage.append(chunk.prefix(limit - storage.count))
    }

    var data: Data {
        lock.lock(); defer { lock.unlock() }
        return storage
    }
}
