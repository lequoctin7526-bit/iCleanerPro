import Foundation
import SwiftUI

@MainActor
final class AppLaunchExitViewModel: ObservableObject {
    // MARK: - Launch Performance
    @Published var coldLaunchMs: Double?
    @Published var warmLaunchMs: Double?
    @Published var resumeMs: Double?
    @Published var firstFrameMs: Double?
    @Published var splashCompletionMs: Double?
    @Published var dashboardFirstRenderMs: Double?
    @Published var dashboardLightweightReadyMs: Double?
    @Published var dashboardReadyMs: Double?
    @Published var timeToInteractiveMs: Double?
    @Published var lastFullCacheScanMs: Double?
    @Published var lastFullJunkScanMs: Double?
    @Published var dataInitMs: Double?
    @Published var assetLoadMs: Double?

    // MARK: - Exit & Background
    @Published var backgroundStatus: AppBackgroundTransitionStatus = .active
    @Published var pendingTasksCount: Int = 0
    @Published var reusableCacheValid: Bool = false
    @Published var reusableCacheAgeText: String = "Not enough data"
    @Published var reusableCacheBytes: Int64 = 0
    @Published var temporarilyReleasedMemoryBytes: Int64 = 0
    @Published var backgroundHistory: [BackgroundTransitionRecord] = []

    // MARK: - Performance History & Monitoring
    @Published var launchHistory: [LaunchMetricRecord] = []
    @Published var historyStats: LaunchHistoryStatistics = .empty
    @Published var metricKitSummary: MetricKitTelemetrySummary = .empty
    @Published var mainThreadHealth: MainThreadHealthMetrics = .empty
    @Published var lastAuditReport: LaunchOptimizationAuditReport?

    // MARK: - Quick App Launcher
    @Published var quickLaunchApps: [QuickLaunchAppItem] = []
    @Published var lastLaunchFeedback: String?

    // MARK: - Settings
    @Published var settings: AppLifecycleSettings = .default

    // MARK: - UI State
    @Published var isAnalyzing: Bool = false
    @Published var isOptimizingLaunch: Bool = false
    @Published var isOptimizingBackground: Bool = false
    @Published var actionFeedbackBanner: String?

    @Published var showQuickLauncherSheet: Bool = false
    @Published var showAppCloseAssistantSheet: Bool = false
    @Published var showSettingsSheet: Bool = false
    @Published var showAutoCleanSheet: Bool = false

    private let launchService = AppLaunchOptimizerService.shared
    private let exitService = AppExitOptimizerService.shared
    private let launcherService = QuickAppLauncherService.shared
    private let memoryService = MemoryMonitorService()
    private let deviceService = DeviceMonitorService()

    init() {
        refreshStateSync()
    }

    // MARK: - Refresh Telemetry

    func refreshStateSync() {
        settings = launchService.loadSettings()
        coldLaunchMs = launchService.currentColdLaunchMs
        warmLaunchMs = launchService.currentWarmLaunchMs
        resumeMs = launchService.currentResumeMs
        firstFrameMs = launchService.currentFirstFrameMs
        splashCompletionMs = launchService.currentSplashCompletionMs
        dashboardFirstRenderMs = launchService.currentDashboardFirstRenderMs
        dashboardLightweightReadyMs = launchService.currentDashboardLightweightReadyMs
        dashboardReadyMs = launchService.currentDashboardReadyMs
        timeToInteractiveMs = launchService.currentTimeToInteractiveMs
        lastFullCacheScanMs = launchService.lastFullCacheScanMs
        lastFullJunkScanMs = launchService.lastFullJunkScanMs
        dataInitMs = launchService.currentDataInitMs
        assetLoadMs = launchService.currentAssetLoadMs

        launchHistory = launchService.loadLaunchHistory()
        historyStats = launchService.computeHistoryStatistics(from: launchHistory)
        metricKitSummary = launchService.loadMetricKitSummary()

        backgroundStatus = exitService.currentTransitionStatus
        pendingTasksCount = exitService.pendingCancellableTaskCount
        temporarilyReleasedMemoryBytes = exitService.lastTemporarilyReleasedMemoryBytes
        backgroundHistory = exitService.loadBackgroundHistory()

        if let cached = launchService.loadDashboardSnapshot() {
            let age = max(0, Date().timeIntervalSince(cached.capturedAt))
            let valid = cached.isValid(ttlSeconds: launchService.defaultDashboardCacheTTLSeconds)
            reusableCacheValid = valid
            reusableCacheAgeText = valid
                ? "Hợp lệ (còn hạn • \(Int(age)) giây trước)"
                : "Đã hết hạn (\(Int(age)) giây trước)"
            reusableCacheBytes = cached.appCacheBytes + ImageCacheManager.shared.estimatedBytesUsed
        } else {
            reusableCacheValid = false
            reusableCacheAgeText = "Not enough data"
            reusableCacheBytes = ImageCacheManager.shared.estimatedBytesUsed
        }

        quickLaunchApps = launcherService.loadApps()
    }

    func refreshAllAsync() async {
        refreshStateSync()
        mainThreadHealth = await launchService.captureMainThreadHealth(
            memoryService: memoryService,
            deviceService: deviceService
        )
    }

    // MARK: - Main Actions (Section 7)

    func analyzeLaunchPerformance() async {
        guard !isAnalyzing else { return }
        isAnalyzing = true
        defer { isAnalyzing = false }

        let report = await launchService.analyzeLaunchPerformance()
        lastAuditReport = report
        mainThreadHealth = await launchService.captureMainThreadHealth(
            memoryService: memoryService,
            deviceService: deviceService
        )
        refreshStateSync()

        if let latency = report.mainThreadLatencyMs {
            actionFeedbackBanner = "Phân tích hoàn tất: Độ trễ Main Thread \(String(format: "%.1f ms", latency))."
        } else {
            actionFeedbackBanner = "Đã hoàn tất phân tích khởi chạy phiên hiện tại."
        }
        HapticManager.notification(type: .success)
    }

    func optimizeBoosterProLaunch() async {
        guard !isOptimizingLaunch else { return }
        isOptimizingLaunch = true
        defer { isOptimizingLaunch = false }

        let applied = await launchService.optimizeBoosterProLaunch()
        await refreshAllAsync()
        actionFeedbackBanner = applied.first ?? "Đã áp dụng tối ưu khởi chạy cho Booster Pro."
        HapticManager.notification(type: .success)
    }

    func optimizeBackgroundBehavior() async {
        guard !isOptimizingBackground else { return }
        isOptimizingBackground = true
        defer { isOptimizingBackground = false }

        let record = await exitService.optimizeBackgroundBehaviorNow()
        await refreshAllAsync()
        actionFeedbackBanner = "Tối ưu nền hoàn tất: giải phóng \(ByteFormatterUtil.formatMemorySize(UInt64(max(0, record.releasedMemoryBytes)))), bảo toàn dữ liệu người dùng."
        HapticManager.notification(type: .success)
    }

    // MARK: - Settings Persistence

    func updateSettings(_ newSettings: AppLifecycleSettings) {
        settings = newSettings
        launchService.saveSettings(newSettings)
        refreshStateSync()
    }

    func resetSettingsToDefaults() {
        settings = launchService.resetSettingsToDefaults()
        refreshStateSync()
        actionFeedbackBanner = "Đã khôi phục cài đặt mặc định."
    }

    func clearPerformanceHistory() {
        launchService.clearLaunchHistory()
        refreshStateSync()
    }

    func clearBackgroundHistory() {
        exitService.clearBackgroundHistory()
        refreshStateSync()
    }

    // MARK: - Quick App Launcher Operations

    func validateQuickAppURL(_ urlString: String) -> QuickLaunchValidationResult {
        launcherService.validateURLString(urlString)
    }

    func addQuickLaunchApp(name: String, urlString: String, iconName: String, accentHex: String) {
        _ = launcherService.addApp(name: name, urlString: urlString, iconName: iconName, accentHex: accentHex)
        quickLaunchApps = launcherService.loadApps()
    }

    func deleteQuickLaunchApps(at offsets: IndexSet) {
        launcherService.removeApps(at: offsets)
        quickLaunchApps = launcherService.loadApps()
    }

    func removeQuickLaunchApp(id: UUID) {
        launcherService.removeApp(id: id)
        quickLaunchApps = launcherService.loadApps()
    }

    func moveQuickLaunchApps(from source: IndexSet, to destination: Int) {
        launcherService.moveApps(from: source, to: destination)
        quickLaunchApps = launcherService.loadApps()
    }

    func launchQuickApp(_ item: QuickLaunchAppItem) async {
        let result = await launcherService.launchApp(item)
        quickLaunchApps = launcherService.loadApps()
        lastLaunchFeedback = result.message
        if result.status == .openedSystemHandoff {
            HapticManager.impact(style: .light)
        } else {
            HapticManager.notification(type: .warning)
        }
    }

    // MARK: - Formatting Helpers (Strict Real Data, Never Fabricated)

    func formatMs(_ ms: Double?) -> String {
        guard let value = ms, value.isFinite, value > 0 else {
            return "Not enough data"
        }
        if value >= 1000 {
            return String(format: "%.2f s", value / 1000.0)
        }
        return String(format: "%.0f ms", value)
    }

    func formatPreciseMs(_ ms: Double?) -> String {
        guard let value = ms, value.isFinite, value >= 0 else {
            return "Not enough data"
        }
        return String(format: "%.1f ms", value)
    }
}
