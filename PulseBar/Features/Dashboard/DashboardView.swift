import AppKit
import SwiftUI

struct DashboardView: View {
    private static let cachedHostName = Host.current().localizedName ?? "Mac"

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var presentation: DashboardPresentationState
    @Environment(\.locale) private var locale

    /// 隐藏时移除卡片子树，仅保留占位尺寸，让图表视图及其展示数据有机会释放。
    var body: some View {
        Group {
            if presentation.isVisible {
                dashboardContent
            } else {
                Color.clear
                    .frame(width: 420)
                    .frame(minHeight: 500, idealHeight: 650, maxHeight: 720)
            }
        }
        .onAppear { model.setDashboardVisible(true) }
        .onDisappear { model.setDashboardVisible(false) }
    }

    private var dashboardContent: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                if let snapshot = presentation.latest {
                    VStack(spacing: 12) {
                        CPUCardView(
                            metric: snapshot.cpu,
                            history: presentation.history.cpuUsage,
                            historyWindow: model.settings.historyWindow,
                            windowEnd: snapshot.monotonicTime
                        )
                        MemoryCardView(
                            metric: snapshot.memory,
                            history: presentation.history.memoryUsage,
                            historyWindow: model.settings.historyWindow,
                            windowEnd: snapshot.monotonicTime
                        )
                        DiskCardView(
                            metric: snapshot.disk,
                            readHistory: presentation.history.diskRead,
                            writeHistory: presentation.history.diskWrite,
                            historyWindow: model.settings.historyWindow,
                            windowEnd: snapshot.monotonicTime
                        )
                        NetworkCardView(
                            metric: snapshot.network,
                            downloadHistory: presentation.history.networkDownload,
                            uploadHistory: presentation.history.networkUpload,
                            historyWindow: model.settings.historyWindow,
                            windowEnd: snapshot.monotonicTime,
                            onResetSessionTotals: model.resetNetworkSessionTotals
                        )
                    }
                    .padding(12)
                } else {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("正在读取系统指标…")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 260)
                }
            }
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.65))
            Divider()
            footer
        }
        .frame(width: 420)
        .frame(minHeight: 500, idealHeight: 650, maxHeight: 720)
        .accessibilityIdentifier("dashboard")
    }

    private var header: some View {
        let monitoringAction = model.monitoringState == .paused
            ? String(localized: "继续监控", locale: locale)
            : String(localized: "暂停监控", locale: locale)
        let monitoringShortcutTooltip = model.monitoringState == .paused
            ? String(localized: "继续监控 (⌘P)", locale: locale)
            : String(localized: "暂停监控 (⌘P)", locale: locale)
        let intervalSeconds = Int(
            model.settings.refreshPolicy.interval(dashboardVisible: true).components.seconds
        )

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(Self.cachedHostName)
                    .font(.headline)
                    .lineLimit(1)

                Spacer()

                Picker("历史窗口", selection: $model.settings.historyWindow) {
                    Text("60秒").tag(HistoryWindow.seconds60)
                    Text("2分").tag(HistoryWindow.seconds120)
                    Text("5分").tag(HistoryWindow.seconds300)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .fixedSize()
                .accessibilityLabel("历史窗口")

                Button {
                    model.togglePaused()
                } label: {
                    Image(systemName: model.monitoringState == .paused ? "play.fill" : "pause.fill")
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.borderless)
                .keyboardShortcut("p", modifiers: .command)
                .help(monitoringShortcutTooltip)
                .accessibilityLabel(monitoringAction)
                .accessibilityIdentifier("dashboard.monitoring.toggle")

                settingsButton
                    .buttonStyle(.borderless)
                    .help("打开设置 (⌘,)")
                    .accessibilityLabel("打开设置")
                    .accessibilityIdentifier("dashboard.settings")
            }

            HStack(spacing: 5) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 6, height: 6)
                Text(statusText)
                if model.monitoringState != .paused {
                    Text("·")
                    Text("每 \(intervalSeconds) 秒")
                } else if let snapshot = presentation.latest {
                    Text("·")
                    TimelineView(.periodic(from: .now, by: 15)) { _ in
                        Text(
                            "更新于 \(snapshot.wallTime.formatted(.relative(presentation: .numeric).locale(locale)))"
                        )
                    }
                }
                Text("· 运行 \(uptime)")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var settingsButton: some View {
        SettingsWindowButton(shortcut: KeyboardShortcut(",", modifiers: .command)) {
            settingsButtonLabel
        }
    }

    private var settingsButtonLabel: some View {
        Image(systemName: "gearshape")
            .frame(width: 16, height: 16)
    }

    private var footer: some View {
        HStack {
            Button {
                AppActions.openActivityMonitor()
            } label: {
                Label("活动监视器", systemImage: "waveform.path.ecg.rectangle")
            }
            .buttonStyle(.borderless)
            Spacer()
            Button("退出") {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.borderless)
            .keyboardShortcut("q", modifiers: .command)
            .help("退出 PulseBar (⌘Q)")
        }
        .font(.caption)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var statusText: LocalizedStringKey {
        switch model.monitoringState {
        case .monitoring: "监控中"
        case .paused: "已暂停"
        case .partiallyUnavailable: "部分指标不可用"
        }
    }

    private var statusColor: Color {
        switch model.monitoringState {
        case .monitoring: .green
        case .paused: .orange
        case .partiallyUnavailable: .yellow
        }
    }

    private var uptime: String {
        let seconds = Int(ProcessInfo.processInfo.systemUptime)
        let days = seconds / 86_400
        let hours = (seconds % 86_400) / 3_600
        let minutes = (seconds % 3_600) / 60
        if days > 0 {
            return String(localized: "\(days)天 \(hours)小时", locale: locale)
        }
        if hours > 0 {
            return String(localized: "\(hours)小时 \(minutes)分", locale: locale)
        }
        return String(localized: "\(minutes)分钟", locale: locale)
    }
}
