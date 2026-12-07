import SwiftUI

/// Rectangular card surface with a soft top-down lift and hover response.
/// Use as the container for any grouped content — settings sections,
/// popover bodies, rows of fields. The subtle gradient + hover-state
/// kills the "flat block on flat block" stack feeling.
struct HTCard<Content: View>: View {
    var padding: CGFloat = HT.Space.s4
    var radius: CGFloat = HT.Radius.r4
    @ViewBuilder let content: () -> Content

    @State private var hovering = false

    var body: some View {
        content()
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: radius)
                    .fill(LinearGradient(
                        colors: [
                            HT.Colors.bgRaised,
                            HT.Colors.bgRaised.opacity(0.78)
                        ],
                        startPoint: .top, endPoint: .bottom))
                    .htShadow(hovering ? .md : .sm)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius)
                    .stroke(hovering ? HT.Colors.lineStrong : HT.Colors.line, lineWidth: 1)
            )
            .scaleEffect(hovering ? 1.005 : 1.0)
            .animation(.easeOut(duration: 0.18), value: hovering)
            .onHover { hovering = $0 }
    }
}

/// Headline gradient text — blue → cyan → off-white for warmth on dark.
/// Use for `largeTitle` / `display` slots where the page wants a hero feel.
struct HTGradientText: View {
    let text: LocalizedStringKey
    var style: HT.Typography = .largeTitle

    var body: some View {
        Text(text)
            .htFont(style)
            .foregroundStyle(LinearGradient(
                colors: [
                    HT.Colors.fg,
                    HT.Colors.fg.opacity(0.72)
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

/// Reveal — `.onAppear` driven fade-up animation. Apply with `.htReveal()`
/// to any view; pass `delay` (in seconds) to stagger sibling cards.
struct HTRevealModifier: ViewModifier {
    var delay: Double = 0
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .opacity(visible ? 1 : 0)
            .offset(y: visible ? 0 : 14)
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    withAnimation(.easeOut(duration: 0.55)) {
                        visible = true
                    }
                }
            }
    }
}

extension View {
    func htReveal(delay: Double = 0) -> some View {
        modifier(HTRevealModifier(delay: delay))
    }
}

/// Animated number ticker — counts from 0 → target over `duration`.
/// Used in the dashboard's metric strip; gives the values a "just landed"
/// feel instead of being there from the first frame.
struct HTCountUp: View {
    let target: Int
    var duration: Double = 1.0
    var prefix: String = ""
    var suffix: String = ""
    var formatter: (Int) -> String = { String($0) }

    @State private var current: Double = 0
    @State private var didStart = false

    var body: some View {
        Text(verbatim: prefix + formatter(Int(current.rounded())) + suffix)
            .monospacedDigit()
            .onAppear {
                guard !didStart else { return }
                didStart = true
                withAnimation(.easeOut(duration: duration)) {
                    current = Double(target)
                }
            }
    }
}

/// Parleur app icon as a SwiftUI image, with optional breathing animation
/// for "alive" placements (sidebar header, hero, empty states). Halo glow
/// scales with size so the visual reads at any dimension.
struct BrandMark: View {
    var size: CGFloat = 64
    /// When true, scale + glow gently pulse — use sparingly to avoid
    /// distracting from real content. Off by default.
    var animated: Bool = false

    @State private var pulse = false

    var body: some View {
        ZStack {
            // Halo behind the icon — reads as if the icon's own light bleeds
            // out. Only renders when animated, otherwise the static icon's
            // built-in halo is enough.
            if animated {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color.white.opacity(0.22),
                                Color.white.opacity(0.0)
                            ],
                            center: .center,
                            startRadius: 0,
                            endRadius: size * 0.85
                        )
                    )
                    .frame(width: size * 1.6, height: size * 1.6)
                    .scaleEffect(pulse ? 1.08 : 0.94)
                    .opacity(pulse ? 0.95 : 0.55)
                    .blur(radius: size * 0.18)
                    .animation(.easeInOut(duration: 4).repeatForever(autoreverses: true),
                               value: pulse)
            }
            Image("BrandMark")
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
                .scaleEffect(animated && pulse ? 1.02 : 1)
                .animation(.easeInOut(duration: 4).repeatForever(autoreverses: true),
                           value: pulse)
        }
        .onAppear { if animated { pulse = true } }
    }
}

/// One opinionated settings card: title + one-line description + control(s).
/// The trailing closure is for the controls (picker, toggle, button row).
/// Replaces dense `Form { Section { ... } }` rows that look like macOS
/// System Settings circa 2014 — Linear/Cron-style alternative.
///
/// `tint` rotates which accent the icon block uses so a column of cards
/// isn't four identical blue squares — small chromatic break that lets
/// the eye land. Default is the brand blue.
struct HTSettingsCard<Trailing: View>: View {
    let title: LocalizedStringKey
    var description: LocalizedStringKey? = nil
    var icon: String? = nil
    var tint: HT.Tint = .blue
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HTCard(padding: HT.Space.s4, radius: HT.Radius.r5) {
            VStack(alignment: .leading, spacing: HT.Space.s3) {
                HStack(alignment: .top, spacing: HT.Space.s3) {
                    if let icon {
                        Image(systemName: icon)
                            .font(.system(size: 16, weight: .regular))
                            .foregroundStyle(tint.color)
                            .frame(width: 28, height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: HT.Radius.r2)
                                    .fill(tint.soft)
                            )
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title)
                            .htFont(.title3)
                            .foregroundStyle(HT.Colors.fg)
                        if let description {
                            Text(description)
                                .htFont(.callout)
                                .foregroundStyle(HT.Colors.fg3)
                                .lineSpacing(HT.Typography.callout.lineSpacing)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
                trailing()
            }
        }
    }
}

/// Convenience for a settings page wrapper: scrollable, max-width capped,
/// big top-of-page title block. Title uses the polyphonic gradient and
/// content fades up on appear.
struct HTSettingsPage<Content: View>: View {
    let title: LocalizedStringKey
    var subtitle: LocalizedStringKey? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HT.Space.s5) {
                VStack(alignment: .leading, spacing: HT.Space.s2) {
                    HTGradientText(text: title, style: .largeTitle)
                    if let subtitle {
                        Text(subtitle)
                            .htFont(.body)
                            .foregroundStyle(HT.Colors.fg2)
                            .lineSpacing(HT.Typography.body.lineSpacing)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .htReveal()

                content()
                    .htReveal(delay: 0.10)
            }
            .padding(.horizontal, HT.Space.s6)
            .padding(.vertical, HT.Space.s5)
            .frame(maxWidth: 920, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollContentBackground(.hidden)
    }
}

// MARK: - Capsule tag

/// Small uppercase pill used for status / semantic tags.
struct HTCapsule: View {
    enum Tone { case neutral, ok, warn, err, info, accent }

    let text: String
    var tone: Tone = .neutral

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.4)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .foregroundStyle(foreground)
            .background(
                Capsule().fill(background)
            )
    }

    private var foreground: Color {
        switch tone {
        case .neutral: return HT.Colors.fg2
        case .ok:      return HT.Colors.ok
        case .warn:    return HT.Colors.warn
        case .err:     return HT.Colors.err
        case .info:    return HT.Colors.info
        case .accent:  return HT.Colors.accent
        }
    }

    private var background: Color {
        switch tone {
        case .neutral: return HT.Colors.fill
        case .ok:      return HT.Colors.okSoft
        case .warn:    return HT.Colors.warnSoft
        case .err:     return HT.Colors.errSoft
        case .info:    return HT.Colors.infoSoft
        case .accent:  return HT.Colors.accentSoft
        }
    }
}

// MARK: - Keyboard shortcut key

/// Single keycap rendered like a physical key. Compose multiple to show a
/// shortcut: `HStack(spacing: 3) { HTKbd("⌘"); HTKbd("⇧"); HTKbd("T") }`.
struct HTKbd: View {
    let text: String
    var size: Size = .medium

    enum Size { case small, medium }

    var body: some View {
        Text(text)
            .font(.system(size: size == .small ? 9 : 11, weight: .medium))
            .foregroundStyle(HT.Colors.fg)
            .frame(minWidth: size == .small ? 16 : 20,
                   minHeight: size == .small ? 16 : 20)
            .padding(.horizontal, size == .small ? 3 : 5)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(HT.Colors.bgRaised)
                    .htShadow(.sm)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(HT.Colors.line, lineWidth: 1)
            )
    }
}

// MARK: - Segmented control

/// Horizontally-laid out 2-4 choice segmented control, styled like macOS
/// `NSSegmentedControl` but drawn in the HT visual language.
struct HTSegmented<Tag: Hashable>: View {
    let options: [(tag: Tag, label: String)]
    @Binding var selection: Tag

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.tag) { option in
                Button {
                    selection = option.tag
                } label: {
                    Text(option.label)
                        .font(.system(size: 11.5, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                        .padding(.horizontal, 10)
                        .foregroundStyle(selection == option.tag ? HT.Colors.fg : HT.Colors.fg2)
                        .background(
                            RoundedRectangle(cornerRadius: 5)
                                .fill(selection == option.tag ? HT.Colors.bgRaised : Color.clear)
                                .htShadow(selection == option.tag ? .sm : .sm)
                                .opacity(selection == option.tag ? 1 : 0)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(HT.Colors.fill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(HT.Colors.line, lineWidth: 1)
        )
    }
}

// MARK: - Toggle switch

/// Pill-shaped toggle. 開啟時軌道為中灰（controlTint），白色圓鈕在深淺模式都看得到。
struct HTToggleSwitch: View {
    @Binding var isOn: Bool
    var tint: Tint = .ok

    enum Tint { case ok, accent }

    var body: some View {
        Button {
            withAnimation(.easeOut(duration: 0.18)) { isOn.toggle() }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? tintColor : HT.Colors.lineStrong)
                    .frame(width: 32, height: 20)
                Circle()
                    .fill(Color.white)
                    .frame(width: 16, height: 16)
                    .shadow(color: .black.opacity(0.2), radius: 1, y: 1)
                    .padding(2)
            }
        }
        .buttonStyle(.plain)
    }

    private var tintColor: Color {
        HT.Colors.controlTint
    }
}

// MARK: - Text input

struct HTTextField: View {
    @Binding var text: String
    var placeholder: String = ""
    var isSecure: Bool = false
    var size: Size = .medium

    enum Size { case medium, large }

    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if isSecure {
                SecureField(placeholder, text: $text)
            } else {
                TextField(placeholder, text: $text)
            }
        }
        .textFieldStyle(.plain)
        .font(.system(size: size == .large ? 13 : 12))
        .foregroundStyle(HT.Colors.fg)
        .frame(height: size == .large ? 30 : 26)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: HT.Radius.r2)
                .fill(HT.Colors.bgRaised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: HT.Radius.r2)
                .stroke(focused ? HT.Colors.accent : HT.Colors.lineStrong, lineWidth: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: HT.Radius.r2)
                .stroke(HT.Colors.accentSoft, lineWidth: focused ? 3 : 0)
                .padding(-2)
                .allowsHitTesting(false)
        )
        .focused($focused)
    }
}
