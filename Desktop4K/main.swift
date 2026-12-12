// 固定 4K 的独立菜单栏入口。无需辅助功能，也不控制 UU 的登录、音量和连接。
import AppKit
import CoreGraphics

private let originalID = "com.corndog.uudisplay"
private let profile = DeviceConfig(name: "Desktop 4K", kind: .computer, width: 3840, height: 2160)
private let modeKey = "removeWhenIdle"
private func originalRunning() -> Bool {
    !NSRunningApplication.runningApplications(withBundleIdentifier: originalID).isEmpty
}

if CommandLine.arguments.contains("--check") {
    print("original=\(originalRunning()) overlay=\(UUMonitor.overlayPresent())")
    for id in DisplayManager.onlineDisplays() {
        if let mode = CGDisplayCopyDisplayMode(id) {
            print("display #\(id) virtual=\(DisplayManager.isVirtual(id)) main=\(CGDisplayIsMain(id) != 0) pixels=\(mode.pixelWidth)x\(mode.pixelHeight) UI=\(mode.width)x\(mode.height)")
        }
    }
    exit(0)
}

@MainActor final class Desktop: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let display = DisplayManager()
    private var policy = ScreenPolicy(pinned: !UserDefaults.standard.bool(forKey: modeKey))
    private var session = UUConnectionState()
    private var timer: Timer?
    private var item: NSStatusItem!
    private var readyAfter: TimeInterval?
    private var started = false
    private var quitting = false
    private var finished = false
    private var status = "正在检查显示器"
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func report(_ text: String, badge: String = "4K") {
        guard status != text || item.button?.title != badge else { return }
        status = text
        item.button?.title = badge
        item.button?.toolTip = "UU 伴侣 4K · " + text
    }

    private func tick() {
        guard !quitting else { return }
        if !started {
            // 不能接管别的进程持有的 CGVirtualDisplay。给旧屏下线和 WindowServer 收尾留时间。
            if originalRunning() || DisplayManager.onlineDisplays().contains(where: DisplayManager.isVirtual) {
                readyAfter = now + 4
                report("等待原版伴侣完全退出，当前屏幕保持不变", badge: "4K…")
                return
            }
            if let readyAfter, now < readyAfter {
                report("等待旧屏幕下线", badge: "4K…")
                return
            }
            started = true
            _ = ConfigStore.shared
            display.recoverIfNeeded()
        }
        if originalRunning() {
            report("原版伴侣也在运行，请退出原版", badge: "4K!")
            return
        }
        if display.wedged {
            report("系统显示服务无响应，已暂停操作", badge: "4K!")
            return
        }
        if !policy.pinned {
            _ = session.update(overlay: UUMonitor.overlayPresent(), controllers: nil,
                               now: Date(timeIntervalSinceReferenceDate: now))
        }
        switch policy.update(now: now, connected: session.connected) {
        case .create: display.create(profile)
        case .remove: display.remove()
        case nil: break
        }
        if let end = policy.deadline {
            report("重连保留中，剩余 \(max(0, Int(ceil(end - now)))) 秒")
        } else if !policy.wanted {
            report("按需模式 · 等待 UU 连接")
        } else if let id = display.ownedDisplayID, let mode = CGDisplayCopyDisplayMode(id), CGDisplayIsOnline(id) != 0 {
            let main = CGDisplayIsMain(id) != 0 ? "主屏" : "扩展屏"
            report("#\(id) · \(mode.pixelWidth)×\(mode.pixelHeight) · 桌面 \(mode.width)×\(mode.height) · \(main)")
        } else if display.creationFailed {
            report("创建失败，请查看 UUDisplay4K.log", badge: "4K!")
        } else {
            report("正在准备 4K 虚拟屏", badge: "4K…")
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle: status, action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        func add(_ text: String, _ selector: Selector, checked: Bool = false) {
            let button = menu.addItem(withTitle: text, action: selector, keyEquivalent: "")
            button.target = self
            button.state = checked ? .on : .off
        }
        add("常驻 4K HiDPI（推荐）", #selector(pin), checked: policy.pinned)
        add("按需创建，断开后保留 30 秒", #selector(automatic), checked: !policy.pinned)
        menu.addItem(.separator())
        add("恢复远程声音…", #selector(reconnect))
        menu.addItem(.separator())
        add("退出并移除 4K 虚拟屏…", #selector(quit))
    }

    private func setPinned(_ value: Bool) {
        guard policy.pinned != value else { return }
        policy.pinned = value
        session = UUConnectionState()
        UserDefaults.standard.set(!value, forKey: modeKey)
        tick()
    }
    @objc private func pin() { setPinned(true) }
    @objc private func automatic() { setPinned(false) }
    @objc private func reconnect() {
        let alert = NSAlert()
        if !started || originalRunning() || display.wedged || display.creationFailed {
            alert.messageText = "虚拟屏尚未就绪"
            alert.informativeText = status
        } else {
            policy.prepareReconnect()
            tick()
            alert.messageText = "请从控制端断开并重新连接 UU"
            let hint = policy.pinned ? "常驻模式会一直保留这块屏幕。" : "本次断开后会保留屏幕 60 秒，请在此期间重连。"
            alert.informativeText = hint + "等菜单栏显示 4K 再断开。重新建立会话可让 UU 重新初始化音频采集。本工具不会自动断开，也不会改变音量。"
        }
        alert.addButton(withTitle: "知道了")
        alert.runModal()
    }
    @objc private func quit() {
        if display.isActive {
            let alert = NSAlert()
            alert.messageText = "移除 4K 虚拟屏并退出？"
            alert.informativeText = "远程画面可能短暂变黑或切换到其他显示器。"
            alert.addButton(withTitle: "取消")
            alert.addButton(withTitle: "退出")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        NSApp.terminate(nil)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if !started || finished { return .terminateNow }
        guard !quitting else { return .terminateCancel }
        quitting = true
        timer?.invalidate()
        let finish: @MainActor @Sendable () -> Void = { [weak self] in
            guard let self, !self.finished else { return }
            self.finished = true
            NSApp.terminate(nil)
        }
        display.remove { DispatchQueue.main.async(execute: finish) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: finish)
        return .terminateCancel
    }
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { Desktop() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
