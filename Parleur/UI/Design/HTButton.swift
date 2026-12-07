import SwiftUI

/// Parleur button. Three variants (default / primary / ghost) and
/// three sizes (small / medium / large), matching `ht-btn` CSS.
///
/// Use the static factory methods for ergonomics:
///
///   HTButton.primary("Continue") { action }
///   HTButton.ghost("Cancel")     { action }
struct HTButton: View {
    enum Variant { case normal, primary, ghost }
    enum Size { case small, medium, large }

    // WHY LocalizedStringKey: literal call sites like `HTButton.primary("Save")`
    // auto-localize via `Localizable.xcstrings` (LocalizedStringKey is
    // ExpressibleByStringLiteral). Callers passing dynamic / already-localized
    // String content can wrap with `LocalizedStringKey(stringValue)`.
    let title: LocalizedStringKey
    var icon: String? = nil
    var variant: Variant = .normal
    var size: Size = .medium
    var isDisabled: Bool = false
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: iconSize, weight: .medium))
                }
                Text(title)
                    .font(.system(size: fontSize, weight: .medium))
            }
            .frame(height: height)
            .padding(.horizontal, hPadding)
            .background(background)
            .foregroundStyle(foreground)
            .overlay(border)
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .htShadow(variant == .ghost ? .sm : .sm)
            .shadow(color: variant == .primary ? Color.black.opacity(isHovering ? 0.35 : 0.25) : .clear,
                    radius: isHovering ? 12 : 8, y: 3)
            .opacity(isDisabled ? 0.45 : 1)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .onHover { isHovering = $0 }
    }

    // MARK: - Style

    private var background: some View {
        Group {
            switch variant {
            case .normal:
                RoundedRectangle(cornerRadius: radius)
                    .fill(isHovering ? HT.Colors.bgHover : HT.Colors.bgRaised)
            case .primary:
                // 單色主按鈕：與背景反相（深色模式白底黑字），hover 稍微提亮。
                RoundedRectangle(cornerRadius: radius)
                    .fill(isHovering ? HT.Colors.accentHover : HT.Colors.accent)
                    .overlay(
                        // top highlight + bottom shade — matches landing primary
                        RoundedRectangle(cornerRadius: radius)
                            .stroke(LinearGradient(
                                colors: [Color.white.opacity(0.32), Color.black.opacity(0.18)],
                                startPoint: .top, endPoint: .bottom), lineWidth: 1)
                            .blendMode(.overlay))
            case .ghost:
                RoundedRectangle(cornerRadius: radius)
                    .fill(isHovering ? HT.Colors.fill : Color.clear)
            }
        }
    }

    private var border: some View {
        RoundedRectangle(cornerRadius: radius)
            .stroke(variant == .normal ? HT.Colors.lineStrong : Color.clear, lineWidth: 1)
    }

    private var foreground: Color {
        switch variant {
        case .primary: return HT.Colors.accentFg
        default:       return HT.Colors.fg
        }
    }

    private var height: CGFloat {
        switch size {
        case .small:  return 22
        case .medium: return 26
        case .large:  return 30
        }
    }

    private var fontSize: CGFloat {
        switch size {
        case .small:  return 11
        case .medium: return 12
        case .large:  return 13
        }
    }

    private var iconSize: CGFloat { fontSize + 1 }

    private var hPadding: CGFloat {
        switch size {
        case .small:  return 10
        case .medium: return 12
        case .large:  return 16
        }
    }

    private var radius: CGFloat {
        size == .small ? 5 : HT.Radius.r2
    }

    // MARK: - Factories

    static func primary(_ title: LocalizedStringKey, icon: String? = nil,
                        size: Size = .medium,
                        disabled: Bool = false,
                        action: @escaping () -> Void) -> HTButton {
        HTButton(title: title, icon: icon, variant: .primary, size: size,
                 isDisabled: disabled, action: action)
    }

    static func normal(_ title: LocalizedStringKey, icon: String? = nil,
                       size: Size = .medium,
                       disabled: Bool = false,
                       action: @escaping () -> Void) -> HTButton {
        HTButton(title: title, icon: icon, variant: .normal, size: size,
                 isDisabled: disabled, action: action)
    }

    static func ghost(_ title: LocalizedStringKey, icon: String? = nil,
                      size: Size = .medium,
                      disabled: Bool = false,
                      action: @escaping () -> Void) -> HTButton {
        HTButton(title: title, icon: icon, variant: .ghost, size: size,
                 isDisabled: disabled, action: action)
    }
}
