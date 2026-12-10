import SwiftUI

private let maximumRenderedTrendPoints = 60

struct PercentTrendChart: View {
    let points: [HistoryPoint]
    let color: Color
    let historyWindow: HistoryWindow
    let windowEnd: ContinuousClock.Instant?
    let accessibilityName: LocalizedStringKey
    @Environment(\.locale) private var locale

    var body: some View {
        let reduced = TrendPointReducer.reduce(
            points,
            maximumCount: maximumRenderedTrendPoints
        )
        let peakPercent = maxPercent(in: points)

        HStack(alignment: .top, spacing: 5) {
            TrendAxisLabels(top: "100%", middle: "50%", bottom: "0%")
                .frame(height: 76)
            VStack(spacing: 3) {
                LightweightTrendPlot(
                    series: [
                        TrendSeries(
                            id: "percent",
                            color: color,
                            samples: TrendSamples.make(
                                reduced,
                                upperBound: 1,
                                historyWindow: historyWindow,
                                windowEnd: windowEnd
                            )
                        )
                    ],
                    filledSeriesID: "percent"
                )
                .frame(height: 76)

                HStack(spacing: 4) {
                    Text(historyWindow.axisStartLabel)
                    Spacer(minLength: 0)
                    if let peakPercent {
                        Text("峰值 \(peakPercent)%")
                    }
                    Spacer(minLength: 0)
                    Text("现在")
                }
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .monospacedDigit()
            }
        }
        .frame(height: 92)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityName)
        .accessibilityValue(chartAccessibilityValue(points, peakPercent: peakPercent))
    }

    private func chartAccessibilityValue(_ points: [HistoryPoint], peakPercent: Int?) -> String {
        guard let latest = points.last else {
            return String(localized: "暂无历史数据", locale: locale)
        }
        let latestPercent = Int((latest.value * 100).rounded())
        if let peakPercent {
            return String(
                localized: "最近值 \(latestPercent)%，峰值 \(peakPercent)%",
                locale: locale
            )
        }
        return String(
            localized: "最近值 \(latestPercent)%",
            locale: locale
        )
    }

    private func maxPercent(in points: [HistoryPoint]) -> Int? {
        var iterator = points.makeIterator()
        guard let first = iterator.next() else { return nil }
        var peak = first.value
        while let point = iterator.next() {
            if point.value > peak {
                peak = point.value
            }
        }
        return Int((peak * 100).rounded())
    }
}

struct ThroughputTrendChart: View {
    let primary: [HistoryPoint]
    let secondary: [HistoryPoint]
    let primaryName: String
    let secondaryName: String
    let primaryColor: Color
    let secondaryColor: Color
    let historyWindow: HistoryWindow
    let windowEnd: ContinuousClock.Instant?
    @Environment(\.unitSystem) private var unitSystem
    @Environment(\.locale) private var locale

    var body: some View {
        let reducedPrimary = TrendPointReducer.reduce(
            primary,
            maximumCount: maximumRenderedTrendPoints
        )
        let reducedSecondary = TrendPointReducer.reduce(
            secondary,
            maximumCount: maximumRenderedTrendPoints
        )
        let hasPoints = !primary.isEmpty || !secondary.isEmpty
        let maximum = maxSeriesValue(primary: primary, secondary: secondary)
        let upperBound = effectiveUpperBound(for: maximum, unitSystem: unitSystem)
        let resolvedEnd = windowEnd
            ?? [reducedPrimary.last?.monotonicTime, reducedSecondary.last?.monotonicTime]
            .compactMap { $0 }
            .max()

        VStack(spacing: 4) {
            HStack(alignment: .top, spacing: 5) {
                TrendAxisLabels(
                    top: shortRate(upperBound, unitSystem: unitSystem),
                    middle: shortRate(upperBound / 2, unitSystem: unitSystem),
                    bottom: "0"
                )
                .frame(height: 76)

                VStack(spacing: 3) {
                    LightweightTrendPlot(
                        series: [
                            TrendSeries(
                                id: "primary",
                                color: primaryColor,
                                samples: TrendSamples.make(
                                    reducedPrimary,
                                    upperBound: upperBound,
                                    historyWindow: historyWindow,
                                    windowEnd: resolvedEnd
                                )
                            ),
                            TrendSeries(
                                id: "secondary",
                                color: secondaryColor,
                                samples: TrendSamples.make(
                                    reducedSecondary,
                                    upperBound: upperBound,
                                    historyWindow: historyWindow,
                                    windowEnd: resolvedEnd
                                )
                            )
                        ]
                    )
                    .frame(height: 76)

                    HStack(spacing: 4) {
                        Text(historyWindow.axisStartLabel)
                        Spacer(minLength: 0)
                        if hasPoints {
                            Text(
                                "峰值 \(MetricFormatter.compactBytesPerSecond(maximum, unitSystem: unitSystem))"
                            )
                        }
                        Spacer(minLength: 0)
                        Text("现在")
                    }
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
                }
            }

            HStack(spacing: 10) {
                TrendLegendItem(name: primaryName, color: primaryColor)
                TrendLegendItem(name: secondaryName, color: secondaryColor)
                Spacer(minLength: 0)
            }
            .font(.system(size: 9))
        }
        .frame(height: 110)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("吞吐速率趋势")
        .accessibilityValue(accessibilityValue(hasPoints: hasPoints, peak: maximum))
    }

    private func accessibilityValue(hasPoints: Bool, peak: Double) -> String {
        let first = primary.last.map {
            MetricFormatter.bytesPerSecond($0.value, unitSystem: unitSystem)
        } ?? String(localized: "暂无数据", locale: locale)
        let second = secondary.last.map {
            MetricFormatter.bytesPerSecond($0.value, unitSystem: unitSystem)
        } ?? String(localized: "暂无数据", locale: locale)
        if hasPoints {
            let peakText = MetricFormatter.bytesPerSecond(peak, unitSystem: unitSystem)
            return String(
                localized: "\(primaryName) \(first)，\(secondaryName) \(second)，峰值 \(peakText)",
                locale: locale
            )
        }
        return String(
            localized: "\(primaryName) \(first)，\(secondaryName) \(second)",
            locale: locale
        )
    }

    private func effectiveUpperBound(for maximum: Double, unitSystem: UnitSystem) -> Double {
        let base = unitSystem == .binary ? 1_024.0 : 1_000.0
        guard maximum > 0 else { return base }
        if maximum <= 100 { return 100 }
        if maximum <= base { return base }

        let niceSteps: [Double] = [1, 2, 5, 10, 20, 50, 100, 200, 500]
        var tierBase = base
        for _ in 0..<5 {
            for step in niceSteps {
                let candidate = step * tierBase
                if candidate >= maximum {
                    return candidate
                }
            }
            tierBase *= base
        }
        return maximum
    }

    private func shortRate(_ value: Double, unitSystem: UnitSystem) -> String {
        guard value > 0 else { return "0" }
        let base = unitSystem == .binary ? 1_024.0 : 1_000.0
        let suffixes = ["", "K", "M", "G", "T", "P"]
        var scaled = value
        var suffixIndex = 0
        while scaled >= base, suffixIndex < suffixes.count - 1 {
            scaled /= base
            suffixIndex += 1
        }
        let tenths = Int((scaled * 10).rounded())
        let number = tenths % 10 == 0
            ? String(tenths / 10)
            : "\(tenths / 10).\(tenths % 10)"
        return "\(number)\(suffixes[suffixIndex])"
    }

    private func maxSeriesValue(primary: [HistoryPoint], secondary: [HistoryPoint]) -> Double {
        var peak = 0.0
        for point in primary where point.value > peak {
            peak = point.value
        }
        for point in secondary where point.value > peak {
            peak = point.value
        }
        return peak
    }
}

private extension HistoryWindow {
    var axisStartLabel: LocalizedStringKey {
        switch self {
        case .seconds60: "-60秒"
        case .seconds120: "-2分"
        case .seconds300: "-5分"
        }
    }
}
