import SwiftUI

/// BYOK 設定頁：選翻譯引擎、貼上自己的 API key（存在 macOS Keychain）。
struct APITab: View {
    var body: some View {
        HTSettingsPage(
            title: "API",
            subtitle: "Parleur runs on your own API key (BYOK). Keys are stored in your macOS Keychain and sent only to the provider you pick — there is no Parleur server."
        ) {
            VStack(alignment: .leading, spacing: HT.Space.s4) {
                HTSettingsCard(
                    title: "Translation engine",
                    description: "Used for write mode (⌘⇧T), hover reading and voice input.",
                    icon: "cpu"
                ) {
                    EngineSettingsEditor()
                }
            }
        }
    }
}

/// 引擎選擇 + 目前引擎的 key 輸入框。APITab 與 Onboarding 共用。
struct EngineSettingsEditor: View {
    @EnvironmentObject private var settings: AppSettings
    /// key 存入 / 移除後通知外層（Onboarding 用來重新判斷能否下一步）。
    var onChange: () -> Void = {}

    @State private var draft: String = ""
    @State private var hasStoredKey = false
    @State private var notice: LocalizedStringKey?
    @State private var cliAvailable = ClaudeCLIProvider.locateExecutable() != nil

    var body: some View {
        VStack(alignment: .leading, spacing: HT.Space.s3) {
            Picker("Engine", selection: $settings.engine) {
                ForEach(LLMEngine.allCases) { engine in
                    Text(engine.displayName).tag(engine)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            HStack(spacing: HT.Space.s2) {
                Text(verbatim: settings.engine.modelDisplayName)
                    .htFont(.callout)
                    .foregroundStyle(HT.Colors.fg2)
                statusBadge
                Spacer()
                if let url = settings.engine.getKeyURL {
                    Link(destination: url) {
                        HStack(spacing: 3) {
                            Text(settings.engine.needsAPIKey ? "Get an API key" : "About Claude Code")
                            Image(systemName: "arrow.up.right").font(.system(size: 9))
                        }
                        .htFont(.caption)
                    }
                }
            }

            if settings.engine.needsAPIKey {
                HStack(spacing: HT.Space.s2) {
                    SecureField(hasStoredKey ? "Saved — paste a new key to replace" : "Paste your \(settings.engine.displayName) API key", text: $draft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(save)
                    HTButton.primary("Save", size: .small, disabled: draft.trimmingCharacters(in: .whitespaces).isEmpty, action: save)
                    if hasStoredKey {
                        HTButton.normal("Remove", size: .small) {
                            let ok = KeychainStore.shared.setAPIKey("", for: settings.engine)
                            reload()
                            notice = ok ? "Removed." : "Couldn't remove the key from Keychain."
                            onChange()
                        }
                    }
                }
                if let notice {
                    Text(notice).htFont(.caption).foregroundStyle(HT.Colors.fg3)
                }
            } else {
                Text(cliAvailable
                     ? "No API key needed. Parleur runs `claude -p` using your Claude Code login. Slower than calling an API directly (about 1–2 s before text appears)."
                     : "Claude Code CLI was not found in ~/.local/bin, /opt/homebrew/bin or /usr/local/bin. Install Claude Code and sign in, or set CLAUDE_CLI_PATH.")
                    .htFont(.callout)
                    .foregroundStyle(cliAvailable ? HT.Colors.fg2 : HT.Colors.err)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear(perform: reload)
        .onChange(of: settings.engine) { _ in
            notice = nil
            reload()
            onChange()
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        let envKey = settings.engine.keyName.flatMap { ProcessInfo.processInfo.environment[$0] }?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !settings.engine.needsAPIKey {
            HTCapsule(text: cliAvailable ? "ready" : "not found", tone: cliAvailable ? .ok : .err)
        } else if !envKey.isEmpty {
            // 環境變數優先於 Keychain（見 LLMKeys），提示使用者實際用的是哪把。
            HTCapsule(text: hasStoredKey ? "using env var (overrides saved key)" : "using env var", tone: .info)
        } else if hasStoredKey {
            HTCapsule(text: "key saved", tone: .ok)
        } else if LLMKeys().key(for: settings.engine) != nil {
            // 開發者自用 build：key 來自 gitignored 的 LLMKeys.plist。
            HTCapsule(text: "dev key", tone: .info)
        } else {
            HTCapsule(text: "no key", tone: .warn)
        }
    }

    private func save() {
        let value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        let ok = KeychainStore.shared.setAPIKey(value, for: settings.engine)
        reload()
        notice = ok ? "Saved to Keychain." : "Couldn't save to Keychain. Check Keychain Access permissions and try again."
        onChange()
    }

    private func reload() {
        draft = ""
        hasStoredKey = KeychainStore.shared.apiKey(for: settings.engine) != nil
        cliAvailable = ClaudeCLIProvider.locateExecutable() != nil
    }
}

extension LLMEngine {
    /// 目前引擎是否已可用（有 key，或 CLI 找得到）。Onboarding 用來決定能否下一步。
    var isReady: Bool {
        needsAPIKey ? LLMKeys().key(for: self) != nil : ClaudeCLIProvider.locateExecutable() != nil
    }
}
