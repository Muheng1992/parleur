# Parleur

macOS 選單列翻譯工具，使用自己的 API key（BYOK）。所有處理都在你的 Mac 上完成，沒有 Parleur 伺服器，也不需要帳號。

- **寫作翻譯**：在任何輸入框選取文字，按 `⌘⇧T`，原地換成目標語言。
- **滑鼠懸停閱讀**：按住 `⌃⌥`，把滑鼠移到文字上，就會跳出翻譯；也支援 OCR 截圖文字。
- **語音輸入**：按住 `Fn` 說話，放開後把逐字稿整理好並翻譯，直接貼進游標所在的位置。語音辨識使用 [WhisperKit](https://github.com/argmaxinc/WhisperKit)，在本機執行。
- **快速切換語言**：`⌘⌃,`

## 翻譯引擎（BYOK）

可以在 App 的 **API** 分頁（或首次啟動的引導流程）選擇以下其中一個：

| 引擎 | 模型 | 申請 key |
|---|---|---|
| Anthropic | Claude Haiku 5.5 | <https://console.anthropic.com/settings/keys> |
| OpenAI | GPT-5 mini | <https://platform.openai.com/api-keys> |
| Gemini | Gemini 2.5 Flash-Lite | <https://aistudio.google.com/apikey> |
| Claude CLI | Claude Haiku | 不需要 key，使用本機已登入的 [Claude Code](https://docs.claude.com/en/docs/claude-code/overview) |

- API key 存在 **macOS 登入鑰匙圈（Keychain）**，不會同步到 iCloud，也不會寫進 UserDefaults 或任何檔案；只會送到你選擇的那一家 API。
- 費用由你自己的帳號支付。Haiku 等級的模型翻譯一句話通常不到 0.1 美分。
- Claude CLI 模式每次翻譯都會啟動 `claude -p`，大約慢 1–2 秒，適合已經訂閱 Claude 的人。啟動 CLI 時會移除 `ANTHROPIC_API_KEY` 等環境變數，確保走的是 Claude Code 登入，而不是 API 計費。

## 系統需求

- macOS 13 Ventura 以上（懸停 OCR 需要 macOS 14；語音輸入建議使用 Apple Silicon）
- Xcode 26 以上（使用 macOS 26 SDK 的 Vision API）
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)：`brew install xcodegen`

## 從原始碼建置

```bash
git clone <this repo> parleur && cd parleur
xcodegen generate
xcodebuild -project Parleur.xcodeproj -scheme Parleur \
  -configuration Release -derivedDataPath build build
open build/Build/Products/Release/Parleur.app
```

也可以執行 `xcodegen generate` 之後，用 `open Parleur.xcodeproj` 在 Xcode 中按 Run。

第一次啟動時會出現引導流程。必要的步驟有：

1. **輔助使用（Accessibility）權限**：讀取 / 取代選取的文字。
2. **API key**：貼上 key，或選擇 Claude CLI。
3. 寫作的目標語言與快捷鍵。

試用寫作翻譯、懸停閱讀設定、OCR（螢幕錄製權限）都可以按 **Skip** 略過，之後在主視窗設定。語音輸入第一次使用時會要求麥克風權限。

### 程式碼簽章

預設使用 **ad-hoc 簽章**，不需要 Apple Developer 帳號就能建置。缺點是每次重新建置，macOS 都可能要求你重新授權「輔助使用」。

如果有自己的 Apple Development 憑證，可以改用它簽章，重新建置後權限就會保留：

```bash
cp Config/Signing.local.xcconfig.example Config/Signing.local.xcconfig
# 編輯並填入 DEVELOPMENT_TEAM 與 CODE_SIGN_IDENTITY
# 查詢可用憑證：security find-identity -v -p codesigning
xcodegen generate
```

`Config/Signing.local.xcconfig` 已加入 gitignore。沒有付費帳號的話，也可以執行 `scripts/create-local-cert.sh` 建立自簽憑證，再在 `Signing.local.xcconfig` 填入 `CODE_SIGN_IDENTITY = Parleur Local Signing`。

使用 ad-hoc 簽章時，每次重新建置後第一次讀取 API key，macOS 可能會詢問是否允許存取鑰匙圈，選「永遠允許」即可。

## 測試

```bash
xcodebuild test -project Parleur.xcodeproj -scheme Parleur -destination 'platform=macOS'
```

## 開發者選項

- **環境變數**：`ANTHROPIC_API_KEY`、`OPENAI_API_KEY`、`GEMINI_API_KEY` 的優先順序高於 Keychain，方便從 Xcode scheme 覆寫。
- **`CLAUDE_CLI_PATH`**：當 `claude` 不在 `~/.local/bin`、`/opt/homebrew/bin` 或 `/usr/local/bin` 時，用來指定它的路徑。
- **`scripts/sync-llm-keys.sh <env 檔>`**：把 env 檔中的 key 寫成 `Parleur/Resources/LLMKeys.plist`（已 gitignore），**Debug** 建置時一起打包，省得重裝後還要重新貼 key。Release 預設不打包；自用的 Release 要打包時，需明確加上 `PARLEUR_BUNDLE_DEV_KEYS=1`。`scripts/package-dmg.sh` 若偵測到 App 內有這個檔案，會直接中止。⚠️ **只限自己使用**。帶有這個檔案的 `.app` 內含明文 key，絕對不要散佈。

## 專案結構

```
Parleur/
  App/            進入點、AppDelegate
  Core/
    Translation/  LLM provider（APIProviders.swift、ClaudeCLIProvider.swift）、prompt、觸發規則
    Settings/     AppSettings、KeychainStore
    Hover/        懸停閱讀：AX 文字擷取、OCR、段落切分
    VoiceInput/   Fn 監聽、錄音、WhisperKit
    Catalog/      內建 prompt / preset / 模型 JSON
  UI/             SwiftUI 視窗、引導流程、浮動面板
ParleurTests/     XCTest
Config/           簽章設定（xcconfig）
```

## 隱私

- 要翻譯的文字只會送到你選擇的 LLM 供應商（或本機的 `claude` CLI）。
- 語音在本機用 WhisperKit 轉成文字，音訊不會上傳。第一次使用時會從 Hugging Face 下載 Whisper 模型。
- 翻譯紀錄只存在本機的 `~/Library/Application Support/Parleur/`。
- 沒有遙測，也沒有分析工具。系統日誌（unified log）中的螢幕文字片段一律標記為 private。
- 寫作翻譯和語音輸入是透過模擬 `⌘V` 貼上結果。焦點在終端機時要注意，含換行的輸出會被當成指令執行。

## 授權

[Apache License 2.0](LICENSE)
