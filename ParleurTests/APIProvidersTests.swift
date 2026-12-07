import XCTest
@testable import Parleur

final class APIProvidersTests: XCTestCase {
    private let request = TranslationRequest(text: "明天開會", targetTag: "en-US")

    // MARK: - Parsing

    func testAnthropicParse() {
        XCTAssertEqual(AnthropicProvider.parse(#"{"type":"content_block_delta","delta":{"type":"text_delta","text":"Hi"}}"#), .text("Hi"))
        XCTAssertEqual(AnthropicProvider.parse(#"{"type":"message_stop"}"#), .done)
        XCTAssertEqual(AnthropicProvider.parse(#"{"type":"error","error":{"type":"overloaded_error"}}"#), .failure(.providerUnavailable))
        XCTAssertEqual(AnthropicProvider.parse(#"{"type":"ping"}"#), .ignore)
    }

    func testOpenAIParse() {
        XCTAssertEqual(OpenAIProvider.parse(#"{"choices":[{"delta":{"content":"Hi"}}]}"#), .text("Hi"))
        XCTAssertEqual(OpenAIProvider.parse("[DONE]"), .done)
        XCTAssertEqual(OpenAIProvider.parse(#"{"choices":[{"delta":{"role":"assistant"}}]}"#), .ignore)
    }

    func testGeminiParse() {
        XCTAssertEqual(GeminiProvider.parse(#"{"candidates":[{"content":{"parts":[{"text":"Hel"},{"text":"lo"}]}}]}"#), .text("Hello"))
        XCTAssertEqual(GeminiProvider.parse(#"{"promptFeedback":{"blockReason":"SAFETY"}}"#), .failure(.apiError(status: 400)))
    }

    func testStatusMapping() {
        XCTAssertNil(StreamingAPI.error(forStatus: 200))
        XCTAssertEqual(StreamingAPI.error(forStatus: 401), .invalidApiKey)
        XCTAssertEqual(StreamingAPI.error(forStatus: 429), .rateLimited)
        XCTAssertEqual(StreamingAPI.error(forStatus: 529), .providerUnavailable)
        XCTAssertEqual(StreamingAPI.error(forStatus: 400), .apiError(status: 400))
    }

    // MARK: - Request shape

    func testRequestHeadersCarryKey() throws {
        let a = try AnthropicProvider(apiKey: "a").makeURLRequest(for: request)
        XCTAssertEqual(a.value(forHTTPHeaderField: "x-api-key"), "a")
        XCTAssertEqual(a.value(forHTTPHeaderField: "anthropic-version"), "2023-06-01")
        let o = try OpenAIProvider(apiKey: "o").makeURLRequest(for: request)
        XCTAssertEqual(o.value(forHTTPHeaderField: "Authorization"), "Bearer o")
        let g = try GeminiProvider(apiKey: "g").makeURLRequest(for: request)
        XCTAssertEqual(g.value(forHTTPHeaderField: "x-goog-api-key"), "g")
        XCTAssertTrue(g.url!.absoluteString.contains(LLMEngine.gemini.modelId))
    }

    func testAnthropicBodyContainsPrompt() throws {
        let req = try AnthropicProvider(apiKey: "k").makeURLRequest(for: request)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: req.httpBody!) as? [String: Any])
        XCTAssertEqual(body["model"] as? String, LLMEngine.anthropic.modelId)
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertTrue((messages.first?["content"] as? String)?.contains("<source>\n明天開會\n</source>") ?? false)
    }

    // MARK: - Routing & keys

    private func keys(env: [String: String] = [:], keychain: [LLMEngine: String] = [:]) -> LLMKeys {
        LLMKeys(environment: env, bundle: Bundle(for: Self.self), keychain: { keychain[$0] })
    }

    func testRouterPicksProviderForEngine() throws {
        let k = keys(keychain: [.anthropic: "a", .openai: "o", .gemini: "g"])
        XCTAssertTrue(try EngineRoutingProvider(engine: { .anthropic }, keys: k).resolve() is AnthropicProvider)
        XCTAssertTrue(try EngineRoutingProvider(engine: { .openai }, keys: k).resolve() is OpenAIProvider)
        XCTAssertTrue(try EngineRoutingProvider(engine: { .gemini }, keys: k).resolve() is GeminiProvider)
        XCTAssertTrue(try EngineRoutingProvider(engine: { .claudeCLI }, keys: k).resolve() is ClaudeCLIProvider)
    }

    func testRouterThrowsNoApiKeyWhenMissing() {
        XCTAssertThrowsError(try EngineRoutingProvider(engine: { .openai }, keys: keys()).resolve()) {
            XCTAssertEqual($0 as? TranslationError, .noApiKey)
        }
    }

    func testKeyLookupOrderEnvThenKeychain() {
        let k = keys(env: ["ANTHROPIC_API_KEY": "  env \n"], keychain: [.anthropic: "kc", .openai: "kc-o"])
        XCTAssertEqual(k.key(for: .anthropic), "env")
        XCTAssertEqual(k.key(for: .openai), "kc-o")
        XCTAssertNil(k.key(for: .claudeCLI))
    }

    func testEngineDefaultsAndMetadata() {
        XCTAssertEqual(LLMEngine.default, .anthropic)
        XCTAssertEqual(LLMEngine(rawValue: "claude-cli"), .claudeCLI)
        XCTAssertEqual(LLMEngine.apiEngines, [.anthropic, .openai, .gemini])
        XCTAssertFalse(LLMEngine.claudeCLI.needsAPIKey)
    }

    func testVoiceIntentUsesVoiceCleanupPrompt() {
        let voice = TranslationRequest(text: "嗯 那個 明天開會", targetTag: "en-US", intent: .voice)
        XCTAssertTrue(PromptBuilder.build(for: voice).system.contains("VOICE INPUT CLEANUP"))
        XCTAssertFalse(PromptBuilder.build(for: request).system.contains("VOICE INPUT CLEANUP"))
    }
}
