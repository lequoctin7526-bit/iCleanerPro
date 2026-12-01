import Foundation
import SwiftUI

/// Progressive 3-stage Dashboard ViewModel:
/// - Stage A: Immediate UI render with valid cached non-sensitive summary (never stale RAM/CPU).
/// - Stage B: Lightweight O(1) device metrics (thermal, battery, volume capacity, RAM) after first frame.
/// - Stage C: Background FileSystemScannerActor cache/junk/sandbox scans with cancellation & generation guards.
@MainActor
final class DashboardViewModel: ObservableObject {
    @Published var storageInfo: DeviceStorageInfo = .empty
    @Published var ramSnapshot: RAMSnapshot = .empty
    @Published var cpuMetrics: CPUMetrics = .empty
    @Published var appCacheBytes: Int64 = 0
    @Published var junkBytes: Int64 = 0
    @Published var optimizationScore: Double = 0.0

    // Progressive stage flags (no full-screen blocking spinner)
    @Published var hasRenderedStageA: Bool = false
    @Published var hasLiveDeviceMetrics: Bool = false
    @Published var hasLoadedStorageCapacity: Bool = false
    @Published var isShowingCachedSummary: Bool = false
    @Published var isScanningBackgroundFiles: Bool = false
    @Published var isRefreshing: Bool = false

    @Published var lastUpdatedText: String = "Đang khởi tạo..."
    @Published var cachedSummaryLabel: String?
    @Published var errorMessage: String?

    private let storageService = StorageManagerService()
    private let memoryService = MemoryMonitorService()
    private let deviceService = DeviceMonitorService()
    private let cacheService = CacheCleanerService()
    private let junkService = JunkCleanerService()

    private var expensiveScanTask: Task<Void, Never>?
    private var scanGeneration: UInt64 = 0
    private var hasCompletedInitialAppear = false

    init() {
        // Stage A runs immediately in O(1) with ZERO recursive FileManager enumeration.
        prepareStageAImmediateState()
    }

    // MARK: - Stage A: Immediate Dashboard Rendering (O(1), Non-Blocking)

    func prepareStageAImmediateState() {
        let launchOptimizer = AppLaunchOptimizerService.shared

        // Never populate stale RAM or CPU readings as current readings.
        hasLiveDeviceMetrics = false

        if let cached = launchOptimizer.loadDashboardSnapshot(),
           cached.isValid(ttlSeconds: 3600) {
            // Load non-sensitive storage/cache/junk summary and clearly label its saved timestamp.
            self.storageInfo = DeviceStorageInfo(
                totalBytes: cached.totalStorageBytes,
                availableBytes: cached.availableStorageBytes,
                importantAvailableBytes: cached.importantAvailableBytes,
                opportunisticAvailableBytes: cached.availableStorageBytes,
                appSandboxUsedBytes: cached.appSandboxUsedBytes,
                timestamp: cached.capturedAt
            )
            self.appCacheBytes = cached.appCacheBytes
            self.junkBytes = cached.junkBytes
            self.optimizationScore = cached.optimizationScore
            self.hasLoadedStorageCapacity = cached.totalStorageBytes > 0
            self.isShowingCachedSummary = true

            let timeText = Self.formatTime(cached.capturedAt)
            self.cachedSummaryLabel = "Dữ liệu đã lưu lúc \(timeText)"
            self.lastUpdatedText = "Dữ liệu lưu lúc \(timeText)"
        } else {
            // Instant non-recursive O(1) cache summary while Stage B & C run asynchronously.
            let instant = cacheService.lightweightCacheSummary()
            self.appCacheBytes = instant.totalInstantBytes
            self.isShowingCachedSummary = false
            self.cachedSummaryLabel = nil
            self.lastUpdatedText = "Đang đọc thông số thiết bị..."
        }

        self.hasRenderedStageA = true
    }

    // MARK: - Lifecycle Entry Point (Stage A -> Stage B -> Stage C)

    func onDashboardFirstAppear() {
        AppLaunchOptimizerService.shared.markDashboardFirstRender()

        guard !hasCompletedInitialAppear else {
            // Returning to Dashboard tab: refresh lightweight live metrics only (do not re-run heavy scans).
            loadStageBLightweightMetrics()
            return
        }
        hasCompletedInitialAppear = true

        // Yield one runloop turn so Stage A commits its first usable frame immediately before Stage B runs.
        Task { @MainActor [weak self] in
            guard let self else { return }
            await Task.yield()
            self.loadStageBLightweightMetrics()

            // Notify Auto Clean coordinator ONLY after Dashboard is visible and usable.
            AutoCleanAppOpenCoordinator.shared.markDashboardBecameUsable()

            // Trigger Stage C only if cached summary is missing or expired (avoid redundant full scan on every open).
            let cached = AppLaunchOptimizerService.shared.validCachedDashboard()
            if cached == nil {
                await self.runStageCBackgroundScans(force: false)
            } else {
                AppLaunchOptimizerService.shared.markDashboardReady(usedCachedSnapshot: true)
            }
        }
    }

    // MARK: - Stage B: Lightweight Device Information (O(1), Zero Disk Recursion)

    func loadStageBLightweightMetrics() {
        let storage = storageService.fetchLightweightVolumeInfo(knownSandboxBytes: storageInfo.appSandboxUsedBytes)
        let ram = memoryService.captureSnapshot()
        let cpu = deviceService.collectCPUMetrics()

        self.storageInfo = storage
        self.ramSnapshot = ram
        self.cpuMetrics = cpu
        self.hasLoadedStorageCapacity = true
        self.hasLiveDeviceMetrics = true

        // Recompute score using live metrics + preserved previous cache/junk totals (never erasing valid values).
        self.optimizationScore = computeRealHealthScore(
            storage: storage,
            ram: ram,
            cpu: cpu,
            cleanableBytes: appCacheBytes + junkBytes
        )

        if !isShowingCachedSummary {
            self.lastUpdatedText = "Cập nhật lúc \(Self.formatTime(Date()))"
        }

        AppLaunchOptimizerService.shared.markDashboardLightweightReady()
    }

    // MARK: - Stage C: Deferred Background Expensive Scans (FileSystemScannerActor)

    func runStageCBackgroundScans(force: Bool = false) async {
        // Prevent simultaneous duplicate scans when a scan is already running and not explicitly forced.
        if isScanningBackgroundFiles && !force {
            return
        }

        // Cancel any superseded scan and advance generation token so stale results can never overwrite newer data.
        expensiveScanTask?.cancel()
        scanGeneration &+= 1
        let expectedGeneration = scanGeneration

        isScanningBackgroundFiles = true
        isRefreshing = force

        let startTime = CFAbsoluteTimeGetCurrent()
        let storageSvc = storageService

        let task = Task { [weak self] in
            async let cacheResult = FileSystemScannerActor.shared.scanCachePartitions(force: force)
            async let junkResult = FileSystemScannerActor.shared.scanSandboxJunk(force: force)
            async let sandboxBytes = FileSystemScannerActor.shared.calculateSandboxSize(force: force)

            let (cacheScan, junkScan, sandboxUsed) = await (cacheResult, junkResult, sandboxBytes)

            guard !Task.isCancelled else { return }

            let cleanableCache = cacheScan.partitions
                .filter(\.isDeletable)
                .reduce(Int64(0)) { $0 + $1.sizeBytes }
            let totalJunk = junkScan.items.reduce(Int64(0)) { $0 + $1.sizeBytes }

            await MainActor.run {
                guard let self, self.scanGeneration == expectedGeneration, !Task.isCancelled else { return }

                let updatedStorage = storageSvc.fetchLightweightVolumeInfo(knownSandboxBytes: sandboxUsed)
                let score = self.computeRealHealthScore(
                    storage: updatedStorage,
                    ram: self.ramSnapshot,
                    cpu: self.cpuMetrics,
                    cleanableBytes: cleanableCache + totalJunk
                )

                self.storageInfo = updatedStorage
                self.appCacheBytes = cleanableCache
                self.junkBytes = totalJunk
                self.optimizationScore = score
                self.isShowingCachedSummary = false
                self.cachedSummaryLabel = nil
                self.isScanningBackgroundFiles = false
                self.isRefreshing = false

                let now = Date()
                self.lastUpdatedText = "Cập nhật lúc \(Self.formatTime(now))"

                let dataInitMs = max(0.1, (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0)
                let launchOptimizer = AppLaunchOptimizerService.shared
                launchOptimizer.recordStartupBreakdown(dataInitMs: dataInitMs, assetLoadMs: 0)
                launchOptimizer.saveDashboardSnapshot(
                    DashboardCachedSnapshot(
                        totalStorageBytes: updatedStorage.totalBytes,
                        availableStorageBytes: updatedStorage.availableBytes,
                        importantAvailableBytes: updatedStorage.importantAvailableBytes,
                        appSandboxUsedBytes: sandboxUsed,
                        appCacheBytes: cleanableCache,
                        junkBytes: totalJunk,
                        optimizationScore: score,
                        capturedAt: now
                    )
                )
                launchOptimizer.markDashboardReady(usedCachedSnapshot: cacheScan.fromCache && junkScan.fromCache)
            }
        }

        expensiveScanTask = task
        AppExitOptimizerService.shared.registerCancellableTask(id: "dashboard_stage_c_scan", task: task)
        await task.value
        AppExitOptimizerService.shared.unregisterCancellableTask(id: "dashboard_stage_c_scan")

        if scanGeneration == expectedGeneration {
            isScanningBackgroundFiles = false
            isRefreshing = false
        }
    }

    /// Explicit refresh triggered by pull-to-refresh or Toolbar button.
    /// Preserves existing valid values on screen while refreshing progressively.
    func refreshDashboard(force: Bool = false) async {
        errorMessage = nil
        loadStageBLightweightMetrics()
        await runStageCBackgroundScans(force: force)
    }

    func cancelBackgroundScans() {
        expensiveScanTask?.cancel()
        expensiveScanTask = nil
        isScanningBackgroundFiles = false
        isRefreshing = false
    }

    /// Computes a transparent, real-metrics-backed health percentage (0.0 – 1.0).
    private func computeRealHealthScore(
        storage: DeviceStorageInfo,
        ram: RAMSnapshot,
        cpu: CPUMetrics,
        cleanableBytes: Int64
    ) -> Double {
        var score = 1.0

        // 1. Storage pressure penalty
        if storage.totalBytes > 0 {
            if storage.freePercentage < 0.08 {
                score -= 0.30
            } else if storage.freePercentage < 0.15 {
                score -= 0.18
            } else if storage.freePercentage < 0.25 {
                score -= 0.08
            }
        }

        // 2. RAM pressure penalty (only when live RAM reading is available)
        if ram.totalPhysicalBytes > 0 {
            if ram.usedRatio > 0.88 {
                score -= 0.22
            } else if ram.usedRatio > 0.72 {
                score -= 0.10
            }
        }

        // 3. Thermal state penalty
        switch cpu.thermalState {
        case .critical: score -= 0.25
        case .serious: score -= 0.16
        case .fair: score -= 0.06
        case .nominal: break
        @unknown default: break
        }

        // 4. Accumulated sandbox cache/junk penalty (50 MB+ lowers score up to 15%)
        let mb50: Double = 50 * 1_048_576
        let junkPenalty = min(0.15, Double(cleanableBytes) / mb50 * 0.15)
        score -= junkPenalty

        return min(1.0, max(0.15, score))
    }

    var deviceStatusSummary: String {
        guard hasLiveDeviceMetrics || isShowingCachedSummary else {
            return "Đang tải trạng thái thiết bị..."
        }
        if optimizationScore >= 0.85 {
            return "Thiết bị đang hoạt động tối ưu"
        } else if optimizationScore >= 0.60 {
            return "Có một số mục có thể tối ưu thêm"
        } else {
            return "Nên dọn dẹp và giải phóng tài nguyên"
        }
    }

    private static func formatTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeStyle = .medium
        return formatter.string(from: date)
    }
}
