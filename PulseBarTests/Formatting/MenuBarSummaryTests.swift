import XCTest
@testable import PulseBarCore

final class MenuBarSummaryTests: XCTestCase {
    func testCPUWarningAndCriticalSeverityAndAlertingModules() {
        let normal = MenuBarSummary(snapshot: makeSnapshot(cpuRatio: 0.79, pressure: .normal, diskAvailable: 500))
        XCTAssertEqual(normal.severity, .normal)
        XCTAssertTrue(normal.alertingModules.isEmpty)
        XCTAssertFalse(normal.isPaused)
        XCTAssertTrue(normal.hasAnyMetric)

        let warning = MenuBarSummary(
            snapshot: makeSnapshot(cpuRatio: 0.80, pressure: .normal, diskAvailable: 500),
            isPaused: true
        )
        XCTAssertEqual(warning.severity, .warning)
        XCTAssertEqual(warning.alertingModules, [.cpu])
        XCTAssertTrue(warning.isPaused)

        let critical = MenuBarSummary(
            snapshot: makeSnapshot(cpuRatio: 0.95, pressure: .warning, diskAvailable: 50)
        )
        XCTAssertEqual(critical.severity, .critical)
        XCTAssertEqual(critical.alertingModules, [.cpu])
    }

    func testUnavailableSummaryHasNoMetrics() {
        XCTAssertFalse(MenuBarSummary.unavailable.hasAnyMetric)
        XCTAssertTrue(MenuBarSummary.preview.hasAnyMetric)
    }

    private func makeSnapshot(
        cpuRatio: Double,
        pressure: MemoryPressureState,
        diskAvailable: UInt64
    ) -> SystemSnapshot {
        SystemSnapshot(
            sequence: 1,
            wallTime: Date(),
            monotonicTime: ContinuousClock().now,
            cpu: .available(
                CPUSnapshot(
                    totalUsageRatio: cpuRatio,
                    userUsageRatio: cpuRatio,
                    systemUsageRatio: 0,
                    niceUsageRatio: 0,
                    idleUsageRatio: max(0, 1 - cpuRatio),
                    perCoreUsageRatios: [cpuRatio],
                    loadAverage1m: nil,
                    loadAverage5m: nil,
                    loadAverage15m: nil
                )
            ),
            memory: .available(
                MemorySnapshot(
                    physicalTotalBytes: 1_000,
                    usedApproximationBytes: 500,
                    availableApproximationBytes: 500,
                    freeBytes: 100,
                    activeBytes: 300,
                    inactiveBytes: 100,
                    speculativeBytes: 0,
                    wiredBytes: 100,
                    compressedBytes: 0,
                    purgeableBytes: 0,
                    swapUsedBytes: nil,
                    swapTotalBytes: nil,
                    pressure: pressure
                )
            ),
            disk: .available(
                DiskSnapshot(
                    primaryVolumeID: "root",
                    volumes: [
                        VolumeSnapshot(
                            id: "root",
                            name: "Macintosh HD",
                            mountPathDisplayName: "/",
                            totalCapacityBytes: 1_000,
                            availableCapacityBytes: diskAvailable,
                            isInternal: true,
                            isLocal: true,
                            isRemovable: false
                        )
                    ],
                    aggregateReadBytesPerSecond: 0,
                    aggregateWriteBytesPerSecond: 0,
                    ioState: .available
                )
            ),
            network: .unavailable(
                MetricFailure(code: .sourceMissing, userMessageKey: "test")
            )
        )
    }
}
