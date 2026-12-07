import Foundation

/// Preset library for the write-mode conversation setting picker.
///
/// ## Design principles
///
/// 1. **Describe relationship / situation, NOT target-language grammar.**
///    A preset never says "use 您 in Chinese" or "use keigo in Japanese".
///    Modern native usage is subtler than textbook rules (台灣的 Slack 對
///    主管很少用「您」; Japanese IT culture has softened keigo; LINE with
///    family uses nothing like book language). Let the LLM decide
///    realization — it knows the target language's lived register better
///    than we can encode.
///
/// 2. **Pair each preset with anti-rigidity language.** Phrases like
///    "the way people actually talk", "not textbook", "not stiff" push the
///    model away from over-formal outputs that sound mechanical.
///
/// 3. **One preset button = one instruction blob, insertion only.** Tapping
///    a preset overwrites the editable field in the UI. The field is the
///    single source of truth; presets are just starting points the user
///    can keep, edit, or discard.
enum ConversationPreset: String, CaseIterable, Identifiable {
    case intimate
    case family
    case friend
    case group
    case colleague
    case junior
    case manager
    case teacher
    case senior
    case parent
    case client
    case formalLetter

    var id: String { rawValue }

    /// Group label shown in the picker panel.
    enum Group: String, CaseIterable {
        case personal = "Personal"
        case work = "Work"
        case respectful = "Respectful"
        case formal = "Formal"
    }

    /// Short label shown on the button.
    var displayLabel: String {
        switch self {
        case .intimate:     return "Partner"
        case .family:       return "Family"
        case .friend:       return "Friend"
        case .group:        return "Group"
        case .colleague:    return "Colleague"
        case .junior:       return "Junior"
        case .manager:      return "Manager"
        case .teacher:      return "Teacher"
        case .senior:       return "Senior"
        case .parent:       return "Parent"
        case .client:       return "Client"
        case .formalLetter: return "Formal letter"
        }
    }

    var group: Group {
        switch self {
        case .intimate, .family, .friend, .group:
            return .personal
        case .colleague, .junior:
            return .work
        case .manager, .teacher, .senior, .parent:
            return .respectful
        case .client, .formalLetter:
            return .formal
        }
    }

    /// The instruction text that fills the editable field when the user
    /// taps this preset. This is what the LLM ultimately sees inside
    /// `<conversation-setting>` tags.
    var instruction: String {
        switch self {
        case .intimate:
            return """
            Recipient: a close intimate — your partner, spouse, or best friend.
            Tone: warm, casual, emotionally open. The way close intimates actually \
            message each other in the target language's culture — not textbook, not \
            formal. Terms of endearment acceptable where natural. Match the source's \
            emotional temperature closely.
            """
        case .family:
            return """
            Recipient: a family member (sibling, cousin, relative close in age).
            Tone: everyday family talk in the target language. Casual and warm, \
            the way family members actually write to each other on messaging apps \
            — not formal, not stilted. Feel free to use short sentences, inside \
            references, and light interjections.
            """
        case .friend:
            return """
            Recipient: a good friend — someone you hang out with regularly.
            Tone: relaxed peer-to-peer conversation in the target language's \
            everyday casual register. Use natural contractions, casual particles / \
            fillers / interjections where appropriate. Err toward more casual when \
            uncertain. Playful is welcome if the source supports it.
            """
        case .group:
            return """
            Recipient: a multi-person group chat (friends, club, shared interest).
            Tone: conversational casual but neutral — audience is mixed so avoid \
            assumptions about any one person's gender or relationship to you. \
            Not as intimate as a one-on-one with a close friend, but not formal.
            """
        case .colleague:
            return """
            Recipient: a colleague or internal teammate — someone you work with \
            regularly.
            Tone: professional-conversational. Polite and clear, the way a \
            competent professional writes on Slack / internal email. Neither \
            overly formal nor casual-slangy. Get to the point without being curt.
            """
        case .junior:
            return """
            Recipient: a direct report, junior colleague, or mentee.
            Tone: friendly, clear, encouraging. The way a decent manager or \
            mentor writes to someone they're working with closely — warm, \
            specific, not condescending, not stiff. Casual where natural.
            """
        case .manager:
            return """
            Recipient: your direct manager or supervisor at work.
            Tone: respectful but natural — the way a competent professional \
            writes to their boss in everyday work channels (Slack, internal \
            email). Not stiff, not obsequious, not overly honorific. Match how \
            people actually talk to their boss in the target language's culture, \
            not a textbook formal version.
            """
        case .teacher:
            return """
            Recipient: a teacher, professor, or mentor you're learning from or \
            have learned from.
            Tone: respectful and considered, but natural — the way a thoughtful \
            student messages a teacher they know, not like a formal letter. Show \
            recognition of their role without sounding rigid.
            """
        case .senior:
            return """
            Recipient: a senior colleague or respected elder in your field \
            (前輩 / 先輩 / dàn / senpai-equivalent) — not your direct manager.
            Tone: respectful and attentive, but conversational. Show deference \
            naturally without sounding formal or stiff. The way you'd actually \
            message someone more experienced than you whose judgment you value.
            """
        case .parent:
            return """
            Recipient: a parent or elder family member.
            Tone: warm and everyday. The way family members actually talk to \
            their parents in the target language — neither overly formal nor \
            strangely casual. Family register, not textbook respect. Natural \
            to use simple words, short sentences, and common expressions.
            """
        case .client:
            return """
            Recipient: an external client, customer, or business contact.
            Tone: professional and polished, but human. The way a competent \
            account manager or professional writes to a client they have a \
            working relationship with — polite, clear, complete, but not \
            stiff or over-formal. Avoid slang but don't overcompensate with \
            archaic formality.
            """
        case .formalLetter:
            return """
            Recipient: formal correspondence — an official letter, legal / \
            regulatory document, or highly formal external communication.
            Tone: the highest appropriate formal register in the target \
            language. Complete sentences, formal salutations and closings \
            where conventional. No contractions, slang, or casual fillers. \
            When uncertain between formality levels, prefer MORE formal.
            """
        }
    }

}
