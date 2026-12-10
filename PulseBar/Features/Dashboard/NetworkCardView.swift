import SwiftUI

struct NetworkCardView: View {
    let metric: MetricValue<NetworkSnapshot>
    let downloadHistory: [HistoryPoint]
    let uploadHistory: [HistoryPoint]
    let historyWindow: HistoryWindow
    let windowEnd: ContinuousClock.Instant?
    let onResetSessionTotals: () -> Void
    @State private var explanationExpanded = false
    @Environment(\.unitSystem) private var unitSystem
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        MetricCardView(title: "网络", systemImage: "network", tint: .teal) {
            MetricStateView(value: metric) { snapshot in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label(statusLabel(snapshot.pathStatus), systemImage: statusIcon(snapshot.pathStatus))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(statusColor(snapshot.pathStatus))
                        Spacer()
                        if let interface = snapshot.interface {
                            Text("\(interface.name) · \(kindLabel(interface.kind))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 28) {
                        speed(
                            title: "下载",
                            symbol: "arrow.down",
                            value: snapshot.downloadBytesPerSecond,
                            color: .teal
                        )
                        speed(
                            title: "上传",
                            symbol: "arrow.up",
                            value: snapshot.uploadBytesPerSecond,
                            color: .pink
                        )
                    }

                    if snapshot.rateState == .warmingUp {
                        Text("正在建立网络速率基线…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    ThroughputTrendChart(
                        primary: downloadHistory,
                        secondary: uploadHistory,
                        primaryName: String(localized: "下载", locale: locale),
                        secondaryName: String(localized: "上传", locale: locale),
                        primaryColor: .teal,
                        secondaryColor: .pink,
                        historyWindow: historyWindow,
                        windowEnd: windowEnd
                    )

                    VStack(alignment: .trailing, spacing: 4) {
                        HStack {
                            MetricValueRow(
                                label: "本次下载",
                                value: MetricFormatter.bytes(
                                    snapshot.sessionDownloadedBytes,
                                    unitSystem: unitSystem
                                )
                            )
                            MetricValueRow(
                                label: "本次上传",
                                value: MetricFormatter.bytes(
                                    snapshot.sessionUploadedBytes,
                                    unitSystem: unitSystem
                                )
                            )
                        }
                        Button("重置本次计数", action: onResetSessionTotals)
                            .buttonStyle(.link)
                            .font(.caption2)
                            .accessibilityLabel("重置本次下载与上传累计流量")
                    }

                    DisclosureGroup(
                        isExpanded: DashboardMotion.expansionBinding(
                            $explanationExpanded,
                            reduceMotion: reduceMotion
                        )
                    ) {
                        Text(
                            "自动模式仅统计系统当前主接口，切换 Wi‑Fi、以太网或 VPN 时会重建基线。本次累计量只包含 PulseBar 运行期间观察到的有效差值，不是开机总流量。"
                        )
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.top, 6)
                    } label: {
                        Label("指标口径", systemImage: "info.circle")
                            .font(.caption)
                    }
                }
            }
        }
    }

    private func speed(
        title: LocalizedStringKey,
        symbol: String,
        value: Double?,
        color: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(color)
            Text(value.map { MetricFormatter.bytesPerSecond($0, unitSystem: unitSystem) } ?? "—")
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
    }

    private func statusLabel(_ status: NetworkPathStatus) -> LocalizedStringKey {
        switch status {
        case .online: "在线"
        case .offline: "离线"
        case .requiresConnection: "需要连接"
        case .unknown: "正在确认"
        }
    }

    private func statusIcon(_ status: NetworkPathStatus) -> String {
        switch status {
        case .online: "checkmark.circle.fill"
        case .offline: "wifi.slash"
        case .requiresConnection: "exclamationmark.circle"
        case .unknown: "questionmark.circle"
        }
    }

    private func statusColor(_ status: NetworkPathStatus) -> Color {
        switch status {
        case .online: .green
        case .offline: .red
        case .requiresConnection: .orange
        case .unknown: .secondary
        }
    }

    private func kindLabel(_ kind: NetworkInterfaceKind) -> String {
        switch kind {
        case .wifi: "Wi‑Fi"
        case .ethernet, .wired: String(localized: "以太网", locale: locale)
        case .vpn: "VPN"
        case .cellular: String(localized: "蜂窝网络", locale: locale)
        case .other: String(localized: "其他", locale: locale)
        case .unknown: String(localized: "未知", locale: locale)
        }
    }
}
