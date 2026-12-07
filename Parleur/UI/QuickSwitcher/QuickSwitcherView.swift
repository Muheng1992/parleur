import SwiftUI

/// Floating panel content for the ⌘⌃, quick switcher.
///
/// Binds directly to `AppSettings` so every change is persisted immediately
/// — matches the panel's stated contract ("Changes apply immediately") and
/// keeps there being a single source of truth (no draft/commit dance).
///
/// Sections:
/// 1. Language targets (write / read) with a Swap.
/// 2. Conversation setting — a single dropdown menu (Recent · Built-in ·
///    Custom + Save / Manage actions) that writes into the editable text
///    field. The text field binds directly to `settings.conversationSetting`,
///    which every write-mode translation picks up inside its user message.
struct QuickSwitcherView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var library: PresetLibrary

    var onClose: () -> Void

    /// Shows the inline "name your preset" form when the user picks
    /// "Save as preset…" or resolves a pending switch via "Save as…".
    /// Lives here (not as a SwiftUI `.sheet`) because the panel is a
    /// non-activating NSPanel that closes on resignKey — a sheet would
    /// steal key focus and trigger the panel-close observer, dismissing
    /// both immediately. Same reason rules out NSAlert for the pending
    /// switch confirm — it is rendered inline as `pendingActionRow`.
    @State private var savingPreset = false
    @State private var newPresetName = ""

    /// Set when the user attempts to switch preset (or hit Clear) while
    /// the current text is an unsaved Custom. The action is held until
    /// the user resolves it via the inline pending row (Save as / Discard
    /// / Cancel). Stays nil in the common path where there is nothing to
    /// lose.
    @State private var pendingAction: PendingAction? = nil

    private enum PendingAction: Equatable {
        case applyPreset(String)
        case clear
    }

    var body: some View {
        VStack(alignment: .leading, spacing: HT.Space.s4) {
            header

            VStack(spacing: HT.Space.s2) {
                languageRow(
                    icon: "pencil",
                    title: "Write target",
                    subtitle: "Used by ⌘⇧T",
                    selection: $settings.targetTag
                )

                swapButton

                languageRow(
                    icon: "eye",
                    title: "Read target",
                    subtitle: "Used by hover (⌃⌥)",
                    selection: $settings.readTargetTag
                )
            }

            divider

            conversationSection

            footer
        }
        .padding(HT.Space.s5)
        .frame(width: 460)
        .background(HT.Colors.bgRaised)
        .overlay(
            RoundedRectangle(cornerRadius: HT.Radius.r5)
                .stroke(HT.Colors.line, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: HT.Radius.r5))
        // Shadow drawn at NSPanel level (panel.hasShadow = true). Inline
        // SwiftUI shadow modifiers were getting rectangle-clipped to the
        // hosting view's bounds and showing through the corner cutouts.
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: HT.Space.s2) {
            Image(systemName: "globe")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(HT.Colors.accent)
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: HT.Radius.r2)
                        .fill(HT.Colors.accentSoft)
                )
            VStack(alignment: .leading, spacing: 0) {
                Text("Quick switch")
                    .htFont(.headline)
                    .foregroundStyle(HT.Colors.fg)
                Text("Changes apply immediately")
                    .htFont(.caption)
                    .foregroundStyle(HT.Colors.fg3)
            }
            Spacer()
        }
    }

    // MARK: - Language row

    private func languageRow(
        icon: String,
        title: String,
        subtitle: String,
        selection: Binding<String>
    ) -> some View {
        HStack(spacing: HT.Space.s3) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundStyle(HT.Colors.fg3)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .htFont(.subhead)
                    .foregroundStyle(HT.Colors.fg)
                Text(subtitle)
                    .htFont(.caption)
                    .foregroundStyle(HT.Colors.fg3)
            }
            Spacer()
            Picker("", selection: selection) {
                ForEach(LanguageCatalog.allTags, id: \.self) { tag in
                    Text(LanguageCatalog.displayName(for: tag)).tag(tag)
                }
            }
            .labelsHidden()
            .frame(maxWidth: 180)
        }
        .padding(.horizontal, HT.Space.s3)
        .padding(.vertical, HT.Space.s2)
        .background(
            RoundedRectangle(cornerRadius: HT.Radius.r3)
                .fill(HT.Colors.bgSunken)
        )
    }

    private var swapButton: some View {
        HStack {
            Spacer()
            Button {
                let oldWrite = settings.targetTag
                settings.targetTag = settings.readTargetTag
                settings.readTargetTag = oldWrite
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 10, weight: .medium))
                    Text("Swap")
                        .htFont(.caption)
                }
                .foregroundStyle(HT.Colors.accent)
                .padding(.horizontal, HT.Space.s3)
                .padding(.vertical, 4)
                .background(
                    Capsule().fill(HT.Colors.accentSoft)
                )
            }
            .buttonStyle(.plain)
            Spacer()
        }
    }

    // MARK: - Conversation section

    private var conversationSection: some View {
        VStack(alignment: .leading, spacing: HT.Space.s3) {
            HStack(spacing: HT.Space.s2) {
                Image(systemName: "person.2.wave.2")
                    .font(.system(size: 11))
                    .foregroundStyle(HT.Colors.fg3)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Conversation setting")
                        .htFont(.subhead)
                        .foregroundStyle(HT.Colors.fg)
                    Text("Used by ⌘⇧T")
                        .htFont(.caption)
                        .foregroundStyle(HT.Colors.fg3)
                }
                Spacer()
                if !settings.conversationSetting.isEmpty {
                    Text("ACTIVE")
                        .htFont(.caption)
                        .foregroundStyle(HT.Colors.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(HT.Colors.accentSoft))
                }
            }

            HStack(spacing: HT.Space.s2) {
                presetMenu
                Spacer()
                if canSaveCurrent && !savingPreset {
                    saveAsButton
                }
                clearButton
            }

            if pendingAction != nil && !savingPreset {
                pendingActionRow
            }

            TextEditor(text: $settings.conversationSetting)
                .font(.system(size: 12))
                .foregroundStyle(HT.Colors.fg)
                .scrollContentBackground(.hidden)
                .padding(HT.Space.s2)
                .frame(minHeight: 80, maxHeight: 140)
                .background(
                    RoundedRectangle(cornerRadius: HT.Radius.r3)
                        .fill(HT.Colors.bgSunken)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: HT.Radius.r3)
                        .stroke(HT.Colors.line, lineWidth: 1)
                )
                .overlay(alignment: .topLeading) {
                    if settings.conversationSetting.isEmpty {
                        Text("No setting. Pick a preset above or type your own.")
                            .font(.system(size: 12))
                            .foregroundStyle(HT.Colors.fg3)
                            .padding(HT.Space.s3)
                            .allowsHitTesting(false)
                    }
                }

            if savingPreset {
                saveNewPresetRow
            }
        }
    }

    // MARK: - Preset menu

    private var presetMenu: some View {
        Menu {
            // Recent — most-recently-used preset ids that still resolve.
            // Hidden when nothing has been used yet, to avoid an empty
            // section in the menu.
            let recent = library.recentTopIDs(limit: 3)
            if !recent.isEmpty {
                Section("Recent") {
                    ForEach(recent, id: \.self) { id in
                        if let name = library.displayName(forID: id) {
                            Button(name) { requestApplyPreset(id) }
                        }
                    }
                }
            }

            // Built-in, grouped. Hidden built-ins are filtered out via
            // visibleBuiltIns; an entire group hides if the user hid
            // every preset in it.
            let visible = library.visibleBuiltIns
            if !visible.isEmpty {
                ForEach(ConversationPreset.Group.allCases, id: \.self) { group in
                    let items = visible.filter { $0.group == group }
                    if !items.isEmpty {
                        Section(group.rawValue) {
                            ForEach(items) { preset in
                                Button(preset.displayLabel) {
                                    requestApplyPreset(PresetLibrary.builtinID(preset))
                                }
                            }
                        }
                    }
                }
            }

            if !library.customPresets.isEmpty {
                Section("My presets") {
                    ForEach(library.customPresets) { preset in
                        Button(preset.name) {
                            requestApplyPreset(PresetLibrary.customID(preset.id))
                        }
                    }
                }
            }

            Divider()

            // "Save as preset…" is surfaced as a top-level button next to
            // the menu trigger when canSaveCurrent — keeping a duplicate
            // entry in the menu makes the same action discoverable through
            // two paths and confuses where the form opens.

            Button {
                openManagePresets()
            } label: {
                Label("Manage presets…", systemImage: "slider.horizontal.3")
            }
        } label: {
            HStack(spacing: 6) {
                Text("Preset:")
                    .htFont(.caption)
                    .foregroundStyle(HT.Colors.fg3)
                Text(library.activeLabel(forInstruction: settings.conversationSetting))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(HT.Colors.fg)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(HT.Colors.fg3)
            }
            .padding(.horizontal, HT.Space.s3)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: HT.Radius.r3)
                    .fill(HT.Colors.bgSunken)
            )
            .overlay(
                RoundedRectangle(cornerRadius: HT.Radius.r3)
                    .stroke(HT.Colors.line, lineWidth: 1)
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    // MARK: - Conversation section buttons

    private var saveAsButton: some View {
        Button {
            startSavePreset()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 10, weight: .medium))
                Text("Save as preset…")
                    .htFont(.caption)
            }
            .foregroundStyle(HT.Colors.accentFg)
            .padding(.horizontal, HT.Space.s3)
            .padding(.vertical, 5)
            .background(Capsule().fill(HT.Colors.accent))
        }
        .buttonStyle(.plain)
    }

    private var clearButton: some View {
        Button {
            requestClear()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "xmark.circle")
                    .font(.system(size: 10))
                Text("Clear")
                    .htFont(.caption)
            }
            .foregroundStyle(HT.Colors.fg3)
            .padding(.horizontal, HT.Space.s3)
            .padding(.vertical, 5)
            .background(
                Capsule().stroke(HT.Colors.line, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(settings.conversationSetting.isEmpty)
        .opacity(settings.conversationSetting.isEmpty ? 0.5 : 1)
    }

    /// Inline guard rendered between the preset row and the editor when a
    /// switch / clear was attempted with unsaved Custom edits. NSAlert /
    /// SwiftUI sheet are off the table here — they would resign-key the
    /// non-activating panel and dismiss both modal and panel together.
    private var pendingActionRow: some View {
        HStack(spacing: HT.Space.s2) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(HT.Colors.warn)
            Text("Unsaved edits will be lost.")
                .htFont(.caption)
                .foregroundStyle(HT.Colors.fg)
            Spacer()
            Button("Save as…") { startSavePreset() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(HT.Colors.controlTint)
            Button("Discard") { executePendingAction() }
                .controlSize(.small)
            Button("Cancel") { pendingAction = nil }
                .controlSize(.small)
        }
        .padding(HT.Space.s2)
        .background(
            RoundedRectangle(cornerRadius: HT.Radius.r3)
                .fill(HT.Colors.warnSoft)
        )
    }

    private var canSaveCurrent: Bool {
        let trimmed = settings.conversationSetting.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        // No point letting the user save a duplicate of an existing preset
        // — silently noop is more confusing than just disabling the entry.
        return library.matchID(forInstruction: trimmed) == nil
    }

    private func applyPresetID(_ id: String) {
        guard let instruction = library.instruction(forID: id) else { return }
        settings.conversationSetting = instruction
        library.recordUsage(forID: id)
    }

    /// Picking a preset overwrites `settings.conversationSetting`, so when
    /// the user has unsaved Custom edits we hold the request as
    /// `pendingAction` and surface the inline confirm row instead of
    /// silently nuking their work.
    private func requestApplyPreset(_ id: String) {
        if canSaveCurrent {
            pendingAction = .applyPreset(id)
        } else {
            applyPresetID(id)
        }
    }

    /// Clear behaves the same as switching preset for data-loss purposes —
    /// it also wipes `conversationSetting`, so it goes through the same
    /// pending-row gate.
    private func requestClear() {
        if canSaveCurrent {
            pendingAction = .clear
        } else {
            settings.conversationSetting = ""
        }
    }

    private func executePendingAction() {
        guard let action = pendingAction else { return }
        pendingAction = nil
        switch action {
        case .applyPreset(let id): applyPresetID(id)
        case .clear: settings.conversationSetting = ""
        }
    }

    // MARK: - Save inline form

    private var saveNewPresetRow: some View {
        HStack(spacing: HT.Space.s2) {
            TextField("Preset name", text: $newPresetName)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    if !newPresetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        commitNewPreset()
                    }
                }

            Button("Save") {
                commitNewPreset()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .tint(HT.Colors.controlTint)
            .disabled(newPresetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            Button("Cancel") {
                cancelSavePreset()
            }
            .controlSize(.small)
        }
        .padding(HT.Space.s2)
        .background(
            RoundedRectangle(cornerRadius: HT.Radius.r3)
                .fill(HT.Colors.accentSoft)
        )
    }

    private func startSavePreset() {
        savingPreset = true
        newPresetName = ""
    }

    private func cancelSavePreset() {
        savingPreset = false
        newPresetName = ""
    }

    private func commitNewPreset() {
        let trimmedName = newPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        let preset = library.addCustom(
            name: trimmedName,
            instruction: settings.conversationSetting
        )
        // Stamp usage so the freshly-created preset shows up in Recent
        // immediately — feels weird to save and not see it surface.
        library.recordUsage(forID: PresetLibrary.customID(preset.id))
        savingPreset = false
        newPresetName = ""
        // If the save was opened from the pending row to free up a switch,
        // run that switch now. No-op when this was a plain Save as.
        executePendingAction()
    }

    // MARK: - Manage entry

    private func openManagePresets() {
        // Close the panel first so focus returns to the user's app, then
        // promote the main window. Doing it in this order avoids the
        // panel briefly stealing key from the main window we just opened.
        onClose()
        Task { @MainActor in
            AppDelegate.shared?.showMainWindow(tab: .presets)
        }
    }

    // MARK: - Footer / chrome

    private var divider: some View {
        Rectangle()
            .fill(HT.Colors.line)
            .frame(height: 1)
            .padding(.vertical, HT.Space.s1)
    }

    private var footer: some View {
        HStack(spacing: HT.Space.s2) {
            Text("Press")
                .htFont(.caption)
                .foregroundStyle(HT.Colors.fg3)
            HTKbd(text: "esc", size: .small)
            Text("to close")
                .htFont(.caption)
                .foregroundStyle(HT.Colors.fg3)
            Spacer()
            Button("Done", action: onClose)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(HT.Colors.controlTint)
        }
    }
}
