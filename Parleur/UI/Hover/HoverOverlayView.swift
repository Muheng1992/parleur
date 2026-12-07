import SwiftUI

/// Read-only view model that `HoverOverlayWindow` updates as translations
/// progress.
@MainActor
final class HoverOverlayViewModel: ObservableObject {
    enum State: Equatable {
        case loading(sourceSnippet: String, targetLangDisplayName: String)
        case streaming(
            partial: String,
            sourceSnippet: String,
            targetTag: String
        )
        case success(
            translated: String,
            sourceSnippet: String,
            targetTag: String,
            latencyMs: Int?
        )
        case error(message: String)

        /// Tag used to drive the SwiftUI animation modifier. We only want
        /// animation to play on transitions between distinct UI shapes —
        /// not on every streaming delta (which would tween every chunk
        /// and look janky as the panel grows).
        var caseTag: String {
            switch self {
            case .loading: return "loading"
            case .streaming: return "streaming"
            case .success: return "success"
            case .error: return "error"
            }
        }
    }

    @Published var state: State = .loading(sourceSnippet: "", targetLangDisplayName: "")
}

/// Floating translation card. Always-dark surface (regardless of system
/// appearance) so it keeps consistent contrast over arbitrary user content
/// — whatever is underneath.
///
/// Sizing contract: explicit width set here so `NSHostingController` reports a
/// stable `preferredContentSize`. Height grows with content via
/// `.fixedSize(vertical: true)`.
struct HoverOverlayView: View {
    static let contentWidth: CGFloat = 400
    static let maxStreamingTextHeight: CGFloat = 360

    @ObservedObject var model: HoverOverlayViewModel

    var body: some View {
        content
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(width: Self.contentWidth, alignment: .leading)
            .background(background)
            .overlay(
                RoundedRectangle(cornerRadius: HT.Radius.r5)
                    .stroke(HT.Colors.floatLine, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: HT.Radius.r5))
            // Shadow handled by NSPanel.hasShadow = true (window-server level).
            // SwiftUI .shadow() was rendering inside the hosting view's bounds
            // and getting clipped to a rectangle in the corner cutouts —
            // exactly the "grey rectangle behind rounded corners" artefact.
            .fixedSize(horizontal: false, vertical: true)
            .animation(.easeInOut(duration: 0.12), value: model.state.caseTag)
    }

    // MARK: - States

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading(let snippet, let targetLang):
            loadingView(snippet: snippet, targetLang: targetLang)
        case .streaming(let partial, let snippet, let targetTag):
            streamingView(partial: partial, snippet: snippet, targetTag: targetTag)
        case .success(let translated, let snippet, let targetTag, let latencyMs):
            successView(translated: translated, snippet: snippet,
                        targetTag: targetTag, latencyMs: latencyMs)
        case .error(let message):
            errorView(message: message)
        }
    }

    private func loadingView(snippet: String, targetLang: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            popHead(
                lead: "TRANSLATING → \(targetLang.uppercased())",
                tail: AnyView(HTSpinner().frame(width: 9, height: 9)
                    .foregroundStyle(HT.Colors.accent))
            )
            if !snippet.isEmpty {
                Text(snippet)
                    .font(.system(size: 13, design: .serif))
                    .italic()
                    .foregroundStyle(HT.Colors.floatFgMuted)
                    .lineLimit(3)
                    .truncationMode(.tail)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func streamingView(partial: String, snippet: String,
                               targetTag: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            popHead(
                lead: "→ \(shortLangCode(targetTag))",
                tail: AnyView(HTSpinner().frame(width: 9, height: 9)
                    .foregroundStyle(HT.Colors.accent))
            )
            StreamingBody(partial: partial)
        }
    }

    private func successView(translated: String, snippet: String,
                             targetTag: String, latencyMs: Int?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            popHead(
                lead: "→ \(shortLangCode(targetTag))",
                tail: AnyView(
                    HStack(spacing: 6) {
                        if let ms = latencyMs {
                            Text("\(ms)ms")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(HT.Colors.floatFgDim)
                        }
                        Circle()
                            .fill(HT.Colors.accent)
                            .frame(width: 5, height: 5)
                    }
                )
            )
            Text(translated)
                .font(.system(size: 14.5, design: .serif))
                .foregroundStyle(HT.Colors.floatFg)
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func errorView(message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("ERROR")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .tracking(1.6)
                    .foregroundStyle(HT.Colors.err)
                Spacer(minLength: 0)
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(HT.Colors.err)
            }
            Text(message)
                .font(.system(size: 13, design: .serif))
                .foregroundStyle(HT.Colors.floatFg)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Building blocks

    /// Mono-uppercase eyebrow row above the body text. Mirrors
    /// `.translation-popover .pop-head` in landing styles.
    private func popHead(lead: String, tail: AnyView) -> some View {
        HStack(spacing: 0) {
            Text(lead)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .tracking(1.6)
                .foregroundStyle(HT.Colors.floatFgDim)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            tail
        }
    }

    /// Always-dark backing surface. Charcoal `#141413` at ~98% opacity, so a
    /// faint hint of the underlying app shows through at the edges (matches
    /// landing demo's `rgba(20,20,19,0.98)` exactly).
    private var background: some View {
        let isError: Bool
        if case .error = model.state { isError = true } else { isError = false }
        return RoundedRectangle(cornerRadius: HT.Radius.r5)
            .fill(isError ? HT.Colors.floatBgError : HT.Colors.floatBg)
    }

    // MARK: - Helpers

    private func shortLangCode(_ tag: String) -> String {
        // Prefer primary subtag (zh-Hant → ZH, en-US → EN, ja → JA).
        let primary = tag.split(separator: "-").first ?? Substring(tag)
        return String(primary).uppercased()
    }
}

/// Body text for the streaming state. Two modes:
///
///   - **Natural growth** (content height ≤ `maxStreamingTextHeight`):
///     plain `Text` whose vertical size matches its content exactly. The
///     hosting NSPanel resizes via `preferredContentSize` so each new
///     token reveals from the bottom without ever clipping the top.
///
///   - **Cap reached** (content height > `maxStreamingTextHeight`):
///     switch to a `ScrollView` clipped to cap height, with the latest
///     line pinned to the bottom — for very long write-mode runs that
///     would otherwise push the panel past the top of the screen.
///
/// **Why the two-mode design.** The previous single-mode pattern used
/// `.frame(height: min(contentHeight, cap))` on a ScrollView. SwiftUI
/// renders the new (longer) `Text` *before* the `onPreferenceChange`
/// fires the new height — so for one frame the ScrollView's frame is
/// stale and smaller than its content, scrolled to bottom anchor,
/// chopping the first line in half. Splitting into "no scroll until
/// truly needed" keeps the streaming feel jitter-free.
private struct StreamingBody: View {
    let partial: String
    @State private var contentHeight: CGFloat = 0

    private var bodyText: some View {
        Text(partial)
            .font(.system(size: 14.5, design: .serif))
            .foregroundStyle(HT.Colors.floatFg)
            .lineSpacing(3)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                GeometryReader { geo in
                    Color.clear.preference(
                        key: StreamingBodyHeightKey.self,
                        value: geo.size.height
                    )
                }
            )
    }

    var body: some View {
        let cap = HoverOverlayView.maxStreamingTextHeight
        Group {
            if contentHeight > cap {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        bodyText
                        Color.clear.frame(height: 0).id("streamBottom")
                    }
                    .frame(height: cap)
                    .onChange(of: partial) { _ in
                        proxy.scrollTo("streamBottom", anchor: .bottom)
                    }
                }
            } else {
                bodyText
            }
        }
        .onPreferenceChange(StreamingBodyHeightKey.self) { newHeight in
            contentHeight = newHeight
        }
    }
}

private struct StreamingBodyHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Two-arc rotating spinner, stroked in the current foreground colour.
private struct HTSpinner: View {
    @State private var rotate = false
    var body: some View {
        Circle()
            .trim(from: 0, to: 0.3)
            .stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            .overlay(
                Circle()
                    .stroke(style: StrokeStyle(lineWidth: 1.5))
                    .opacity(0.22)
            )
            .rotationEffect(.degrees(rotate ? 360 : 0))
            .animation(.linear(duration: 0.9).repeatForever(autoreverses: false),
                       value: rotate)
            .onAppear { rotate = true }
    }
}
