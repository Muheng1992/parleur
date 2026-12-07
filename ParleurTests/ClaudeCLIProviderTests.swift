import XCTest
@testable import Parleur

/// 用假的 `claude` 執行檔（shell script）驗證 CLI provider 的串流解析、
/// stdin 傳遞與錯誤處理，不會真的呼叫 Claude。
final class ClaudeCLIProviderTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClaudeCLIProviderTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func fakeCLI(_ body: String) throws -> URL {
        let url = tempDir.appendingPathComponent("claude")
        try ("#!/bin/sh\n" + body).write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    private let request = TranslationRequest(text: "明天開會", targetTag: "en-US")

    // MARK: - Parsing

    func testParseTextDelta() {
        let line = #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hi"}}}"#
        XCTAssertEqual(ClaudeCLIProvider.parseLine(line), .delta("Hi"))
    }

    func testParseResultSuccessAndError() {
        XCTAssertEqual(
            ClaudeCLIProvider.parseLine(#"{"type":"result","subtype":"success","is_error":false,"result":"Hi"}"#),
            .result("Hi", isError: false)
        )
        XCTAssertEqual(
            ClaudeCLIProvider.parseLine(#"{"type":"result","subtype":"success","is_error":true,"result":"Not logged in"}"#),
            .result("Not logged in", isError: true)
        )
    }

    func testParseIgnoresOtherEvents() {
        XCTAssertEqual(ClaudeCLIProvider.parseLine(#"{"type":"system","subtype":"init"}"#), .ignore)
        XCTAssertEqual(ClaudeCLIProvider.parseLine("not json"), .ignore)
    }

    func testArgumentsDisableToolsAndUseStreamJSON() {
        let args = ClaudeCLIProvider.arguments(systemPrompt: "SYS")
        XCTAssertEqual(args.first, "-p")
        XCTAssertFalse(args.contains("--bare"), "--bare 會跳過 Keychain，讀不到登入資訊")
        XCTAssertEqual(args[args.firstIndex(of: "--tools")! + 1], "")
        XCTAssertEqual(args[args.firstIndex(of: "--system-prompt")! + 1], "SYS")
        XCTAssertEqual(args[args.firstIndex(of: "--output-format")! + 1], "stream-json")
    }

    // MARK: - Process

    func testStreamsDeltasFromFakeCLI() async throws {
        let cli = try fakeCLI("""
        cat > /dev/null
        echo '{"type":"system","subtype":"init"}'
        echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"Meeting "}}}'
        echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"tomorrow"}}}'
        echo '{"type":"result","subtype":"success","is_error":false,"result":"Meeting tomorrow"}'
        """)
        var deltas: [String] = []
        for try await d in ClaudeCLIProvider(executableURL: cli).translateStreaming(request) {
            deltas.append(d)
        }
        XCTAssertEqual(deltas, ["Meeting ", "tomorrow"])
    }

    func testUserMessageIsSentOnStdin() async throws {
        let captured = tempDir.appendingPathComponent("stdin.txt")
        let cli = try fakeCLI("""
        cat > '\(captured.path)'
        echo '{"type":"result","subtype":"success","is_error":false,"result":"ok"}'
        """)
        let result = try await ClaudeCLIProvider(executableURL: cli).translate(request)
        XCTAssertEqual(result.translatedText, "ok", "沒有 partial delta 時用最終 result")
        let stdin = try String(contentsOf: captured, encoding: .utf8)
        XCTAssertTrue(stdin.contains("<source>\n明天開會\n</source>"))
    }

    func testResultErrorSurfacesAsCLIFailed() async throws {
        let cli = try fakeCLI("""
        cat > /dev/null
        echo '{"type":"result","subtype":"success","is_error":true,"result":"Not logged in"}'
        exit 1
        """)
        do {
            _ = try await ClaudeCLIProvider(executableURL: cli).translate(request)
            XCTFail("expected error")
        } catch {
            XCTAssertEqual(error as? TranslationError, .cliFailed(message: "Not logged in"))
        }
    }

    func testNonZeroExitWithoutOutputUsesStderr() async throws {
        let cli = try fakeCLI("""
        cat > /dev/null
        echo 'boom' >&2
        exit 2
        """)
        do {
            _ = try await ClaudeCLIProvider(executableURL: cli).translate(request)
            XCTFail("expected error")
        } catch {
            XCTAssertEqual(error as? TranslationError, .cliFailed(message: "boom"))
        }
    }

    func testMissingExecutableThrowsCLINotFound() async {
        do {
            _ = try await ClaudeCLIProvider(executableURL: nil).translate(request)
            XCTFail("expected error")
        } catch {
            XCTAssertEqual(error as? TranslationError, .cliNotFound)
        }
    }

    func testLocateExecutableHonoursOverride() throws {
        let cli = try fakeCLI("exit 0")
        XCTAssertEqual(
            ClaudeCLIProvider.locateExecutable(environment: ["CLAUDE_CLI_PATH": cli.path]),
            cli
        )
    }

    // MARK: - Prompt


    func testEnvironmentStripsAPIKeys() {
        let env = ClaudeCLIProvider.environment(base: [
            "ANTHROPIC_API_KEY": "a", "OPENAI_API_KEY": "o", "GEMINI_API_KEY": "g",
            "ANTHROPIC_AUTH_TOKEN": "t", "HOME": "/Users/x", "PATH": "/usr/bin"
        ])
        for key in ClaudeCLIProvider.strippedEnvironmentKeys {
            XCTAssertNil(env[key], key)
        }
        XCTAssertEqual(env["HOME"], "/Users/x")
        XCTAssertTrue(env["PATH"]?.hasSuffix("/usr/bin") ?? false)
    }
}
