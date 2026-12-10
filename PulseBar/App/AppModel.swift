import AppKit
import Foundation

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var isMenuBarItemInserted: Bool {
        didSet {
            settingsRepository.menuBarWasRemoved = !isMenuBarItemInserted
        }
    }
    @Published var settings: AppSettings {
        didSet { settingsDidChange() }
    }
    @Published private(set) var monitoringState: MonitoringState = .monitoring
    @Published private(set) var loginItemStatus: LoginItemStatus
    @Published var systemIntegrationError: String?
    @Published private(set) var shouldShowRecoveryNotice: Bool

    let menuBarPresentation = MenuBarPresentationState()
    let dashboardPresentation = DashboardPresentationState()

    private let coordinator: SamplingCoordinator
    private let settingsRepository: SettingsRepository
    private let loginItemService: any LoginItemServicing
    private var hasStarted = false
    private var onboardingWindowRequested = false
    private var dashboardIsVisible = false
    private var lastSnapshot: SystemSnapshot?

    enum MonitoringState: Equatable {
        case monitoring
        case paused
        case partiallyUnavailable
    }

    /// 载入用户设置并用系统登录项实际状态校准开关，再应用 Dock 显示策略。
    /// 采样延迟到 startMonitoring，避免初始化时启动重复任务。
    init(
        coordinator: SamplingCoordinator = SamplingCoordinator(),
        settingsRepository: SettingsRepository = SettingsRepository(),
        loginItemService: any LoginItemServicing = LoginItemService()
    ) {
        self.coordinator = coordinator
        self.settingsRepository = settingsRepository
        self.loginItemService = loginItemService
        let currentLoginItemStatus = loginItemService.status
        var loadedSettings = settingsRepository.load()
        loadedSettings.launchAtLogin = Self.isLoginItemEnabled(currentLoginItemStatus)
        settings = loadedSettings
        loginItemStatus = currentLoginItemStatus
        shouldShowRecoveryNotice = settingsRepository.menuBarWasRemoved
        isMenuBarItemInserted = true
        settingsRepository.save(loadedSettings)
        applyAppearanceSettings()
    }

    var menuBarPreferences: MenuBarPreferences {
        MenuBarPreferences(settings: settings)
    }

    var needsOnboarding: Bool {
        !settingsRepository.onboardingCompleted && !onboardingWindowRequested
    }

    func startMonitoring() async {
        guard !hasStarted else { return }
        hasStarted = true
        await coordinator.setRefreshPolicy(settings.refreshPolicy)
        await coordinator.setHistoryWindow(settings.historyWindow)
        await coordinator.start { [weak self] snapshot, history in
            self?.publish(snapshot: snapshot, history: history)
        }
    }

    func markOnboardingWindowRequested() {
        onboardingWindowRequested = true
    }

    func setMenuBarItemInserted(_ inserted: Bool) {
        guard isMenuBarItemInserted != inserted else { return }
        isMenuBarItemInserted = inserted
    }

    func completeOnboarding() {
        settingsRepository.onboardingCompleted = true
        onboardingWindowRequested = true
    }

    func dismissRecoveryNotice() {
        shouldShowRecoveryNotice = false
        settingsRepository.menuBarWasRemoved = false
    }

    func restoreMenuBarItem() {
        isMenuBarItemInserted = true
        shouldShowRecoveryNotice = true
        AppDelegate.shared?.showRecoveryWindow()
    }

    func togglePaused() {
        if monitoringState == .paused {
            monitoringState = .monitoring
            menuBarPresentation.setPaused(false, preferences: menuBarPreferences)
            Task {
                await coordinator.resume()
            }
        } else {
            monitoringState = .paused
            menuBarPresentation.setPaused(true, preferences: menuBarPreferences)
            Task {
                await coordinator.pause()
            }
        }
    }

    /// 同步面板显示状态：打开时先展示最近快照并请求新采样，隐藏时释放展示数据。
    /// 同时通知协调器调整采样频率及历史数组的生成策略。
    func setDashboardVisible(_ visible: Bool) {
        dashboardIsVisible = visible
        if visible {
            dashboardPresentation.show(snapshot: lastSnapshot)
        } else {
            dashboardPresentation.hide()
        }
        Task {
            await coordinator.setDashboardVisible(visible)
            if visible {
                await coordinator.sampleNow()
            }
        }
    }

    func prepareForSleep() {
        Task { await coordinator.prepareForSleep() }
    }

    func resumeAfterWake() {
        Task { await coordinator.resumeAfterWake() }
    }

    func volumeConfigurationChanged() {
        Task { await coordinator.volumeConfigurationChanged() }
    }

    func resetNetworkSessionTotals() {
        if let snapshot = lastSnapshot {
            let updatedNetwork: MetricValue<NetworkSnapshot>
            switch snapshot.network {
            case let .available(network):
                updatedNetwork = .available(network.withResetSessionTotals())
            case let .stale(network, age):
                updatedNetwork = .stale(network.withResetSessionTotals(), age: age)
            case .warmingUp, .unavailable:
                updatedNetwork = snapshot.network
            }
            let updatedSnapshot = SystemSnapshot(
                sequence: snapshot.sequence,
                wallTime: snapshot.wallTime,
                monotonicTime: snapshot.monotonicTime,
                cpu: snapshot.cpu,
                memory: snapshot.memory,
                disk: snapshot.disk,
                network: updatedNetwork
            )
            lastSnapshot = updatedSnapshot
            if dashboardIsVisible {
                dashboardPresentation.publish(
                    snapshot: updatedSnapshot,
                    history: dashboardPresentation.history
                )
            }
        }
        Task { await coordinator.resetNetworkSessionTotals() }
    }

    func toggleModule(_ module: MenuBarModule, visible: Bool) {
        if visible {
            guard !settings.visibleModules.contains(module) else { return }
            settings.visibleModules.append(module)
        } else {
            guard settings.visibleModules.count > 1 else {
                systemIntegrationError = String(
                    localized: "至少保留一个菜单栏模块。",
                    locale: localizationLocale
                )
                return
            }
            settings.visibleModules.removeAll { $0 == module }
        }
    }

    func moveModule(_ module: MenuBarModule, offset: Int) {
        settings.moveModule(module, offset: offset)
    }

    func moveModule(_ module: MenuBarModule, to target: MenuBarModule) {
        settings.moveModule(module, to: target)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try loginItemService.setEnabled(enabled)
            loginItemStatus = loginItemService.status
            settings.launchAtLogin = Self.isLoginItemEnabled(loginItemStatus)
            systemIntegrationError = nil
            if loginItemStatus == .requiresApproval {
                systemIntegrationError = String(
                    localized: "登录项需要在系统设置 > 通用 > 登录项中批准。",
                    locale: localizationLocale
                )
            }
        } catch {
            loginItemStatus = loginItemService.status
            systemIntegrationError = String(
                localized: "无法更改登录启动：\(error.localizedDescription)",
                locale: localizationLocale
            )
        }
    }

    func openLoginItemSettings() {
        loginItemService.openSystemSettings()
    }

    func refreshLoginItemStatus() {
        let latestStatus = loginItemService.status
        if loginItemStatus != latestStatus {
            loginItemStatus = latestStatus
        }
        let enabled = Self.isLoginItemEnabled(latestStatus)
        if settings.launchAtLogin != enabled {
            settings.launchAtLogin = enabled
        }
    }

    /// 恢复应用默认设置并尝试关闭登录项；若系统操作失败，开关保留实际状态。
    func resetSettings() {
        var defaultSettings = settingsRepository.resetSettings()
        if Self.isLoginItemEnabled(loginItemService.status) {
            do {
                try loginItemService.setEnabled(false)
                systemIntegrationError = nil
            } catch {
                systemIntegrationError = String(
                    localized: "无法关闭登录启动：\(error.localizedDescription)",
                    locale: localizationLocale
                )
            }
        }
        loginItemStatus = loginItemService.status
        defaultSettings.launchAtLogin = Self.isLoginItemEnabled(loginItemStatus)
        settings = defaultSettings
    }

    /// 规范化并持久化设置，同步外观和采样配置；有修正时先回写再处理。
    private func settingsDidChange() {
        let normalized = settings.normalized()
        if normalized != settings {
            settings = normalized
            return
        }
        settingsRepository.save(settings)
        applyAppearanceSettings()
        if let lastSnapshot {
            let summary = MenuBarSummary(
                snapshot: lastSnapshot,
                isPaused: monitoringState == .paused
            )
            menuBarPresentation.publish(summary, preferences: menuBarPreferences)
        }
        Task {
            await coordinator.setRefreshPolicy(settings.refreshPolicy)
            await coordinator.setHistoryWindow(settings.historyWindow)
        }
    }

    private func applyAppearanceSettings() {
        NSApplication.shared.setActivationPolicy(settings.showDockIcon ? .regular : .accessory)
    }

    private var localizationLocale: Locale {
        settings.language.locale ?? .current
    }

    /// 将已注册但待批准也视为已开启请求，避免界面把待批准误显示为关闭。
    private static func isLoginItemEnabled(_ status: LoginItemStatus) -> Bool {
        status == .enabled || status == .requiresApproval
    }

    /// 保存最新快照，按可见性更新面板，并向菜单栏发布轻量摘要。
    /// 监控状态只在实际变化时通知界面，且不会覆盖用户暂停状态。
    private func publish(snapshot: SystemSnapshot, history: DashboardHistory) {
        lastSnapshot = snapshot
        if dashboardIsVisible {
            dashboardPresentation.publish(snapshot: snapshot, history: history)
        }
        let nextMenuBarSummary = MenuBarSummary(
            snapshot: snapshot,
            isPaused: monitoringState == .paused
        )
        menuBarPresentation.publish(nextMenuBarSummary, preferences: menuBarPreferences)
        guard monitoringState != .paused else { return }
        let hasFailure = [
            isUnavailable(snapshot.cpu),
            isUnavailable(snapshot.memory),
            isUnavailable(snapshot.disk),
            isUnavailable(snapshot.network)
        ].contains(true)
        let nextState: MonitoringState = hasFailure ? .partiallyUnavailable : .monitoring
        if nextState != monitoringState {
            monitoringState = nextState
        }
    }

    private func isUnavailable<Value: Sendable & Equatable>(
        _ value: MetricValue<Value>
    ) -> Bool {
        if case .unavailable = value { return true }
        return false
    }
}
