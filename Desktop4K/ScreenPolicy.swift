import Foundation

/// now 使用单调时钟。只在目标发生变化时发出动作，避免旧的延迟任务误删重连后的屏幕。
struct ScreenPolicy {
    enum Action { case create, remove }

    var pinned = true
    private(set) var wanted = false
    private(set) var deadline: TimeInterval?
    private var preparing = false

    init(pinned: Bool = true) { self.pinned = pinned }

    /// 按下时已经断开也可用。已连接时从下一次真正断开开始计时。
    mutating func prepareReconnect() {
        preparing = true
        deadline = nil
    }

    mutating func update(now: TimeInterval, connected: Bool) -> Action? {
        if pinned || connected {
            if pinned || deadline != nil { preparing = false }
            deadline = nil
        } else if preparing || wanted {
            if deadline == nil { deadline = now + (preparing ? 60 : 30) }
            if let end = deadline, now >= end {
                deadline = nil
                preparing = false
                wanted = false
                return .remove
            }
            if !preparing { return nil }
        } else {
            return nil
        }
        guard !wanted else { return nil }
        wanted = true
        return .create
    }
}
