import SwiftUI

/// Modal sheet body for creating or editing a custom preset. Used by
/// `PresetsTab` (sheet) and the Quick Switcher save flow doesn't reach
/// here — the inline save flow takes only a name and reuses the current
/// `conversationSetting` as the body.
struct PresetEditView: View {
    enum Mode {
        /// Pre-fills name + instruction. Empty strings allowed.
        case create(initialName: String, initialInstruction: String)
        case edit(CustomPreset)
    }

    let mode: Mode
    let onSave: (String, String) -> Void
    let onCancel: () -> Void

    @State private var name: String
    @State private var instruction: String

    init(mode: Mode, onSave: @escaping (String, String) -> Void, onCancel: @escaping () -> Void) {
        self.mode = mode
        self.onSave = onSave
        self.onCancel = onCancel
        switch mode {
        case .create(let n, let i):
            _name = State(initialValue: n)
            _instruction = State(initialValue: i)
        case .edit(let p):
            _name = State(initialValue: p.name)
            _instruction = State(initialValue: p.instruction)
        }
    }

    private var titleKey: LocalizedStringKey {
        switch mode {
        case .create: return "New preset"
        case .edit:   return "Edit preset"
        }
    }

    private var canSave: Bool {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let i = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        return !n.isEmpty && !i.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack {
                Text(titleKey)
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            Divider()

            // Body
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Name")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("e.g. PM standup tone", text: $name)
                        .textFieldStyle(.roundedBorder)
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Instruction")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("Describes the recipient + tone. The LLM writes in this register.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                    }
                    TextEditor(text: $instruction)
                        .font(.system(size: 12))
                        .frame(minHeight: 180)
                        .padding(8)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color(nsColor: .textBackgroundColor))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                        )
                }
            }
            .padding(20)

            Divider()

            // Footer
            HStack {
                Spacer()
                Button("Cancel") {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)
                Button("Save") {
                    onSave(name, instruction)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .frame(width: 520, height: 420)
    }
}
