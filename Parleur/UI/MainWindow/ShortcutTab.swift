import SwiftUI

struct ShortcutTab: View {
    var body: some View {
        HTSettingsPage(title: "Shortcuts",
                       subtitle: "Three keyboard shortcuts. They're fixed — chosen so they don't collide with common Mac hotkeys.") {
            VStack(alignment: .leading, spacing: HT.Space.s4) {
                ShortcutCard(
                    icon: "square.and.pencil",
                    title: "Write mode",
                    description: "Select text in any editable field, then press to rewrite it in your target language. If nothing is selected, the whole field is rewritten.",
                    keys: ["⌘", "⇧", "T"]
                )
                ShortcutCard(
                    icon: "hand.point.up.left",
                    title: "Read mode (hover)",
                    description: "Hold Control + Option and point at any paragraph on screen to see it in your language. Release to dismiss.",
                    keys: ["⌃", "⌥"]
                )
                ShortcutCard(
                    icon: "rectangle.split.3x1",
                    title: "Quick language switcher",
                    description: "A floating panel for changing the write / read target languages without leaving your current app. Esc or click outside to dismiss.",
                    keys: ["⌘", "⌃", ","]
                )
            }
        }
    }
}

private struct ShortcutCard: View {
    let icon: String
    let title: LocalizedStringKey
    let description: LocalizedStringKey
    let keys: [String]

    var body: some View {
        HTSettingsCard(title: title, description: description, icon: icon) {
            HStack(spacing: 4) {
                ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                    HTKbd(text: key, size: .medium)
                }
                Spacer()
            }
        }
    }
}
