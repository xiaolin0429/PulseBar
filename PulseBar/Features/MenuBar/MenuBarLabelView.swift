import SwiftUI

struct MenuBarLabelView: View {
    let summary: MenuBarSummary
    let preferences: MenuBarPreferences
    @Environment(\.locale) private var locale

    var body: some View {
        visualLabel
            .foregroundStyle(summary.isPaused ? .primary : color)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .transaction { transaction in
                transaction.animation = nil
            }
    }

    @ViewBuilder
    private var visualLabel: some View {
        if displayedModules.isEmpty {
            Text("PulseBar")
                .font(.system(size: 11, weight: .medium, design: .rounded))
        } else if preferences.preset == .compact {
            Image(
                nsImage: MenuBarLabelImageRenderer.renderCompact(
                    items: displayedModules.map(compactItemSpec(for:)),
                    severity: summary.severity,
                    isPaused: summary.isPaused
                )
            )
            .renderingMode(.template)
            .interpolation(.high)
            .fixedSize()
        } else {
            Image(
                nsImage: MenuBarLabelImageRenderer.renderTwoLine(
                    columns: displayedModules.map(twoLineColumnSpec(for:)),
                    severity: summary.severity,
                    isPaused: summary.isPaused
                )
            )
            .renderingMode(.template)
            .interpolation(.high)
            .fixedSize()
        }
    }

    private var displayedModules: [MenuBarModule] {
        preferences.visibleModules.filter { module in
            module != .disk || preferences.preset == .complete
        }
    }

    private var percentPrototype: String {
        preferences.showDecimals ? "99.9%" : "100%"
    }

    private func twoLineColumnSpec(
        for module: MenuBarModule
    ) -> MenuBarLabelImageRenderer.ColumnSpec {
        let isAlerting = summary.alertingModules.contains(module)
        switch module {
        case .cpu:
            return .init(
                top: summary.cpuPercent.map(percent) ?? "—",
                bottom: "CPU",
                prototypeTop: percentPrototype,
                prototypeBottom: "CPU",
                isAlerting: isAlerting
            )
        case .memory:
            return .init(
                top: summary.memoryPercent.map(percent) ?? "—",
                bottom: "MEM",
                prototypeTop: percentPrototype,
                prototypeBottom: "MEM",
                isAlerting: isAlerting
            )
        case .disk:
            return .init(
                top: compactDisk,
                bottom: "SSD",
                prototypeTop: "999G",
                prototypeBottom: "SSD",
                isAlerting: isAlerting
            )
        case .network:
            return .init(
                top: "↑\(compactUpload)",
                bottom: "↓\(compactDownload)",
                prototypeTop: "↑999M/s",
                prototypeBottom: "↓999M/s",
                isAlerting: isAlerting
            )
        }
    }

    private func compactItemSpec(
        for module: MenuBarModule
    ) -> MenuBarLabelImageRenderer.CompactItemSpec {
        let isAlerting = summary.alertingModules.contains(module)
        switch module {
        case .cpu:
            let val = summary.cpuPercent.map(percent) ?? "—"
            return .init(
                text: "CPU \(val)",
                prototypeText: "CPU \(percentPrototype)",
                isAlerting: isAlerting
            )
        case .memory:
            let val = summary.memoryPercent.map(percent) ?? "—"
            return .init(
                text: "MEM \(val)",
                prototypeText: "MEM \(percentPrototype)",
                isAlerting: isAlerting
            )
        case .disk:
            return .init(
                text: "SSD \(compactDisk)",
                prototypeText: "SSD 999G",
                isAlerting: isAlerting
            )
        case .network:
            return .init(
                text: "↓\(compactDownload)",
                prototypeText: "↓999M/s",
                isAlerting: isAlerting
            )
        }
    }

    private var compactDisk: String {
        summary.diskFreeBytes.map {
            MetricFormatter.compactBytes($0, unitSystem: preferences.unitSystem)
        } ?? "—"
    }

    private var compactDownload: String {
        summary.downloadBytesPerSecond.map {
            MetricFormatter.compactBytesPerSecond($0, unitSystem: preferences.unitSystem)
        } ?? "—"
    }

    private var compactUpload: String {
        summary.uploadBytesPerSecond.map {
            MetricFormatter.compactBytesPerSecond($0, unitSystem: preferences.unitSystem)
        } ?? "—"
    }

    private var accessibilityLabel: String {
        let unavailable = String(localized: "不可用", locale: locale)
        let separator = String(localized: "，", locale: locale)
        let moduleDescriptions: [String] = displayedModules.map { module in
            switch module {
            case .cpu:
                let value = summary.cpuPercent.map(percent) ?? unavailable
                return String(localized: "CPU \(value)", locale: locale)
            case .memory:
                let value = summary.memoryPercent.map(percent) ?? unavailable
                return String(localized: "内存 \(value)", locale: locale)
            case .disk:
                let value = summary.diskFreeBytes.map {
                    MetricFormatter.bytes($0, unitSystem: preferences.unitSystem)
                } ?? unavailable
                return String(localized: "磁盘可用 \(value)", locale: locale)
            case .network:
                let down = summary.downloadBytesPerSecond.map {
                    MetricFormatter.bytesPerSecond($0, unitSystem: preferences.unitSystem)
                } ?? unavailable
                if preferences.preset == .compact {
                    return String(localized: "网络下载 \(down)", locale: locale)
                }
                let up = summary.uploadBytesPerSecond.map {
                    MetricFormatter.bytesPerSecond($0, unitSystem: preferences.unitSystem)
                } ?? unavailable
                return String(localized: "下载 \(down)，上传 \(up)", locale: locale)
            }
        }
        var label = moduleDescriptions.isEmpty
            ? "PulseBar"
            : moduleDescriptions.joined(separator: separator)

        if summary.isPaused {
            label = String(localized: "已暂停，\(label)", locale: locale)
        } else {
            switch summary.severity {
            case .normal:
                break
            case .warning:
                label = String(localized: "\(label)，负载偏高", locale: locale)
            case .critical:
                label = String(localized: "\(label)，负载严重", locale: locale)
            }
        }
        return label
    }

    private func percent(_ value: Double) -> String {
        MetricFormatter.compactPercent(value, decimals: preferences.showDecimals)
    }

    private var color: Color {
        switch summary.severity {
        case .normal: .primary
        case .warning: .yellow
        case .critical: .red
        }
    }
}
