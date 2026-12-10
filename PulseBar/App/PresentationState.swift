import Combine

struct MenuBarRenderFingerprint: Equatable, Sendable {
    let preset: MenuBarPreset
    let visibleModules: [MenuBarModule]
    let unitSystem: UnitSystem
    let showDecimals: Bool
    let isPaused: Bool
    let severity: MenuBarSummary.Severity
    let alertingModules: Set<MenuBarModule>
    let cpuText: String?
    let memoryText: String?
    let diskText: String?
    let uploadText: String?
    let downloadText: String?

    init(summary: MenuBarSummary, preferences: MenuBarPreferences) {
        self.preset = preferences.preset
        self.visibleModules = preferences.visibleModules
        self.unitSystem = preferences.unitSystem
        self.showDecimals = preferences.showDecimals
        self.isPaused = summary.isPaused
        self.severity = summary.severity
        self.alertingModules = summary.alertingModules

        let displayed = Set(
            preferences.visibleModules.filter { $0 != .disk || preferences.preset == .complete }
        )
        self.cpuText = displayed.contains(.cpu)
            ? summary.cpuPercent.map { MetricFormatter.compactPercent($0, decimals: preferences.showDecimals) }
            : nil
        self.memoryText = displayed.contains(.memory)
            ? summary.memoryPercent.map { MetricFormatter.compactPercent($0, decimals: preferences.showDecimals) }
            : nil
        self.diskText = displayed.contains(.disk)
            ? summary.diskFreeBytes.map { MetricFormatter.compactBytes($0, unitSystem: preferences.unitSystem) }
            : nil
        if displayed.contains(.network) {
            self.downloadText = summary.downloadBytesPerSecond.map {
                MetricFormatter.compactBytesPerSecond($0, unitSystem: preferences.unitSystem)
            }
            self.uploadText = preferences.preset == .compact
                ? nil
                : summary.uploadBytesPerSecond.map {
                    MetricFormatter.compactBytesPerSecond($0, unitSystem: preferences.unitSystem)
                }
        } else {
            self.downloadText = nil
            self.uploadText = nil
        }
    }
}

@MainActor
final class MenuBarPresentationState: ObservableObject {
    @Published private(set) var summary = MenuBarSummary.unavailable
    private var lastFingerprint: MenuBarRenderFingerprint?

    /// 仅当菜单栏实际渲染文本、状态或偏好发生变化时通知 SwiftUI，避免微小浮点抖动触发无效重绘。
    func publish(_ summary: MenuBarSummary, preferences: MenuBarPreferences? = nil) {
        if let preferences {
            let nextFingerprint = MenuBarRenderFingerprint(summary: summary, preferences: preferences)
            guard lastFingerprint != nextFingerprint else { return }
            lastFingerprint = nextFingerprint
        } else {
            guard self.summary != summary else { return }
        }
        self.summary = summary
    }

    func setPaused(_ paused: Bool, preferences: MenuBarPreferences? = nil) {
        var next = summary
        next.isPaused = paused
        publish(next, preferences: preferences)
    }
}

@MainActor
final class DashboardPresentationState: ObservableObject {
    struct Content: Equatable {
        var isVisible = false
        var snapshot: SystemSnapshot?
        var history = DashboardHistory.empty
    }

    @Published private(set) var content = Content()

    var latest: SystemSnapshot? { content.snapshot }
    var history: DashboardHistory { content.history }
    var isVisible: Bool { content.isVisible }

    /// 一次发布可见性、快照和历史，避免分别更新造成额外刷新或短暂不一致。
    func publish(snapshot: SystemSnapshot, history: DashboardHistory) {
        let next = Content(isVisible: true, snapshot: snapshot, history: history)
        guard content != next else { return }
        content = next
    }

    func show(snapshot: SystemSnapshot?) {
        let next = Content(
            isVisible: true,
            snapshot: snapshot ?? content.snapshot,
            history: content.history
        )
        guard content != next else { return }
        content = next
    }

    /// 一次清空可见标志、快照和绘图数组，使隐藏面板不再持有展示数据。
    func hide() {
        let emptyContent = Content()
        guard content != emptyContent else { return }
        content = emptyContent
    }
}
