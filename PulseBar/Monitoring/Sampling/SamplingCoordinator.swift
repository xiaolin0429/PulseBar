import Foundation

public actor SamplingCoordinator {
    public typealias Delivery = @MainActor @Sendable (SystemSnapshot, DashboardHistory) -> Void

    private let cpuCollector: CPUCollector
    private let memoryCollector: MemoryCollector
    private let diskCollector: DiskCollector
    private let networkCollector: NetworkCollector
    private let clock = ContinuousClock()
    private var historyStore = HistoryStore()
    private var snapshotNormalizer = SnapshotNormalizer()
    private var refreshPolicy: RefreshPolicy = .adaptive
    private var historyWindow: HistoryWindow = .seconds60
    private var dashboardVisible = false
    private var isPaused = false
    private var isSleeping = false
    private var sequence: UInt64 = 0
    private var samplingTask: Task<Void, Never>?
    private var delivery: Delivery?
    private var lastSnapshot: SystemSnapshot?

    public init(
        cpuCollector: CPUCollector = CPUCollector(),
        memoryCollector: MemoryCollector = MemoryCollector(),
        diskCollector: DiskCollector = DiskCollector(),
        networkCollector: NetworkCollector = NetworkCollector()
    ) {
        self.cpuCollector = cpuCollector
        self.memoryCollector = memoryCollector
        self.diskCollector = diskCollector
        self.networkCollector = networkCollector
    }

    public func start(delivery: @escaping Delivery) async {
        self.delivery = delivery
        guard samplingTask == nil else { return }
        await sampleOnce()
        scheduleLoop()
    }

    public func stop() {
        samplingTask?.cancel()
        samplingTask = nil
        delivery = nil
    }

    public func pause() {
        isPaused = true
        samplingTask?.cancel()
        samplingTask = nil
    }

    public func resume() async {
        guard isPaused else { return }
        isPaused = false
        await resetRateBaselines()
        await sampleOnce()
        scheduleLoop()
    }

    public func prepareForSleep() {
        isSleeping = true
        samplingTask?.cancel()
        samplingTask = nil
    }

    /// 唤醒后重置速率和旧值基线；用户此前已暂停时仍保持暂停。
    public func resumeAfterWake() async {
        isSleeping = false
        await resetRateBaselines()
        guard !isPaused else { return }
        await sampleOnce()
        scheduleLoop()
    }

    public func setDashboardVisible(_ visible: Bool) async {
        guard dashboardVisible != visible else { return }
        dashboardVisible = visible
        restartLoopIfRunning()
        if visible, isPaused, let snapshot = lastSnapshot, let delivery {
            let history = historyStore.snapshot(
                endingAt: snapshot.monotonicTime,
                window: historyWindow
            )
            await delivery(snapshot, history)
        }
    }

    public func setRefreshPolicy(_ policy: RefreshPolicy) {
        guard refreshPolicy != policy else { return }
        refreshPolicy = policy
        restartLoopIfRunning()
    }

    public func setHistoryWindow(_ window: HistoryWindow) async {
        guard historyWindow != window else { return }
        historyWindow = window
        guard dashboardVisible, let snapshot = lastSnapshot, let delivery else { return }
        let history = historyStore.snapshot(
            endingAt: snapshot.monotonicTime,
            window: historyWindow
        )
        await delivery(snapshot, history)
    }

    public func volumeConfigurationChanged() async {
        await diskCollector.invalidateVolumes()
    }

    public func resetNetworkSessionTotals() async {
        await networkCollector.resetSessionTotals()
        snapshotNormalizer.resetNetworkSessionTotals()
        guard let snapshot = lastSnapshot else { return }
        let updatedNetwork: MetricValue<NetworkSnapshot>
        switch snapshot.network {
        case let .available(network):
            updatedNetwork = .available(network.withResetSessionTotals())
        case let .stale(network, age):
            updatedNetwork = .stale(network.withResetSessionTotals(), age: age)
        case .warmingUp, .unavailable:
            updatedNetwork = snapshot.network
        }
        let updatedSnapshot = SystemSnapshot(
            sequence: snapshot.sequence,
            wallTime: snapshot.wallTime,
            monotonicTime: snapshot.monotonicTime,
            cpu: snapshot.cpu,
            memory: snapshot.memory,
            disk: snapshot.disk,
            network: updatedNetwork
        )
        lastSnapshot = updatedSnapshot
        guard dashboardVisible, let delivery else { return }
        let history = historyStore.snapshot(
            endingAt: updatedSnapshot.monotonicTime,
            window: historyWindow
        )
        await delivery(updatedSnapshot, history)
    }

    public func sampleNow() async {
        guard !isPaused, !isSleeping else { return }
        await sampleOnce()
    }

    /// 创建带容差的周期任务，每次采样结束后再等待下一轮，减少无谓唤醒。
    /// 已存在任务、暂停或睡眠时不重复创建循环。
    private func scheduleLoop() {
        guard samplingTask == nil, !isPaused, !isSleeping else { return }
        let interval = refreshPolicy.interval(dashboardVisible: dashboardVisible)
        let tolerance = dashboardVisible ? (interval / 10) : (interval / 4)
        samplingTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: interval, tolerance: tolerance)
                } catch {
                    break
                }
                guard !Task.isCancelled else { break }
                await self?.sampleOnce()
            }
        }
    }

    private func restartLoopIfRunning() {
        guard samplingTask != nil else { return }
        samplingTask?.cancel()
        samplingTask = nil
        scheduleLoop()
    }

    /// 并行读取四类指标，统一快照序号和时间戳，再归一化、存历史并投递主线程。
    /// 面板隐藏时只投递空历史，不构造绘图数组；整轮耗时超过 20 ms 时记录日志。
    private func sampleOnce() async {
        let instant = clock.now
        let started = instant
        sequence &+= 1
        async let cpuValue = cpuCollector.sample()
        async let memoryValue = memoryCollector.sample()
        async let diskValue = diskCollector.sample(at: instant)
        async let networkValue = networkCollector.sample(at: instant)
        let (cpu, memory, disk, network) = await (
            cpuValue,
            memoryValue,
            diskValue,
            networkValue
        )
        let rawSnapshot = SystemSnapshot(
            sequence: sequence,
            wallTime: Date(),
            monotonicTime: instant,
            cpu: cpu,
            memory: memory,
            disk: disk,
            network: network
        )
        let snapshot = snapshotNormalizer.normalize(rawSnapshot)
        lastSnapshot = snapshot
        historyStore.append(snapshot)
        let history = dashboardVisible
            ? historyStore.snapshot(endingAt: instant, window: historyWindow)
            : .empty
        if let delivery {
            await delivery(snapshot, history)
        }
        let elapsed = started.duration(to: clock.now).secondsValue * 1_000
        if elapsed > 20 {
            PulseBarLog.sampling.notice("Sampling exceeded budget: \(elapsed, format: .fixed(precision: 2)) ms")
        }
    }

    /// 清除短期旧值缓存及 CPU、磁盘、网络差分基线，隔离暂停或睡眠前的数据。
    private func resetRateBaselines() async {
        snapshotNormalizer.reset()
        await cpuCollector.resetBaseline()
        await diskCollector.resetBaseline()
        await networkCollector.resetBaseline()
    }
}
