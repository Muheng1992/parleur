import SwiftUI
import AppKit

/// Design tokens ported from `design-ref/project/tokens.css`.
///
/// All colors are approximate sRGB conversions of the source `oklch(...)` values.
/// Light/dark variants use `NSColor` dynamic providers so SwiftUI picks the
/// right one automatically from the current appearance (controlled by the
/// system or `AppearanceOverride`).
enum HT {
    // MARK: - Colors

    enum Colors {
        // Surfaces — warm-navy dark mode (lifted off pitch-black so the
        // chrome doesn't read as cold/sterile), with a cream off-white
        // mirror in light mode. The deeper bg is still the icon's halo
        // playing-field; the brighter card surfaces give clear elevation
        // without losing the night vibe.
        //
        // Bumped from the original `#05060A / #0E1220` ladder to add
        // chromatic warmth — the midnight reads less like ink, more like
        // late dusk.
        //
        // 2026-12：深色模式由深藍（#0A1126 系）改為中性黑灰階，搭配
        // `heroHalo` 的黑色漸層。卡片仍比底色亮一階，維持層次。
        static let bg        = dyn(light: 0xFAFAFA, dark: 0x0A0A0A)
        static let bgRaised  = dyn(light: 0xFFFFFF, dark: 0x171717)  // elevated surface
        static let bgSunken  = dyn(light: 0xF4F4F4, dark: 0x050505)  // chrome
        static let bgHover   = dyn(light: 0xEDEDED, dark: 0x242424)

        // Foreground / text — pure neutral. Dark fg matches landing fg/fg-muted/fg-dim.
        static let fg        = dyn(light: 0x0A0A0A, dark: 0xFAFAFA)
        static let fg2       = dynAlpha(light: 0x000000, alphaLight: 0.72,
                                        dark:  0xFFFFFF, alphaDark:  0.72)
        static let fg3       = dynAlpha(light: 0x000000, alphaLight: 0.55,
                                        dark:  0xFFFFFF, alphaDark:  0.55)
        static let fg4       = dynAlpha(light: 0x000000, alphaLight: 0.38,
                                        dark:  0xFFFFFF, alphaDark:  0.38)

        // Lines / dividers — match landing's `--line` (8% white) /
        // `--line-strong` (14% white), inverted on light.
        static let line        = dynAlpha(light: 0x000000, alphaLight: 0.08,
                                          dark:  0xFFFFFF, alphaDark:  0.08)
        static let lineStrong  = dynAlpha(light: 0x000000, alphaLight: 0.14,
                                          dark:  0xFFFFFF, alphaDark:  0.14)

        // Fills — translucent overlay-style, like landing's `rgba(255,255,255,0.04)`
        // chip fills.
        static let fill   = dynAlpha(light: 0x000000, alphaLight: 0.05,
                                     dark:  0xFFFFFF, alphaDark:  0.06)
        static let fill2  = dynAlpha(light: 0x000000, alphaLight: 0.04,
                                     dark:  0xFFFFFF, alphaDark:  0.04)

        // Accent — 單色系統：深色模式是白、淺色模式是黑（與背景反相）。
        // 整個 App 只用黑 / 灰 / 白，不使用任何彩度色。
        static let accent       = dyn(light: 0x0A0A0A, dark: 0xF5F5F5)
        static let accentHover  = dyn(light: 0x262626, dark: 0xFFFFFF)
        static let accentFg     = dyn(light: 0xFFFFFF, dark: 0x0A0A0A)
        static let accentSoft   = dynAlpha(light: 0x000000, alphaLight: 0.07,
                                           dark:  0xFFFFFF, alphaDark:  0.10)

        // 次要強調：原本是珊瑚 / 青 / 紫，改成不同明度的灰，
        // 保留層次但沒有彩度。
        static let accentWarm   = dyn(light: 0x525252, dark: 0xA3A3A3)
        static let accentInfo   = dyn(light: 0x404040, dark: 0xD4D4D4)
        static let accentMagic  = dyn(light: 0x737373, dark: 0x8A8A8A)

        /// 系統控制項（Toggle、Slider、ProgressView）的 tint：中灰，
        /// 開啟狀態的 Toggle 在深色模式下才不會白底白鈕看不見。
        static let controlTint  = dyn(light: 0x404040, dark: 0x8A8A8A)

        // ---- Floating surfaces (hover overlay, toast) ----
        //
        // Adaptive (light + dark) floating surfaces (hover popover / toast).
        // Dark-mode bg is near-black to match the app's black theme.
        static let floatBg       = dyn(light: 0xFFFFFF, dark: 0x0C0C0C)
        static let floatBgError  = dyn(light: 0xEDEDED, dark: 0x1F1F1F)
        static let floatFg       = dyn(light: 0x0A0A0A, dark: 0xFAFAFA)
        static let floatFgMuted  = dynAlpha(light: 0x000000, alphaLight: 0.55,
                                            dark:  0xFFFFFF, alphaDark:  0.55)
        static let floatFgDim    = dynAlpha(light: 0x000000, alphaLight: 0.42,
                                            dark:  0xFFFFFF, alphaDark:  0.38)
        static let floatLine     = dynAlpha(light: 0x000000, alphaLight: 0.10,
                                            dark:  0xFFFFFF, alphaDark:  0.14)
        static let floatChip     = dynAlpha(light: 0x000000, alphaLight: 0.04,
                                            dark:  0xFFFFFF, alphaDark:  0.06)

        // Semantic — 也是灰階。狀態靠圖示（✓ / ! / ✕）與文字區分，
        // 明度由高到低：err（最醒目）> ok > info > warn。
        static let ok       = dyn(light: 0x262626, dark: 0xE5E5E5)
        static let okSoft   = dynAlpha(light: 0x000000, alphaLight: 0.07,
                                       dark: 0xFFFFFF, alphaDark: 0.10)
        static let warn     = dyn(light: 0x525252, dark: 0xB3B3B3)
        static let warnSoft = dynAlpha(light: 0x000000, alphaLight: 0.06,
                                       dark: 0xFFFFFF, alphaDark: 0.08)
        static let err      = dyn(light: 0x000000, dark: 0xFFFFFF)
        static let errSoft  = dynAlpha(light: 0x000000, alphaLight: 0.10,
                                       dark: 0xFFFFFF, alphaDark: 0.14)
        static let info     = dyn(light: 0x404040, dark: 0xCCCCCC)
        static let infoSoft = dynAlpha(light: 0x000000, alphaLight: 0.06,
                                       dark: 0xFFFFFF, alphaDark: 0.08)

        // Helpers -------------------------------------------------------

        private static func dyn(light: UInt32, dark: UInt32) -> Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
                return Self.ns(hex: hex, alpha: 1)
            })
        }

        private static func dynAlpha(light: UInt32, alphaLight: CGFloat,
                                     dark: UInt32, alphaDark: CGFloat) -> Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return Self.ns(hex: isDark ? dark : light, alpha: isDark ? alphaDark : alphaLight)
            })
        }

        private static func ns(hex: UInt32, alpha: CGFloat) -> NSColor {
            let r = CGFloat((hex >> 16) & 0xFF) / 255
            let g = CGFloat((hex >> 8)  & 0xFF) / 255
            let b = CGFloat(hex & 0xFF) / 255
            return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
        }
    }

    // MARK: - Typography
    //
    // Sizes, weights, letter spacing follow tokens.css .t-* classes.

    enum Typography {
        case display, largeTitle, title1, title2, title3
        case headline, body, callout, subhead
        case footnote, caption, caption2, mono

        var font: Font {
            switch self {
            case .display:    return .system(size: 36, weight: .semibold)
            case .largeTitle: return .system(size: 32, weight: .semibold)
            case .title1:     return .system(size: 26, weight: .semibold)
            case .title2:     return .system(size: 20, weight: .semibold)
            case .title3:     return .system(size: 17, weight: .semibold)
            case .headline:   return .system(size: 14, weight: .semibold)
            case .body:       return .system(size: 15, weight: .regular)
            case .callout:    return .system(size: 13, weight: .regular)
            case .subhead:    return .system(size: 13, weight: .medium)
            case .footnote:   return .system(size: 12, weight: .regular)
            case .caption:    return .system(size: 12, weight: .regular)
            case .caption2:   return .system(size: 11, weight: .medium)
            case .mono:       return .system(size: 12, weight: .regular, design: .monospaced)
            }
        }

        /// Approximate SwiftUI letter-spacing (Kerning). Tightened tracking
        /// for big sizes (Linear/Raycast-style) — relaxed at body size.
        var tracking: CGFloat {
            switch self {
            case .display:    return -0.84
            case .largeTitle: return -0.74
            case .title1:     return -0.50
            case .title2:     return -0.30
            case .title3:     return -0.17
            case .headline:   return -0.04
            case .caption:    return 0.12
            case .caption2:   return 0.22
            default:          return 0
            }
        }

        /// Suggested line spacing for body / lede text. macOS default leading
        /// is too tight for the new bigger body sizes.
        var lineSpacing: CGFloat {
            switch self {
            case .body, .callout: return 3
            case .display, .largeTitle, .title1: return 2
            default: return 0
            }
        }
    }

    // MARK: - Spacing
    //
    // Step scale tuned for the modern card-based layouts: more whitespace
    // at every step compared to the legacy 4/8/12/16 ladder so the new
    // 14-15pt body and 26-32pt titles have room to breathe.

    enum Space {
        static let s1: CGFloat = 4
        static let s2: CGFloat = 8
        static let s3: CGFloat = 14
        static let s4: CGFloat = 20
        static let s5: CGFloat = 28
        static let s6: CGFloat = 36
        static let s7: CGFloat = 48
        static let s8: CGFloat = 64
        static let s9: CGFloat = 80
    }

    // MARK: - Radii

    enum Radius {
        static let r1: CGFloat = 4
        static let r2: CGFloat = 8
        static let r3: CGFloat = 10
        static let r4: CGFloat = 12
        static let r5: CGFloat = 16
        static let r6: CGFloat = 20
        static let r7: CGFloat = 28
    }

    // MARK: - Shadows

    /// Paper-style soft shadows. Stack two `shadow(...)` modifiers to get
    /// the same layered look as CSS `box-shadow` with multiple offsets.
    enum Shadow {
        static let smNear: (color: Color, radius: CGFloat, y: CGFloat) =
            (Color.black.opacity(0.06), 2, 1)
        static let smFar: (color: Color, radius: CGFloat, y: CGFloat) =
            (Color.black.opacity(0.04), 1, 1)

        static let mdNear: (color: Color, radius: CGFloat, y: CGFloat) =
            (Color.black.opacity(0.08), 14, 4)
        static let mdFar: (color: Color, radius: CGFloat, y: CGFloat) =
            (Color.black.opacity(0.04), 4, 2)

        static let lgNear: (color: Color, radius: CGFloat, y: CGFloat) =
            (Color.black.opacity(0.16), 48, 18)
        static let lgFar: (color: Color, radius: CGFloat, y: CGFloat) =
            (Color.black.opacity(0.06), 16, 6)

        static let xlNear: (color: Color, radius: CGFloat, y: CGFloat) =
            (Color.black.opacity(0.22), 80, 28)
        static let xlFar: (color: Color, radius: CGFloat, y: CGFloat) =
            (Color.black.opacity(0.08), 24, 10)
    }
}

// MARK: - View helpers

extension View {
    /// Apply a two-layer shadow matching the design token `Shadow.<size>`.
    func htShadow(_ size: HTShadowSize) -> some View {
        let (near, far): ((Color, CGFloat, CGFloat), (Color, CGFloat, CGFloat))
        switch size {
        case .sm: near = HT.Shadow.smNear; far = HT.Shadow.smFar
        case .md: near = HT.Shadow.mdNear; far = HT.Shadow.mdFar
        case .lg: near = HT.Shadow.lgNear; far = HT.Shadow.lgFar
        case .xl: near = HT.Shadow.xlNear; far = HT.Shadow.xlFar
        }
        return self
            .shadow(color: near.0, radius: near.1, x: 0, y: near.2)
            .shadow(color: far.0, radius: far.1, x: 0, y: far.2)
    }

    func htFont(_ style: HT.Typography) -> some View {
        self.font(style.font).tracking(style.tracking)
    }
}

enum HTShadowSize { case sm, md, lg, xl }

extension HT {
    /// Card-level icon tint. 名稱沿用舊版，但全部對應到灰階 token。
    enum Tint {
        case blue, cyan, violet, warm, mint

        var color: Color {
            switch self {
            case .blue:   return HT.Colors.accent
            case .cyan:   return HT.Colors.accentInfo
            case .violet: return HT.Colors.accentMagic
            case .warm:   return HT.Colors.accentWarm
            case .mint:   return HT.Colors.ok
            }
        }

        var soft: Color {
            switch self {
            case .blue:   return HT.Colors.accentSoft
            case .cyan:   return HT.Colors.accentInfo.opacity(0.16)
            case .violet: return HT.Colors.accentMagic.opacity(0.18)
            case .warm:   return HT.Colors.accentWarm.opacity(0.16)
            case .mint:   return HT.Colors.okSoft
            }
        }
    }

    /// Marquee rim — 灰階漸層邊框（亮 → 暗），用在重點卡片。
    static var iridescentStroke: AnyShapeStyle {
        AnyShapeStyle(LinearGradient(
            colors: [
                Colors.fg.opacity(0.35),
                Colors.fg.opacity(0.12),
                Colors.fg.opacity(0.25)
            ],
            startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

// MARK: - Hero halo background
//
// 視窗層級的背景（`.background(HT.heroHalo)`）。深色模式是由上往下、
// 深灰到純黑的漸層，左上角一圈很淡的白光緩慢漂移（14 秒一個週期），
// 再疊一層極淡的雜訊顆粒，避免大面積漸層看起來太平。
// 淺色模式則是同樣結構的淺灰漸層。
extension HT {
    static var heroHalo: some View {
        AnimatedHeroHalo()
    }
}

private struct AnimatedHeroHalo: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var phase = false

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        ZStack {
            // 主漸層：上方略亮 → 下方最深。
            LinearGradient(
                colors: isDark
                    ? [Color(white: 0.11), Color(white: 0.05), Color.black]
                    : [Color(white: 0.99), Color(white: 0.96), Color(white: 0.93)],
                startPoint: .top,
                endPoint: .bottom
            )

            // 左上角柔光，緩慢漂移。
            RadialGradient(
                colors: [(isDark ? Color.white : Color.black).opacity(isDark ? 0.07 : 0.03),
                         Color.clear],
                center: UnitPoint(x: phase ? 0.12 : 0.02, y: phase ? -0.02 : -0.10),
                startRadius: 0, endRadius: phase ? 620 : 540
            )

            // 右下角再壓暗一點，讓漸層有收尾。
            RadialGradient(
                colors: [Color.black.opacity(isDark ? 0.45 : 0.04), Color.clear],
                center: UnitPoint(x: 0.96, y: 1.06),
                startRadius: 0, endRadius: 420
            )

            // Grain — subtle SVG noise overlay so the gradient isn't flat.
            GrainOverlay()
                .opacity(isDark ? 0.04 : 0.03)
                .blendMode(.overlay)
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 14).repeatForever(autoreverses: true),
                   value: phase)
        .onAppear { phase = true }
    }
}

/// Tiled SVG noise — single 200×200 turbulence pattern repeated across
/// the surface. NSImage(data:) caches the rasterised bitmap so the
/// repeated tiling is cheap.
private struct GrainOverlay: View {
    var body: some View {
        Image(nsImage: Self.tile)
            .resizable(resizingMode: .tile)
    }

    private static let tile: NSImage = {
        let svg = """
        <svg xmlns='http://www.w3.org/2000/svg' width='200' height='200'>
        <filter id='n'>
        <feTurbulence type='fractalNoise' baseFrequency='0.9' numOctaves='2' stitchTiles='stitch'/>
        <feColorMatrix values='0 0 0 0 1  0 0 0 0 1  0 0 0 0 1  0 0 0 0.7 0'/>
        </filter>
        <rect width='100%' height='100%' filter='url(#n)'/>
        </svg>
        """
        if let data = svg.data(using: .utf8), let image = NSImage(data: data) {
            return image
        }
        return NSImage(size: NSSize(width: 1, height: 1))
    }()
}
