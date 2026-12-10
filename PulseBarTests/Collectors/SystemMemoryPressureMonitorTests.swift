import os
import XCTest
@testable import PulseBarCore

final class SystemMemoryPressureMonitorTests: XCTestCase {
    func testInitialPressureInjectionAndStopReset() async {
        let states: [(MemoryPressureState?, MemoryPressureState)] = [
            (nil, .unknown),
            (.normal, .normal),
            (.warning, .warning),
            (.critical, .critical),
            (.unknown, .unknown)
        ]

        for (injected, expected) in states {
            let monitor = SystemMemoryPressureMonitor(initialPressureReader: { injected })
            let current = await monitor.currentPressure()
            XCTAssertEqual(current, expected)
            await monitor.stop()
        }
    }

    func testStopCancelsSourceAndReReadsInitialPressureOnNextStart() async {
        let nextState = OSAllocatedUnfairLock<MemoryPressureState>(initialState: .warning)
        let monitor = SystemMemoryPressureMonitor {
            nextState.withLock { $0 }
        }

        let first = await monitor.currentPressure()
        XCTAssertEqual(first, .warning)

        await monitor.stop()
        nextState.withLock { $0 = .normal }

        let afterRestart = await monitor.currentPressure()
        XCTAssertEqual(afterRestart, .normal)
        await monitor.stop()
    }
}
