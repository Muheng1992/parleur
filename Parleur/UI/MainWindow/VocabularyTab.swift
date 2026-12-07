import SwiftUI

// CONTEXT: Vocabulary tab. User-authored rules that fire when matched
// keywords appear. Official packs apply silently in the background — not
// surfaced here to keep the page focused on the user's own work. The
// store + matcher plumbing remains so a future admin page can re-expose
// them without re-architecting.

struct VocabularyTab: View {
    @StateObject private var store = CustomTriggerStore.shared
    @State private var selectedTag: String = "zh-Hant"
    @State private var editing: CustomTrigger?
    @State private var creating: Bool = false

    private let supportedTags: [(tag: String, display: String)] = [
        ("zh-Hant", "Chinese (Traditional)"),
        ("ja",      "Japanese"),
        ("ko",      "Korean"),
        ("en-US",   "English (US)"),
    ]

    var body: some View {
        HTSettingsPage(title: "Vocabulary",
                       subtitle: "Custom rules fire when your text contains a matching keyword. Useful for brand names that should stay in English, or any in-house term you want rendered consistently.") {
            VStack(alignment: .leading, spacing: HT.Space.s4) {
                languagePicker
                rulesCard
            }
        }
        .sheet(item: $editing) { entry in
            VocabEditSheet(initial: entry, save: { name, keywords, body, enabled in
                store.update(id: entry.id, name: name, keywords: keywords, body: body, enabled: enabled)
                editing = nil
            }, cancel: { editing = nil })
        }
        .sheet(isPresented: $creating) {
            VocabEditSheet(
                initial: CustomTrigger(name: "", targetTag: selectedTag, keywords: [], body: ""),
                save: { name, keywords, body, _ in
                    store.add(name: name, targetTag: selectedTag, keywords: keywords, body: body)
                    creating = false
                },
                cancel: { creating = false }
            )
        }
    }

    // MARK: - Language picker

    private var languagePicker: some View {
        HTSettingsCard(
            title: "Target language",
            description: "Rules apply only when rewriting into the selected language.",
            icon: "globe"
        ) {
            Picker("", selection: $selectedTag) {
                ForEach(supportedTags, id: \.tag) { entry in
                    Text(LocalizedStringKey(entry.display)).tag(entry.tag)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: 280, alignment: .leading)
        }
    }

    // MARK: - Rules

    private var rulesCard: some View {
        let entries = store.customs.filter { $0.targetTag == selectedTag }
        return HTCard(padding: HT.Space.s4, radius: HT.Radius.r5) {
            VStack(alignment: .leading, spacing: HT.Space.s3) {
                HStack(alignment: .top, spacing: HT.Space.s3) {
                    Image(systemName: "character.book.closed")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(HT.Colors.accent)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: HT.Radius.r2)
                                .fill(HT.Colors.accentSoft)
                        )
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Your rules")
                            .htFont(.title3)
                            .foregroundStyle(HT.Colors.fg)
                        Text("Stored on this Mac only — not synced to the cloud.")
                            .htFont(.callout)
                            .foregroundStyle(HT.Colors.fg3)
                    }
                    Spacer()
                    HTButton.primary("Add rule", icon: "plus", size: .small) {
                        creating = true
                    }
                }

                if entries.isEmpty {
                    emptyState
                } else {
                    VStack(spacing: HT.Space.s2) {
                        ForEach(entries) { entry in
                            customRow(entry)
                        }
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: HT.Space.s3) {
            ZStack {
                Circle().fill(HT.Colors.accentSoft).frame(width: 64, height: 64)
                Image(systemName: "character.book.closed")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(HT.Colors.accent)
            }
            VStack(spacing: HT.Space.s1) {
                Text("No rules yet for this language")
                    .htFont(.headline)
                    .foregroundStyle(HT.Colors.fg)
                Text("Hit ‘Add rule’ to author one — e.g. brand names you always want kept in English, or industry-specific terms.")
                    .htFont(.callout)
                    .foregroundStyle(HT.Colors.fg3)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
            }
        }
        .padding(.vertical, HT.Space.s5)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func customRow(_ entry: CustomTrigger) -> some View {
        HStack(alignment: .center, spacing: HT.Space.s3) {
            VStack(alignment: .leading, spacing: 4) {
                let label: Text = entry.name.isEmpty
                    ? Text("Untitled")
                    : Text(verbatim: entry.name)
                label
                    .htFont(.headline)
                    .foregroundStyle(entry.enabled ? HT.Colors.fg : HT.Colors.fg3)
                Text(keywordPreview(entry.keywords))
                    .htFont(.callout)
                    .foregroundStyle(HT.Colors.fg3)
                    .lineLimit(2)
            }
            Spacer(minLength: HT.Space.s3)
            HTToggleSwitch(
                isOn: Binding(
                    get: { entry.enabled },
                    set: { newVal in
                        store.update(id: entry.id, name: entry.name, keywords: entry.keywords, body: entry.body, enabled: newVal)
                    }
                ),
                tint: .accent)
            HTButton.normal("Edit", size: .small) { editing = entry }
            InlineConfirmButton(
                confirmLabel: "Delete?",
                cancelLabel: "Cancel",
                role: .destructive,
                onConfirm: { store.delete(id: entry.id) }
            ) { Text("Delete") }
        }
        .padding(HT.Space.s3)
        .background(
            RoundedRectangle(cornerRadius: HT.Radius.r3)
                .fill(HT.Colors.fill2)
        )
    }

    private func keywordPreview(_ keywords: [String]) -> String {
        let trimmed = keywords.prefix(3).map { kw in
            "\"" + kw.replacingOccurrences(of: "\n", with: "↵") + "\""
        }.joined(separator: ", ")
        if keywords.count > 3 {
            let extra = keywords.count - 3
            let suffix = String(localized: "+\(extra) more")
            return trimmed + " · " + suffix
        }
        return trimmed.isEmpty
            ? String(localized: "(no keywords)")
            : trimmed
    }
}

// MARK: - Edit sheet (unchanged from previous)

private struct VocabEditSheet: View {
    let initial: CustomTrigger
    let save: (_ name: String, _ keywords: [String], _ body: String, _ enabled: Bool) -> Void
    let cancel: () -> Void

    @State private var name: String
    @State private var keywordsText: String
    @State private var ruleBody: String
    @State private var enabled: Bool

    init(initial: CustomTrigger,
         save: @escaping (_ name: String, _ keywords: [String], _ body: String, _ enabled: Bool) -> Void,
         cancel: @escaping () -> Void) {
        self.initial = initial
        self.save = save
        self.cancel = cancel
        _name = State(initialValue: initial.name)
        _keywordsText = State(initialValue: initial.keywords.joined(separator: "\n"))
        _ruleBody = State(initialValue: initial.body)
        _enabled = State(initialValue: initial.enabled)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: HT.Space.s3) {
            let titleKey: LocalizedStringKey = initial.name.isEmpty ? "New rule" : "Edit rule"
            Text(titleKey)
                .htFont(.title3)
                .foregroundStyle(HT.Colors.fg)

            field("Name") {
                TextField("e.g. Brand keep-in-English", text: $name)
                    .textFieldStyle(.roundedBorder)
            }

            field("Keywords (one per line)") {
                TextEditor(text: $keywordsText)
                    .font(.system(size: 12).monospaced())
                    .frame(minHeight: 80, maxHeight: 120)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(HT.Colors.line))
            }

            field("Rule body (what the model sees when a keyword fires)") {
                TextEditor(text: $ruleBody)
                    .font(.system(size: 12))
                    .frame(minHeight: 120, maxHeight: 240)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(HT.Colors.line))
            }

            Toggle("Enabled", isOn: $enabled)
                .toggleStyle(.switch)

            HStack {
                Spacer()
                HTButton.normal("Cancel", size: .medium, action: cancel)
                HTButton.primary("Save", size: .medium) {
                    let keywords = keywordsText
                        .split(whereSeparator: { $0 == "\n" })
                        .map { String($0).trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                    save(name, keywords, ruleBody, enabled)
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || keywordsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(HT.Space.s4)
        .frame(width: 540)
    }

    @ViewBuilder
    private func field<Content: View>(_ label: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .htFont(.caption)
                .foregroundStyle(HT.Colors.fg2)
            content()
        }
    }
}
