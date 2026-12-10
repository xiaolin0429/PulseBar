import Foundation

public struct TrendSample: Equatable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public enum TrendSamples {
    /// 将按序排列的历史点按单调时钟映射到指定历史窗口的归一化坐标。
    /// 横轴 1.0 对齐窗口终点（默认取最新点），0.0 对齐终点减去窗口时长；纵轴按正数 upperBound 缩放并夹紧到 0…1。
    public static func make(
        _ points: [HistoryPoint],
        upperBound: Double,
        historyWindow: HistoryWindow,
        windowEnd: ContinuousClock.Instant? = nil
    ) -> [TrendSample] {
        guard upperBound.isFinite, upperBound > 0 else { return [] }
        guard let end = windowEnd ?? points.last?.monotonicTime else { return [] }
        let windowSeconds = historyWindow.duration.secondsValue
        guard windowSeconds > 0 else { return [] }
        return points.map { point in
            let ageSeconds = point.monotonicTime.duration(to: end).secondsValue
            let x = min(1, max(0, 1.0 - (ageSeconds / windowSeconds)))
            let y = min(1, max(0, point.value / upperBound))
            return TrendSample(x: x, y: y)
        }
    }
}
