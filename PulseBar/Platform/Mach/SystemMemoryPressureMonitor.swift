import Darwin
import Dispatch

public protocol MemoryPressureReading: Sendable {
    func currentPressure() async -> MemoryPressureState
}

public actor SystemMemoryPressureMonitor: MemoryPressureReading {
    private let initialPressureReader: @Sendable () -> MemoryPressureState?
    private var source: DispatchSourceMemoryPressure?
    private var state: MemoryPressureState = .unknown

    public init(
        initialPressureReader: @escaping @Sendable () -> MemoryPressureState? = SystemMemoryPressureMonitor.readSystemPressureLevel
    ) {
        self.initialPressureReader = initialPressureReader
    }

    public static func readSystemPressureLevel() -> MemoryPressureState? {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else {
            return nil
        }
        switch level {
        case 1:
            return .normal
        case 2:
            return .warning
        case 4:
            return .critical
        default:
            return .unknown
        }
    }

    public func currentPressure() -> MemoryPressureState {
        startIfNeeded()
        return state
    }

    public func stop() {
        source?.cancel()
        source = nil
        state = .unknown
    }

    /// 只注册一个低优先级压力事件源，用事件更新代替周期查询。
    private func startIfNeeded() {
        guard source == nil else { return }
        state = initialPressureReader() ?? .unknown
        let newSource = DispatchSource.makeMemoryPressureSource(
            eventMask: [.normal, .warning, .critical],
            queue: DispatchQueue(label: "com.pulsebar.memory-pressure", qos: .utility)
        )
        newSource.setEventHandler { [weak self] in
            Task { await self?.consumeEvent() }
        }
        source = newSource
        newSource.resume()
    }

    private func consumeEvent() {
        guard let data = source?.data else { return }
        if data.contains(.critical) {
            state = .critical
        } else if data.contains(.warning) {
            state = .warning
        } else if data.contains(.normal) {
            state = .normal
        }
    }
}
