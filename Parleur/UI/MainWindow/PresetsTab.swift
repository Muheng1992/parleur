import SwiftUI

/// Manage tab for the conversation-setting preset library.
/// Card-based layout — built-in presets and custom presets each get a
/// section card with rows inside; primary CTA (New preset) sits in the
/// custom card header.
struct PresetsTab: View {
    @EnvironmentObject private var library: PresetLibrary

    @State private var editorMode: PresetEditView.Mode?

    var body: some View {
        HTSettingsPage(title: "Presets",
                       subtitle: "Conversation-setting presets shape tone, register, and pronouns. Show in the Quick Switcher (⌘⌃,).") {
            VStack(alignment: .leading, spacing: HT.Space.s4) {
                customSection
                builtinSection
            }
        }
        .sheet(item: Binding<PresetEditModeBox?>(
            get: { editorMode.map(PresetEditModeBox.init) },
            set: { editorMode = $0?.mode }
        )) { box in
            PresetEditView(
                mode: box.mode,
                onSave: { name, instruction in
                    switch box.mode {
                    case .create:
                        library.addCustom(name: name, instruction: instruction)
                    case .edit(let preset):
                        library.updateCustom(id: preset.id, name: name, instruction: instruction)
                    }
                    editorMode = nil
                },
                onCancel: { editorMode = nil }
            )
        }
    }

    // MARK: - Custom

    private var customSection: some View {
        HTCard(padding: HT.Space.s4, radius: HT.Radius.r5) {
            VStack(alignment: .leading, spacing: HT.Space.s3) {
                HStack(alignment: .top, spacing: HT.Space.s3) {
                    iconBlock(symbol: "person.crop.square.badge.plus")
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Custom presets")
                            .htFont(.title3)
                            .foregroundStyle(HT.Colors.fg)
                        Text("Show up alongside built-ins in the Quick Switcher.")
                            .htFont(.callout)
                            .foregroundStyle(HT.Colors.fg3)
                    }
                    Spacer()
                    HTButton.primary("New preset", icon: "plus", size: .small) {
                        editorMode = .create(initialName: "", initialInstruction: "")
                    }
                }

                if library.customPresets.isEmpty {
                    emptyState(message: "No custom presets yet. Hit ‘New preset’, or save the current Quick Switcher (⌘⌃,) setting from its menu.")
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(library.customPresets.enumerated()), id: \.element.id) { index, preset in
                            if index > 0 { Divider().overlay(HT.Colors.line) }
                            customRow(preset)
                        }
                    }
                }
            }
        }
    }

    private func customRow(_ preset: CustomPreset) -> some View {
        HStack(alignment: .top, spacing: HT.Space.s3) {
            VStack(alignment: .leading, spacing: 4) {
                Text(preset.name)
                    .htFont(.headline)
                    .foregroundStyle(HT.Colors.fg)
                Text(preview(preset.instruction))
                    .htFont(.callout)
                    .foregroundStyle(HT.Colors.fg3)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: HT.Space.s3)
            HTButton.normal("Edit", size: .small) {
                editorMode = .edit(preset)
            }
            InlineConfirmButton(
                confirmLabel: "Confirm delete",
                cancelLabel: "Cancel",
                role: .destructive,
                onConfirm: { library.deleteCustom(id: preset.id) }
            ) {
                Text("Delete")
            }
        }
        .padding(.vertical, HT.Space.s3)
    }

    // MARK: - Built-in

    private var builtinSection: some View {
        HTCard(padding: HT.Space.s4, radius: HT.Radius.r5) {
            VStack(alignment: .leading, spacing: HT.Space.s3) {
                HStack(alignment: .top, spacing: HT.Space.s3) {
                    iconBlock(symbol: "books.vertical")
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Built-in presets")
                            .htFont(.title3)
                            .foregroundStyle(HT.Colors.fg)
                        Text("Hide ones you never use; restore them anytime. Cannot be edited.")
                            .htFont(.callout)
                            .foregroundStyle(HT.Colors.fg3)
                    }
                    Spacer()
                    if !library.hiddenBuiltIns.isEmpty {
                        HTButton.normal("Restore all", size: .small) {
                            library.restoreAllBuiltIns()
                        }
                    }
                }

                VStack(spacing: 0) {
                    ForEach(Array(ConversationPreset.allCases.enumerated()), id: \.element) { index, preset in
                        if index > 0 { Divider().overlay(HT.Colors.line) }
                        builtinRow(preset)
                    }
                }
            }
        }
    }

    private func builtinRow(_ preset: ConversationPreset) -> some View {
        let isHidden = library.hiddenBuiltIns.contains(preset.rawValue)
        return HStack(alignment: .top, spacing: HT.Space.s3) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: HT.Space.s2) {
                    Text(preset.displayLabel)
                        .htFont(.headline)
                        .foregroundStyle(isHidden ? HT.Colors.fg3 : HT.Colors.fg)
                    HTCapsule(text: preset.group.rawValue, tone: .neutral)
                }
                Text(preview(preset.instruction))
                    .htFont(.callout)
                    .foregroundStyle(HT.Colors.fg3)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: HT.Space.s3)
            if isHidden {
                HTButton.normal("Restore", size: .small) {
                    library.restoreBuiltIn(preset)
                }
            } else {
                HTButton.ghost("Hide", size: .small) {
                    library.hideBuiltIn(preset)
                }
            }
        }
        .padding(.vertical, HT.Space.s3)
        .opacity(isHidden ? 0.7 : 1)
    }

    // MARK: - Helpers

    private func iconBlock(symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .regular))
            .foregroundStyle(HT.Colors.accent)
            .frame(width: 28, height: 28)
            .background(
                RoundedRectangle(cornerRadius: HT.Radius.r2)
                    .fill(HT.Colors.accentSoft)
            )
    }

    private func emptyState(message: LocalizedStringKey) -> some View {
        HStack {
            Text(message)
                .htFont(.callout)
                .foregroundStyle(HT.Colors.fg3)
            Spacer()
        }
        .padding(HT.Space.s4)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: HT.Radius.r3)
                .fill(HT.Colors.fill2)
        )
    }

    private func preview(_ s: String) -> String {
        let cleaned = s
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.count <= 140 {
            return cleaned
        }
        let idx = cleaned.index(cleaned.startIndex, offsetBy: 140)
        return String(cleaned[..<idx]) + "…"
    }
}

/// Boxed identifiable wrapper for `.sheet(item:)`. Direct `Mode?` doesn't
/// satisfy `Identifiable`, and bridging via a wrapper avoids losing the
/// associated value when the sheet dismisses.
private struct PresetEditModeBox: Identifiable {
    let mode: PresetEditView.Mode
    var id: String {
        switch mode {
        case .create: return "create"
        case .edit(let p): return "edit-\(p.id.uuidString)"
        }
    }
}
