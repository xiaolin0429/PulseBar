import Foundation

public struct MenuBarSummary: Equatable, Sendable {
    public var cpuPercent: Double?
    public var memoryPercent: Double?
    public var diskFreeBytes: UInt64?
    public var downloadBytesPerSecond: Double?
    public var uploadBytesPerSecond: Double?
    public var severity: Severity
    public var isPaused: Bool
    public var alertingModules: Set<MenuBarModule>

    public enum Severity: Int, Sendable {
        case normal
        case warning
        case critical
    }

    public var hasAnyMetric: Bool {
        cpuPercent != nil
            || memoryPercent != nil
            || diskFreeBytes != nil
            || downloadBytesPerSecond != nil
            || uploadBytesPerSecond != nil
    }

    public init(
        cpuPercent: Double?,
        memoryPercent: Double?,
        diskFreeBytes: UInt64?,
        downloadBytesPerSecond: Double?,
        uploadBytesPerSecond: Double?,
        severity: Severity,
        isPaused: Bool = false,
        alertingModules: Set<MenuBarModule> = []
    ) {
        self.cpuPercent = cpuPercent
        self.memoryPercent = memoryPercent
        self.diskFreeBytes = diskFreeBytes
        self.downloadBytesPerSecond = downloadBytesPerSecond
        self.uploadBytesPerSecond = uploadBytesPerSecond
        self.severity = severity
        self.isPaused = isPaused
        self.alertingModules = alertingModules
    }

    public static let preview = MenuBarSummary(
        cpuPercent: 18,
        memoryPercent: 62,
        diskFreeBytes: 42 * 1_000_000_000,
        downloadBytesPerSecond: 1_800_000,
        uploadBytesPerSecond: 128_000,
        severity: .normal,
        isPaused: false,
        alertingModules: []
    )

    public static let unavailable = MenuBarSummary(
        cpuPercent: nil,
        memoryPercent: nil,
        diskFreeBytes: nil,
        downloadBytesPerSecond: nil,
        uploadBytesPerSecond: nil,
        severity: .normal,
        isPaused: false,
        alertingModules: []
    )

    public init(snapshot: SystemSnapshot, isPaused: Bool = false) {
        let cpu = snapshot.cpu.availableValue
        let memory = snapshot.memory.availableValue
        let disk = snapshot.disk.availableValue?.primaryVolume
        let network = snapshot.network.availableValue
        cpuPercent = cpu.map { $0.totalUsageRatio * 100 }
        memoryPercent = memory.map { $0.usageRatio * 100 }
        diskFreeBytes = disk?.availableCapacityBytes
        downloadBytesPerSecond = network?.downloadBytesPerSecond
        uploadBytesPerSecond = network?.uploadBytesPerSecond
        self.isPaused = isPaused

        var alerting: Set<MenuBarModule> = []
        let cpuCritical = (cpu?.totalUsageRatio ?? 0) >= 0.95
        let memoryCritical = memory?.pressure == .critical
        if cpuCritical { alerting.insert(.cpu) }
        if memoryCritical { alerting.insert(.memory) }

        if cpuCritical || memoryCritical {
            severity = .critical
        } else {
            let cpuWarning = (cpu?.totalUsageRatio ?? 0) >= 0.80
            let memoryWarning = memory?.pressure == .warning
            let diskWarning = (disk?.usageRatio ?? 0) >= 0.90
            if cpuWarning { alerting.insert(.cpu) }
            if memoryWarning { alerting.insert(.memory) }
            if diskWarning { alerting.insert(.disk) }

            if cpuWarning || memoryWarning || diskWarning {
                severity = .warning
            } else {
                severity = .normal
            }
        }
        alertingModules = alerting
    }
}
