import AppKit
import SwiftUI
import Combine

// WHY: 仿 HoverOverlayWindow 的模式 —— borderless NSPanel 配
// .nonactivatingPanel + .floating level，浮在任何 app 上層而不偷焦。
// 內容更簡單：紅點 + level bar + "Recording…" 文字。

@MainActor
final class RecordingPanelWindow {
    private let panel: NSPanel
    private let viewModel = RecordingPanelViewModel()

    init() {
        let vm = viewModel
        let settings = AppSettings.shared
        let root = AppearanceHost(settings) { RecordingPanelView(model: vm) }
        let controller = TransparentHostingController(rootView: root)
        if #available(macOS 14.0, *) {
            controller.sizingOptions = [.preferredContentSize]
        }

        let panel = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: RecordingPanelView.contentWidth, height: 80),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hasShadow = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .ignoresCycle,
            .transient
        ]
        panel.contentViewController = controller
        panel.isReleasedWhenClosed = false
        controller.view.wantsLayer = true
        controller.view.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView?.wantsLayer = true
        panel.contentView?.layer?.backgroundColor = NSColor.clear.cgColor
        self.panel = panel
    }

    // MARK: - API

    func show() {
        viewModel.state = .recording
        viewModel.level = 0
        repositionAndShow()
    }

    /// 切到「處理中」（轉文字 / 翻譯），紅點換成 spinner。
    func showProcessing() {
        viewModel.state = .processing
        repositionAndShow()
    }

    func updateLevel(_ level: Float) {
        viewModel.level = level
    }

    func hide() {
        panel.orderOut(nil)
    }

    var isVisible: Bool { panel.isVisible }

    // MARK: - Internal

    private func repositionAndShow() {
        // 算 panel size。第一次 show 時 preferredContentSize 還沒穩定，先用
        // contentWidth + 估的高度（~64pt）。
        var size = panel.contentViewController?.preferredContentSize ?? .zero
        if size.width < 1 || size.height < 1 {
            size = NSSize(width: RecordingPanelView.contentWidth, height: 64)
        }

        // 出現位置：螢幕中央偏下 1/4 處——使用者注意力一般在中上，這樣
        // 不擋他們在看的東西，但夠醒目。
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else {
            panel.orderFrontRegardless()
            return
        }
        let x = visible.midX - size.width / 2
        let y = visible.minY + visible.height * 0.18
        panel.setFrame(CGRect(x: x, y: y, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }
}

@MainActor
final class RecordingPanelViewModel: ObservableObject {
    enum State {
        case recording
        case processing
    }
    @Published var state: State = .recording
    @Published var level: Float = 0
}

struct RecordingPanelView: View {
    static let contentWidth: CGFloat = 240

    @ObservedObject var model: RecordingPanelViewModel

    var body: some View {
        HStack(spacing: 12) {
            indicator
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                levelBar
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: Self.contentWidth, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color.black.opacity(0.86))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        )
        .fixedSize(horizontal: false, vertical: true)
    }

    private var label: String {
        switch model.state {
        case .recording: return "Recording…"
        case .processing: return "Translating…"
        }
    }

    @ViewBuilder
    private var indicator: some View {
        switch model.state {
        case .recording:
            // 白點脈動（單色系統，不用紅色）。WHY 用 .symbolEffect: macOS 14+ 有 internal 動畫，
            // 不用 timer 也省 CPU。下沉到 fallback 用 opacity animation。
            Circle()
                .fill(Color.white)
                .frame(width: 12, height: 12)
                .modifier(PulseModifier())
        case .processing:
            ProgressView()
                .controlSize(.small)
                .progressViewStyle(.circular)
                .tint(.white)
                .frame(width: 16, height: 16)
        }
    }

    @ViewBuilder
    private var levelBar: some View {
        switch model.state {
        case .recording:
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.white.opacity(0.16))
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.white.opacity(0.85))
                        .frame(width: geo.size.width * CGFloat(min(max(model.level, 0), 1)))
                        .animation(.linear(duration: 0.05), value: model.level)
                }
            }
            .frame(height: 4)
        case .processing:
            // 處理階段不顯示 level——錄音已停。
            Color.clear.frame(height: 4)
        }
    }
}

/// 簡單的紅點脈動。SwiftUI 原生 .opacity animation 即可，不靠 SF Symbols。
private struct PulseModifier: ViewModifier {
    @State private var pulsing = false
    func body(content: Content) -> some View {
        content
            .opacity(pulsing ? 0.55 : 1.0)
            .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: pulsing)
            .onAppear { pulsing = true }
    }
}
