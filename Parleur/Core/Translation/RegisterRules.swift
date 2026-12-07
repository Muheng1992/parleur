import Foundation

/// A single situational rule, scoped to a (preset, targetTag) pair, that
/// modifies how the LLM realises the user's <conversation-setting> in the
/// target language.
///
/// Rules are layered ON TOP OF `ConversationPreset.instruction` (which is
/// canonical and user-editable). The instruction describes the relationship
/// in language-agnostic terms; RegisterRules encodes "what does that
/// relationship sound like in *this* target language".
///
/// AI-CONTEXT: Why a separate layer? Native-speaker register is heavily
/// language-conditional (JP uchi/soto, KO 수고하세요 ban, zh-Hant 敬啟者 vs
/// 尊敬的). Hard-coding these inside `instruction` would either bloat the
/// preset text into one giant English paragraph the LLM has to parse, or
/// would force per-language preset enums. Both lose.
struct RegisterRule: Equatable {
    /// "do" or "dont" — controls how it renders in the prompt.
    enum Kind { case use, avoid, prefer, note }
    let kind: Kind
    /// Short imperative, target-language-aware. Use the target language's
    /// own forms in quotes so the model sees the literal token, e.g.
    /// "「お世話になっております」" rather than "the standard external opener".
    let body: String
}

enum RegisterRules {
    /// Returns the rule list for a given preset/target combination, or
    /// `[]` if no language-specific rules are needed (model defaults to
    /// the canonical instruction text alone).
    ///
    /// Lookup is by `ConversationPreset` enum case; preset *instruction
    /// text* is irrelevant here. This means if a user customises the
    /// preset text in the UI, the language-specific rules still apply
    /// because we keyed off the preset they chose, not their edited copy.
    static func rules(preset: ConversationPreset, targetTag: String) -> [RegisterRule] {
        switch (preset, targetTag) {

        // (client, ja) — fixes W20 uchi/soto + W08-style デッキ
        case (.client, "ja"):
            return [
                RegisterRule(kind: .use,    body: "「いつもお世話になっております」 or 「お世話になっております」 as the opener for external recipients."),
                RegisterRule(kind: .avoid,  body: "「お疲れ様です」 — that is internal-only (uchi); using it to a 社外 recipient is a register break."),
                RegisterRule(kind: .prefer, body: "和語・漢語 over needless カタカナ英語. e.g. 「資料」「プレゼン資料」「スライド」 instead of 「デッキ」, 「打ち合わせ」 instead of 「ミーティング」 when both fit."),
            ]

        // (manager, ja) — fixes W08 デッキ + W30 vocative
        case (.manager, "ja"):
            return [
                RegisterRule(kind: .prefer, body: "和語・漢語 over needless カタカナ英語. 「資料」「プレゼン資料」「スライド」 instead of 「デッキ」, 「打ち合わせ」 instead of 「ミーティング」, 「会議」 instead of 「ミーティング」 when both fit."),
                RegisterRule(kind: .use,    body: "丁寧語 (です・ます) consistently. Internal manager tone is polite-direct, not heavily 謙譲語."),
                RegisterRule(kind: .avoid,  body: "Generic job titles as direct vocatives — even when softened with さん. Concrete: 「チームリーダー」, 「チームリーダーさん」, 「マネージャー」, 「マネージャーさん」 are ALL wrong as a direct vocative. Use ONLY 「<Name>さん」 (e.g. 「田中さん」) or omit the vocative entirely. If the source uses a generic title vocative (「팀장님」「主管」「Manager」) and you don't have a name, omit the vocative — do NOT invent a generic-title vocative in Japanese."),
                RegisterRule(kind: .note,   body: "Internal recipient — 「お疲れ様です」 is OK as opener (uchi), 「お世話になっております」 is for external."),
            ]

        // (senior, ko) — fixes W38 register mixing
        case (.senior, "ko"):
            return [
                RegisterRule(kind: .avoid,  body: "Mixing 합니다체 and 해요체 within ONE message. Concrete: do NOT pair 감사합니다 with 됐어요, or 합니다 with 해요, in the same output. Pick ONE 종결어미 style and lock it for every sentence. Common failure to avoid: 「감사합니다 ... 도움이 됐어요」 — the second sentence must match the first."),
                RegisterRule(kind: .prefer, body: "해요체 reads warmer to a 선배/senior you have rapport with; 합니다체 reads more formal/distant. Pick one based on the source's register and lock it for the entire message."),
                RegisterRule(kind: .avoid,  body: "「수고하세요 / 수고하셨습니다」 — Korean linguistics consensus: it sounds presumptuous from junior to senior even when the relationship is friendly."),
            ]

        // (manager, ko) — fixes W24 수고하세요 + locks register
        case (.manager, "ko"):
            return [
                RegisterRule(kind: .avoid,  body: "「수고하세요 / 수고하셨습니다」 from a junior to a 상사. Korean linguistics consensus: it sounds presumptuous from below to above."),
                RegisterRule(kind: .use,    body: "「안녕하세요」 / 「말씀드립니다」 / 「확인 부탁드립니다」 for openings and asks."),
                RegisterRule(kind: .note,   body: "Lock 종결어미 to 합니다체 throughout the message; do NOT mix 해요체 within the same message."),
                RegisterRule(kind: .avoid,  body: "Generic job titles as direct vocatives (「팀장」 alone). Use 「팀장님」 with -님, or omit the vocative entirely."),
            ]

        // (formalLetter, zh-Hant) — fixes W13 尊敬的 calque
        case (.formalLetter, "zh-Hant"):
            return [
                RegisterRule(kind: .use,    body: "「敬啟者」 as the salutation when the recipient is unnamed. If named, use 「XXX先生／女士 鈞鑒」 or 「XXX先生／女士 道鑒」."),
                RegisterRule(kind: .avoid,  body: "「尊敬的XXX」 — that is a Mainland calque from English «Dear». In zh-Hant formal correspondence it reads as translation-ese."),
                RegisterRule(kind: .use,    body: "「貴公司」「敝公司」 in full. Avoid 「貴司」「敝司」 — those are Mainland-style abbreviations and feel out of register in zh-Hant formal letters."),
                RegisterRule(kind: .use,    body: "Closing pair 「此致／敬禮」 or 「耑此 順頌時祺」 / 「順頌商祺」 depending on context."),
                RegisterRule(kind: .note,   body: "Numbers in formal Taiwanese letters are conventionally written as 國字大寫 (壹貳參) only for legal/contract amounts; ordinary dates may stay in 阿拉伯數字 or 國字小寫 (一二三). Match the source's convention; do not promote to 大寫 unless the source already uses it."),
            ]

        // (manager, en-US) — fixes W22, W28 "Hey" undershoot
        case (.manager, "en-US"), (.manager, "en-GB"):
            return [
                RegisterRule(kind: .use,    body: "Open with \"Hi <Name>,\" or just \"Hi,\" — never \"Hey\" when source register is keigo / 존댓말 / 您."),
                RegisterRule(kind: .avoid,  body: "Slang openers (\"Hey\", \"Yo\", \"What's up\") and ultra-casual sign-offs (\"thx\", \"k\")."),
                RegisterRule(kind: .prefer, body: "\"Could you...\", \"Would it be possible to...\", \"I just wanted to flag...\" over bare imperatives."),
                RegisterRule(kind: .note,   body: "American workplace English to a manager is *direct but warm* — not stiff, not slangy. \"Just FYI\", \"Heads up\", \"Quick question\" are fine. Apologies for delay are normal."),
            ]

        // (parent, ja) — keep the family register intact, block default keigo overshoot
        case (.parent, "ja"):
            return [
                RegisterRule(kind: .use,    body: "Family register: 「お母さん／お父さん」 (or the form the source already uses — kāsan, mama, oyaji, etc.; preserve it)."),
                RegisterRule(kind: .avoid,  body: "敬語 to a parent. 丁寧語 (です・ます) is fine when the source is gentle/considerate; 普通形 is fine when the source is casual. Never 謙譲語."),
                RegisterRule(kind: .avoid,  body: "「お疲れ様です」 to a parent — that's a workplace marker, not family register."),
                RegisterRule(kind: .prefer, body: "Short, warm, particle-rich sentences (〜よ、〜ね、〜から). Family-talk feel."),
            ]

        // ── default ─────────────────────────────────────────────────────
        default:
            return []
        }
    }

    /// Render rules into a `<recipient-spec>` XML-ish block for injection
    /// into the user message, alongside `<conversation-setting>`.
    /// Returns nil when rules is empty (caller skips injection entirely).
    static func formatXML(rules: [RegisterRule], targetTag: String) -> String? {
        guard !rules.isEmpty else { return nil }
        let lines = rules.map { rule in
            switch rule.kind {
            case .use:    return "  - USE: \(rule.body)"
            case .avoid:  return "  - AVOID: \(rule.body)"
            case .prefer: return "  - PREFER: \(rule.body)"
            case .note:   return "  - NOTE: \(rule.body)"
            }
        }.joined(separator: "\n")
        return """
            <recipient-spec lang="\(targetTag)">
            Target-language-specific realization rules for the recipient declared in <conversation-setting>. Treat as hard constraints that override generic register guidance.
            \(lines)
            </recipient-spec>
            """
    }
}
