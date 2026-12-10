import Foundation

public enum MetricFormatter {
    public struct TwoLineColumn: Equatable, Sendable {
        public let top: String
        public let bottom: String
        public let minWidth: Int

        public init(top: String, bottom: String, minWidth: Int = 0) {
            self.top = top
            self.bottom = bottom
            self.minWidth = minWidth
        }
    }

    private static let binaryByteFormatter = LockedByteCountFormatter(countStyle: .binary)
    private static let decimalByteFormatter = LockedByteCountFormatter(countStyle: .decimal)

    public static func bytes(
        _ value: UInt64,
        unitSystem: UnitSystem = .mixedDefault
    ) -> String {
        let formatter = unitSystem == .decimal ? decimalByteFormatter : binaryByteFormatter
        return formatter.string(fromByteCount: Int64(clamping: value))
    }

    public static func bytesPerSecond(
        _ value: Double,
        unitSystem: UnitSystem = .mixedDefault
    ) -> String {
        guard value.isFinite, value >= 0 else { return "—" }
        let formatter = unitSystem == .binary ? binaryByteFormatter : decimalByteFormatter
        return "\(formatter.string(fromByteCount: Int64(value)))/s"
    }

    public static func compactPercent(_ value: Double, decimals: Bool) -> String {
        guard value.isFinite else { return "—" }
        if !decimals {
            return "\(Int(value.rounded()))%"
        }
        let tenths = Int((value * 10).rounded())
        let whole = tenths / 10
        let frac = abs(tenths % 10)
        return "\(whole).\(frac)%"
    }

    public static func compactBytes(
        _ value: UInt64,
        unitSystem: UnitSystem = .mixedDefault
    ) -> String {
        let base = unitSystem == .decimal ? 1_000.0 : 1_024.0
        return compactMagnitude(Double(value), base: base)
    }

    public static func compactBytesPerSecond(
        _ value: Double,
        unitSystem: UnitSystem = .mixedDefault
    ) -> String {
        guard value.isFinite, value >= 0 else { return "—" }
        let base = unitSystem == .binary ? 1_024.0 : 1_000.0
        return "\(compactMagnitude(value, base: base))/s"
    }

    /// 按每列较长一行的字符数补空格，拼成单一双行字符串，供等宽字体绘制。
    /// 列间距不小于零；整体作为一个标签可避免菜单栏只取到部分子视图。
    public static func twoLineLabel(
        columns: [TwoLineColumn],
        spacing: Int = 1
    ) -> String {
        guard !columns.isEmpty else { return "" }

        let paddedColumns = columns.map { column in
            let width = max(column.top.count, column.bottom.count, column.minWidth)
            return (
                top: centered(column.top, width: width),
                bottom: centered(column.bottom, width: width)
            )
        }
        let separator = String(repeating: " ", count: max(spacing, 0))

        return paddedColumns.map(\.top).joined(separator: separator)
            + "\n"
            + paddedColumns.map(\.bottom).joined(separator: separator)
    }

    /// 按基数缩放并选用短后缀，处理舍入后进位；超大值封顶为 999P+ 以限制宽度。
    private static func compactMagnitude(_ value: Double, base: Double) -> String {
        let suffixes = ["B", "K", "M", "G", "T", "P"]
        var scaled = max(value, 0)
        var suffixIndex = 0

        while scaled >= base, suffixIndex < suffixes.count - 1 {
            scaled /= base
            suffixIndex += 1
        }

        if scaled >= 999.5, suffixIndex == suffixes.count - 1 {
            return "999P+"
        }

        var number = compactNumber(scaled)
        if number == String(Int(base)), suffixIndex < suffixes.count - 1 {
            scaled /= base
            suffixIndex += 1
            number = compactNumber(scaled)
        }
        return number + suffixes[suffixIndex]
    }

    private static func compactNumber(_ value: Double) -> String {
        let rounded = value.rounded()
        if value >= 10 || abs(value - rounded) < 0.05 {
            return String(Int(rounded))
        }
        return String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    private static func centered(_ value: String, width: Int) -> String {
        let padding = max(width - value.count, 0)
        let leading = padding / 2
        let trailing = padding - leading
        return String(repeating: " ", count: leading)
            + value
            + String(repeating: " ", count: trailing)
    }
}

private final class LockedByteCountFormatter: @unchecked Sendable {
    private let lock = NSLock()
    private let formatter: ByteCountFormatter

    init(countStyle: ByteCountFormatter.CountStyle) {
        let instance = ByteCountFormatter()
        instance.countStyle = countStyle
        self.formatter = instance
    }

    func string(fromByteCount count: Int64) -> String {
        lock.lock()
        defer { lock.unlock() }
        return formatter.string(fromByteCount: count)
    }
}
