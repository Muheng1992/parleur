import AppKit
import Foundation

// WHY: KeyboardShortcuts package 不支援 Fn 作為 modifier，所以這層自己做 ——
// 用 NSEvent.flagsChanged 全域監聽，靠 .function flag 邊緣偵測 down/up。
// AI-INVARIANT: 這個 monitor 需要 Accessibility 權限。沒授權時
// addGlobalMonitorForEvents 會靜默不 fire；caller 應該在 onPress 完全
// 沒被呼叫時引導使用者去開權限。

@MainActor
final class FnKeyMonitor {
    /// 按下 Fn 時觸發。caller 通常在這裡 start 錄音。
    var onPress: () -> Void
    /// 放開 Fn 時觸發。caller 通常在這裡 stop 錄音 + 走後續流水線。
    var onRelease: () -> Void

    private var globalMonitor: Any?
    private var localMonitor: Any?
    /// 上一個 flagsChanged 事件裡 Fn 是否按下。用來邊緣偵測——flagsChanged
    /// 對任何 modifier 變化都會 fire（包含 Shift、Cmd 等），我們得自己判斷
    /// 「這次的事件代表 Fn 變了沒」。
    private var lastFnPressed: Bool = false
    /// 是否目前已 install monitor。`start()` 重入安全。
    private(set) var isRunning: Bool = false

    init(onPress: @escaping () -> Void = {}, onRelease: @escaping () -> Void = {}) {
        self.onPress = onPress
        self.onRelease = onRelease
    }

    deinit {
        if let g = globalMonitor { NSEvent.removeMonitor(g) }
        if let l = localMonitor { NSEvent.removeMonitor(l) }
    }

    /// Install global + local flagsChanged monitor。需要 Accessibility 權限
    /// 才會真的收到事件——權限沒給的話這裡不會 throw，但 onPress 永遠不 fire。
    func start() {
        guard !isRunning else { return }
        isRunning = true
        lastFnPressed = false

        // WHY 同時裝 global + local：global monitor 在「自家 app 不在前景」時
        // 收事件，local 在「自家 app 前景時」收。兩者互斥；少裝一個會在某種
        // 場景下沒反應。
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handle(event: event)
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            // local monitor 拿到事件之後要原樣 return —— 不攔，讓 OS 跟其他
            // app 也能正常處理 Fn（很多筆電 Fn 還會切 brightness / volume）。
            Task { @MainActor [weak self] in
                self?.handle(event: event)
            }
            return event
        }
    }

    func stop() {
        if let g = globalMonitor { NSEvent.removeMonitor(g) }
        if let l = localMonitor { NSEvent.removeMonitor(l) }
        globalMonitor = nil
        localMonitor = nil
        isRunning = false
        // WHY: stop() 中途若 Fn 還按著，要讓 controller 視為釋放——避免錄音
        // 卡在 recording 狀態。
        if lastFnPressed {
            lastFnPressed = false
            onRelease()
        }
    }

    // MARK: - Internal

    private func handle(event: NSEvent) {
        let pressedNow = event.modifierFlags.contains(.function)
        guard pressedNow != lastFnPressed else { return }
        lastFnPressed = pressedNow
        if pressedNow {
            onPress()
        } else {
            onRelease()
        }
    }
}
