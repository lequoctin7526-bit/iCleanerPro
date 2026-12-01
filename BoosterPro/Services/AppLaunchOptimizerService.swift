import Foundation
import MetricKit
import os.signpost
import UIKit

/// Dedicated MetricKit delegate receiving Apple's periodic (~24h) aggregated diagnostics & performance payloads.
final class BoosterMetricKitReceiver: NSObject, MXMetricManagerSubscriber {
    var onPayloadReceived: ((MetricKitTelemetrySummary) -> Void)?

    func didReceive(_ payloads: [MXMetricPayload]) {
        guard !payloads.isEmpty else { return }

        var latestLaunchMs: Double?
        var latestResumeMs: Double?
        var latestHangMs: Double?
        var latestHitchRatio: Double?
        var latestPeakMemory: Int64?
        var latestCPUTime: Double?

        for payload in payloads {
            if let launchMetrics = payload.applicationLaunchMetrics {
                if let avgFirstDraw = Self.averageDurationMs(from: launchMetrics.histogrammedTimeToFirstDraw) {
                    latestLaunchMs = avgFirstDraw
                }
                if let avgResume = Self.averageDurationMs(from: launchMetrics.histogrammedApplicationResumeTime) {
                    latestResumeMs = avgResume
                }
            }

            if let responsiveness = payload.applicationResponsivenessMetrics {
                if let avgHang = Self.averageDurationMs(from: responsiveness.histogrammedApplicationHangTime) {
                    latestHangMs = avgHang
                }
            }

            if let animation = payload.animationMetrics {
                latestHitchRatio = animation.scrollHitchTimeRatio.value
            }

            if let memory = payload.memoryMetrics {
                latestPeakMemory = Int64(memory.peakMemoryUsage.converted(to: .bytes).value)
            }

            if let cpu = payload.cpuMetrics {
                latestCPUTime = cpu.cumulativeCPUTime.converted(to: .seconds).value
            }
        }

        let summary = MetricKitTelemetrySummary(
            lastReceivedDate: Date(),
            averageLaunchTimeMs: latestLaunchMs,
            averageResumeTimeMs: latestResumeMs,
            cumulativeHangTimeMs: latestHangMs,
            animationHitchTimeRatio: latestHitchRatio,
            peakMemoryBytes: latestPeakMemory,
            cumulativeCPUTimeSeconds: latestCPUTime,
            payloadCount: payloads.count
        )

        onPayloadReceived?(summary)
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        // Diagnostics payloads (hangs/crashes) are logged locally without sending data off-device.
        guard !payloads.isEmpty else { return }
        Task {
            await DiagnosticLogger.shared.log(
                "Received \(payloads.count) MetricKit diagnostic payload(s) on-device.",
                category: "PerformanceMonitor"
            )
        }
    }

    private static func averageDurationMs(from histogram: MXHistogram<UnitDuration>) -> Double? {
        var totalWeightedMs: Double = 0
        var totalSamples: Double = 0

        let enumerator = histogram.bucketEnumerator
        while let bucket = enumerator.nextObject() as? MXHistogramBucket<UnitDuration> {
            let startMs = bucket.bucketStart.converted(to: .milliseconds).value
            let endMs = bucket.bucketEnd.converted(to: .milliseconds).value
            let midpoint = (startMs + endMs) / 2.0
            let count = Double(bucket.bucketCount)
            totalWeightedMs += midpoint * count
            totalSamples += count
        }

        guard totalSamples > 0 else { return nil }
        return totalWeightedMs / totalSamples
    }
}

/// Manages real app launch instrumentation, Smart Resume cache reuse, lazy loading coordination,
/// main-thread health measurement, os_signpost intervals, and MetricKit telemetry for Booster Pro.
final class AppLaunchOptimizerService: @unchecked Sendable {
    static let shared = AppLaunchOptimizerService()

    private let settingsKey = "boosterpro_lifecycle_settings_v1"
    private let historyKey = "boosterpro_launch_history_v1"
    private let metricKitKey = "boosterpro_metrickit_summary_v1"
    private let restorableStateKey = "boosterpro_restorable_state_v1"
    private let dashboardCacheKey = "boosterpro_dashboard_cache_v1"

    private let signpostLog = OSLog(subsystem: "com.boosterpro.app", category: .pointsOfInterest)
    private let lock = NSLock()
    private let metricKitReceiver = BoosterMetricKitReceiver()
    private var isMetricKitSubscribed = false

    // Real monotonic timing anchors for the current process session
    private var processInitTime: CFAbsoluteTime?
    private var firstFrameRecordedTime: CFAbsoluteTime?
    private var dashboardReadyRecordedTime: CFAbsoluteTime?
    private var activeTransitionStartTime: CFAbsoluteTime?
    private var lastBackgroundEntryDate: Date?
    private var hasCompletedInitialColdLaunch = false

    // Current session measurements (nil until actually measured)
    private(set) var currentColdLaunchMs: Double?
    private(set) var currentWarmLaunchMs: Double?
    private(set) var currentResumeMs: Double?
    private(set) var currentFirstFrameMs: Double?
    private(set) var currentSplashCompletionMs: Double?
    private(set) var currentDashboardFirstRenderMs: Double?
    private(set) var currentDashboardLightweightReadyMs: Double?
    private(set) var currentDashboardReadyMs: Double?
    private(set) var currentTimeToInteractiveMs: Double?
    private(set) var lastFullCacheScanMs: Double?
    private(set) var lastFullJunkScanMs: Double?
    private(set) var currentDataInitMs: Double?
    private(set) var currentAssetLoadMs: Double?
    private(set) var sessionDetectedHangsCount: Int = 0
    private(set) var lastMainThreadLatencyMs: Double?
    private(set) var lastMeasuredHitchMs: Double?

    /// Warm-launch threshold: returning after 5+ minutes in background is classified as a Warm Launch
    /// rather than a quick Resume, while never falsely claiming a Resume is a Cold Launch.
    private let warmLaunchBackgroundThresholdSeconds: TimeInterval = 300

    /// Cached Dashboard TTL (60s): avoids redundant I/O scans when returning rapidly from background.
    let defaultDashboardCacheTTLSeconds: TimeInterval = 60

    private init() {
        metricKitReceiver.onPayloadReceived = { [weak self] incoming in
            self?.mergeMetricKitSummary(incoming)
        }
    }

    // MARK: - 1. Settings Persistence & Real Effect Application

    func loadSettings() -> AppLifecycleSettings {
        guard let data = UserDefaults.standard.data(forKey: settingsKey),
              let decoded = try? JSONDecoder().decode(AppLifecycleSettings.self, from: data) else {
            return .default
        }
        return decoded
    }

    func saveSettings(_ settings: AppLifecycleSettings) {
        if let encoded = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(encoded, forKey: settingsKey)
        }
        applySettingsRuntimeEffects(settings)
    }

    func resetSettingsToDefaults() -> AppLifecycleSettings {
        let defaults = AppLifecycleSettings.default
        saveSettings(defaults)
        return defaults
    }

    func applySettingsRuntimeEffects(_ settings: AppLifecycleSettings) {
        // 1. Image Cache Optimization (real NSCache limits)
        if settings.enableImageCacheOptimization {
            ImageCacheManager.shared.configureLimits(countLimit: 180, totalCostLimit: 24 * 1024 * 1024)
        } else {
            ImageCacheManager.shared.configureLimits(countLimit: 300, totalCostLimit: 48 * 1024 * 1024)
        }

        // 2. URLCache memory/disk tuning based on Launch Optimization
        if settings.enableLaunchOptimization {
            URLCache.shared.memoryCapacity = 12 * 1024 * 1024
            URLCache.shared.diskCapacity = 48 * 1024 * 1024
        } else {
            URLCache.shared.memoryCapacity = 16 * 1024 * 1024
            URLCache.shared.diskCapacity = 64 * 1024 * 1024
        }

        // 3. MetricKit subscription toggle
        if settings.enablePerformanceMonitoring {
            startPerformanceMonitoringIfNeeded()
        } else {
            stopPerformanceMonitoringIfNeeded()
        }
    }

    // MARK: - 2. Real Launch & Resume Instrumentation

    /// Called at the earliest point in BoosterProApp.init().
    func markProcessInit() {
        let now = CFAbsoluteTimeGetCurrent()
        let settings = loadSettings()

        lock.lock()
        if processInitTime == nil {
            processInitTime = now
        }
        lock.unlock()

        os_signpost(.begin, log: signpostLog, name: "BoosterProColdLaunch")

        // Apply lightweight URLCache/ImageCache configuration immediately; defer heavier work.
        applySettingsRuntimeEffects(settings)
    }

    /// Called once the root SwiftUI hierarchy appears on screen (First Frame).
    func markFirstFrameRendered() {
        let now = CFAbsoluteTimeGetCurrent()

        lock.lock()
        guard firstFrameRecordedTime == nil else {
            lock.unlock()
            return
        }
        let start = processInitTime ?? now
        firstFrameRecordedTime = now
        let elapsedMs = max(0.1, (now - start) * 1000.0)
        currentFirstFrameMs = elapsedMs
        lock.unlock()

        os_signpost(.event, log: signpostLog, name: "FirstFrameRendered")
    }

    /// Marks Splash completion (or instant bypass for returning users).
    func markSplashCompleted() {
        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        guard currentSplashCompletionMs == nil else {
            lock.unlock()
            return
        }
        let start = processInitTime ?? now
        currentSplashCompletionMs = max(0.0, (now - start) * 1000.0)
        lock.unlock()
        os_signpost(.event, log: signpostLog, name: "SplashCompleted")
    }

    /// Marks Stage A: Dashboard structure rendered and interactive on screen.
    func markDashboardFirstRender() {
        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        guard currentDashboardFirstRenderMs == nil else {
            lock.unlock()
            return
        }
        let start = processInitTime ?? now
        let elapsedMs = max(0.1, (now - start) * 1000.0)
        currentDashboardFirstRenderMs = elapsedMs
        currentTimeToInteractiveMs = elapsedMs
        lock.unlock()
        os_signpost(.event, log: signpostLog, name: "DashboardFirstRender")
    }

    /// Marks Stage B: Lightweight device metrics (thermal, battery, volume storage, RAM) ready on Dashboard.
    func markDashboardLightweightReady() {
        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        let start = processInitTime ?? now
        if currentDashboardLightweightReadyMs == nil {
            currentDashboardLightweightReadyMs = max(0.1, (now - start) * 1000.0)
        }
        lock.unlock()
        os_signpost(.event, log: signpostLog, name: "DashboardLightweightReady")
    }

    func recordFullCacheScanDuration(_ durationMs: Double) {
        lock.lock()
        lastFullCacheScanMs = max(0.0, durationMs)
        lock.unlock()
    }

    func recordFullJunkScanDuration(_ durationMs: Double) {
        lock.lock()
        lastFullJunkScanMs = max(0.0, durationMs)
        lock.unlock()
    }

    /// Records measured data initialization and UI resource loading timings.
    func recordStartupBreakdown(dataInitMs: Double, assetLoadMs: Double) {
        lock.lock()
        currentDataInitMs = max(0, dataInitMs)
        currentAssetLoadMs = max(0, assetLoadMs)
        lock.unlock()
    }

    /// Called when Dashboard primary visible metrics are ready to display.
    func markDashboardReady(usedCachedSnapshot: Bool) {
        let now = CFAbsoluteTimeGetCurrent()
        let settings = loadSettings()

        lock.lock()
        let isInitialCold = !hasCompletedInitialColdLaunch
        let coldStart = processInitTime ?? now
        let resumeStart = activeTransitionStartTime
        let bgDate = lastBackgroundEntryDate

        if isInitialCold {
            hasCompletedInitialColdLaunch = true
            dashboardReadyRecordedTime = now
            let totalMs = max(0.1, (now - coldStart) * 1000.0)
            currentColdLaunchMs = totalMs
            currentDashboardReadyMs = totalMs
            let firstFrame = currentFirstFrameMs
            let dataInit = currentDataInitMs
            let assetLoad = currentAssetLoadMs
            lock.unlock()

            os_signpost(.end, log: signpostLog, name: "BoosterProColdLaunch")

            let record = LaunchMetricRecord(
                eventType: .coldLaunch,
                durationMs: totalMs,
                firstFrameMs: firstFrame,
                dashboardReadyMs: totalMs,
                dataInitMs: dataInit,
                assetLoadMs: assetLoad,
                usedCachedDashboard: usedCachedSnapshot,
                dataSource: .currentSession,
                optimizationEnabled: settings.enableLaunchOptimization
            )
            appendLaunchRecord(record)
            return
        }

        // Subsequent return from background -> classify accurately as Warm Launch vs Resume
        if let start = resumeStart {
            activeTransitionStartTime = nil
            let elapsedMs = max(0.1, (now - start) * 1000.0)
            let timeInBackground = bgDate.map { Date().timeIntervalSince($0) } ?? 0
            let eventType: LaunchEventType = timeInBackground >= warmLaunchBackgroundThresholdSeconds
                ? .warmLaunch
                : .resume

            if eventType == .warmLaunch {
                currentWarmLaunchMs = elapsedMs
            } else {
                currentResumeMs = elapsedMs
            }
            currentDashboardReadyMs = elapsedMs
            lock.unlock()

            os_signpost(.end, log: signpostLog, name: "BoosterProResume")

            let record = LaunchMetricRecord(
                eventType: eventType,
                durationMs: elapsedMs,
                firstFrameMs: nil,
                dashboardReadyMs: elapsedMs,
                dataInitMs: currentDataInitMs,
                assetLoadMs: currentAssetLoadMs,
                usedCachedDashboard: usedCachedSnapshot,
                dataSource: .currentSession,
                optimizationEnabled: settings.enableSmartResume
            )
            appendLaunchRecord(record)
        } else {
            lock.unlock()
        }
    }

    /// Marks that the app transitioned into background so the next foreground return measures real Resume / Warm Launch duration.
    func markEnteredBackground(at date: Date = Date()) {
        lock.lock()
        lastBackgroundEntryDate = date
        lock.unlock()

        var state = loadRestorableState()
        state.lastBackgroundedAt = date
        saveRestorableState(state)
    }

    /// Marks scene becoming active after backgrounding; begins Resume / Warm Launch timing.
    func handleSceneDidBecomeActive() {
        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        let alreadyLaunched = hasCompletedInitialColdLaunch
        if alreadyLaunched {
            activeTransitionStartTime = now
        }
        lock.unlock()

        if alreadyLaunched {
            os_signpost(.begin, log: signpostLog, name: "BoosterProResume")
        }
    }

    /// Explicit helper for recording a verified Cold, Warm, or Resume measurement (used by lifecycle hooks & tests).
    func recordMeasuredEvent(
        type: LaunchEventType,
        durationMs: Double,
        firstFrameMs: Double? = nil,
        dashboardReadyMs: Double? = nil,
        usedCachedDashboard: Bool = false
    ) -> LaunchMetricRecord {
        let settings = loadSettings()
        lock.lock()
        switch type {
        case .coldLaunch:
            currentColdLaunchMs = durationMs
            if let ff = firstFrameMs { currentFirstFrameMs = ff }
            if let dr = dashboardReadyMs { currentDashboardReadyMs = dr }
            hasCompletedInitialColdLaunch = true
        case .warmLaunch:
            currentWarmLaunchMs = durationMs
            if let dr = dashboardReadyMs { currentDashboardReadyMs = dr }
        case .resume:
            currentResumeMs = durationMs
            if let dr = dashboardReadyMs { currentDashboardReadyMs = dr }
        }
        lock.unlock()

        let record = LaunchMetricRecord(
            eventType: type,
            durationMs: durationMs,
            firstFrameMs: firstFrameMs,
            dashboardReadyMs: dashboardReadyMs,
            usedCachedDashboard: usedCachedDashboard,
            dataSource: .currentSession,
            optimizationEnabled: settings.enableLaunchOptimization
        )
        appendLaunchRecord(record)
        return record
    }

    // MARK: - 3. Smart Resume Cache & State Restoration

    func saveDashboardSnapshot(_ snapshot: DashboardCachedSnapshot) {
        if let encoded = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(encoded, forKey: dashboardCacheKey)
        }
        var state = loadRestorableState()
        state.dashboardCacheTimestamp = snapshot.capturedAt
        saveRestorableState(state)
    }

    func loadDashboardSnapshot() -> DashboardCachedSnapshot? {
        guard let data = UserDefaults.standard.data(forKey: dashboardCacheKey),
              let decoded = try? JSONDecoder().decode(DashboardCachedSnapshot.self, from: data) else {
            return nil
        }
        return decoded
    }

    func validCachedDashboard(ttlSeconds: TimeInterval? = nil, now: Date = Date()) -> DashboardCachedSnapshot? {
        let settings = loadSettings()
        guard settings.enableSmartResume else { return nil }
        guard let snapshot = loadDashboardSnapshot() else { return nil }
        let ttl = ttlSeconds ?? defaultDashboardCacheTTLSeconds
        return snapshot.isValid(ttlSeconds: ttl, now: now) ? snapshot : nil
    }

    func invalidateDashboardCache() {
        UserDefaults.standard.removeObject(forKey: dashboardCacheKey)
    }

    func loadRestorableState() -> RestorableAppState {
        guard let data = UserDefaults.standard.data(forKey: restorableStateKey),
              let decoded = try? JSONDecoder().decode(RestorableAppState.self, from: data) else {
            return .default
        }
        return decoded
    }

    func saveRestorableState(_ state: RestorableAppState) {
        if let encoded = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(encoded, forKey: restorableStateKey)
        }
    }

    func updateSelectedTab(_ tabRawValue: String, screenTitle: String) {
        var state = loadRestorableState()
        state.selectedTabRawValue = tabRawValue
        state.lastActiveScreen = screenTitle
        saveRestorableState(state)
    }

    /// Evaluates whether lazy loading should defer non-critical secondary UI components.
    var shouldUseLazyLoading: Bool {
        let settings = loadSettings()
        return settings.enableLazyLoading && settings.enableLaunchOptimization
    }

    /// Recommended splash duration: ALWAYS 0.0 for returning users (no arbitrary startup timer delay!).
    var recommendedSplashDelaySeconds: TimeInterval {
        0.0
    }

    // MARK: - 4. Performance Monitoring (Main Thread Latency + MetricKit)

    func startPerformanceMonitoringIfNeeded() {
        lock.lock()
        guard !isMetricKitSubscribed else {
            lock.unlock()
            return
        }
        isMetricKitSubscribed = true
        lock.unlock()

        MXMetricManager.shared.add(metricKitReceiver)
    }

    func stopPerformanceMonitoringIfNeeded() {
        lock.lock()
        guard isMetricKitSubscribed else {
            lock.unlock()
            return
        }
        isMetricKitSubscribed = false
        lock.unlock()

        MXMetricManager.shared.remove(metricKitReceiver)
    }

    /// Measures real Main Thread run-loop scheduling latency without blocking the UI thread.
    func measureMainThreadLatencyMs() async -> Double {
        let start = CFAbsoluteTimeGetCurrent()
        let latencyMs: Double = await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                let elapsed = max(0, (CFAbsoluteTimeGetCurrent() - start) * 1000.0)
                continuation.resume(returning: elapsed)
            }
        }

        lock.lock()
        lastMainThreadLatencyMs = latencyMs
        if latencyMs > 100.0 {
            sessionDetectedHangsCount += 1
        }
        if latencyMs > 16.67 {
            lastMeasuredHitchMs = latencyMs
        }
        lock.unlock()

        return latencyMs
    }

    @MainActor
    func captureMainThreadHealth(
        memoryService: MemoryMonitorService = MemoryMonitorService(),
        deviceService: DeviceMonitorService = DeviceMonitorService()
    ) async -> MainThreadHealthMetrics {
        let latency = await measureMainThreadLatencyMs()
        let ram = memoryService.captureSnapshot()
        let cpu = deviceService.collectCPUMetrics()

        lock.lock()
        let hangs = sessionDetectedHangsCount
        let hitch = lastMeasuredHitchMs
        lock.unlock()

        return MainThreadHealthMetrics(
            mainThreadDispatchLatencyMs: latency,
            detectedHangsCount: hangs,
            measuredHitchMs: hitch,
            appMemoryFootprintBytes: ram.appFootprintBytes,
            appCPUUsagePercent: cpu.appCPUUsagePercent,
            timestamp: Date()
        )
    }

    func loadMetricKitSummary() -> MetricKitTelemetrySummary {
        guard let data = UserDefaults.standard.data(forKey: metricKitKey),
              let decoded = try? JSONDecoder().decode(MetricKitTelemetrySummary.self, from: data) else {
            return .empty
        }
        return decoded
    }

    private func mergeMetricKitSummary(_ incoming: MetricKitTelemetrySummary) {
        var current = loadMetricKitSummary()
        current.lastReceivedDate = incoming.lastReceivedDate ?? current.lastReceivedDate
        current.averageLaunchTimeMs = incoming.averageLaunchTimeMs ?? current.averageLaunchTimeMs
        current.averageResumeTimeMs = incoming.averageResumeTimeMs ?? current.averageResumeTimeMs
        current.cumulativeHangTimeMs = incoming.cumulativeHangTimeMs ?? current.cumulativeHangTimeMs
        current.animationHitchTimeRatio = incoming.animationHitchTimeRatio ?? current.animationHitchTimeRatio
        current.peakMemoryBytes = incoming.peakMemoryBytes ?? current.peakMemoryBytes
        current.cumulativeCPUTimeSeconds = incoming.cumulativeCPUTimeSeconds ?? current.cumulativeCPUTimeSeconds
        current.payloadCount += incoming.payloadCount

        if let encoded = try? JSONEncoder().encode(current) {
            UserDefaults.standard.set(encoded, forKey: metricKitKey)
        }
    }

    // MARK: - 5. Analyze & Optimize Booster Pro Launch

    func analyzeLaunchPerformance() async -> LaunchOptimizationAuditReport {
        let latency = await measureMainThreadLatencyMs()
        let settings = loadSettings()
        let cached = loadDashboardSnapshot()
        let cacheAge = cached.map { Date().timeIntervalSince($0.capturedAt) }
        let cacheValid = cached?.isValid(ttlSeconds: defaultDashboardCacheTTLSeconds) ?? false

        var findings: [String] = []
        var applied: [String] = []

        if let cold = currentColdLaunchMs {
            findings.append("Cold Launch phiên hiện tại đo được: \(String(format: "%.0f ms", cold)).")
        } else {
            findings.append("Cold Launch: Chưa đủ dữ liệu đo trong phiên này.")
        }

        if let resume = currentResumeMs {
            findings.append("Resume gần nhất đo được: \(String(format: "%.0f ms", resume)).")
        }

        if latency < 16.67 {
            findings.append("Main Thread phản hồi tốt (\(String(format: "%.1f ms", latency)), dưới ngưỡng khung hình 16.7 ms).")
        } else {
            findings.append("Độ trễ Main Thread đo được \(String(format: "%.1f ms", latency)) — nên bật Lazy Loading và Giảm hiệu ứng.")
        }

        if settings.enableLaunchOptimization {
            applied.append("Tối ưu khởi chạy (giới hạn URLCache & trì hoãn tác vụ phụ)")
        }
        if settings.enableSmartResume {
            applied.append("Smart Resume (tái sử dụng dữ liệu Dashboard còn hạn \(Int(defaultDashboardCacheTTLSeconds))s)")
        }
        if settings.enableLazyLoading {
            applied.append("Lazy Loading cho các khối nội dung thứ cấp")
        }
        if settings.enableImageCacheOptimization {
            applied.append("Tối ưu giới hạn NSCache hình ảnh (24 MB / 180 mục)")
        }

        return LaunchOptimizationAuditReport(
            timestamp: Date(),
            coldLaunchMs: currentColdLaunchMs,
            warmLaunchMs: currentWarmLaunchMs,
            resumeMs: currentResumeMs,
            firstFrameMs: currentFirstFrameMs,
            dashboardReadyMs: currentDashboardReadyMs,
            mainThreadLatencyMs: latency,
            reusableCacheValid: cacheValid,
            reusableCacheAgeSeconds: cacheAge,
            findings: findings,
            appliedOptimizations: applied
        )
    }

    /// Applies real launch optimization settings and refreshes internal cache bounds safely.
    func optimizeBoosterProLaunch() async -> [String] {
        var settings = loadSettings()
        settings.enableLaunchOptimization = true
        settings.enableSmartResume = true
        settings.enableLazyLoading = true
        settings.enableImageCacheOptimization = true
        saveSettings(settings)

        var actions: [String] = []
        actions.append("Đã cấu hình giới hạn ImageCacheManager (24 MB / 180 ảnh) để giảm áp lực RAM khi khởi chạy.")
        actions.append("Đã tối ưu giới hạn URLCache (12 MB RAM / 48 MB Disk) giúp đọc cache cục bộ nhanh hơn.")
        actions.append("Đã bật Lazy Loading và Smart Resume để tái sử dụng dữ liệu Dashboard hợp lệ.")

        // Measure current main thread responsiveness after applying configuration
        let latency = await measureMainThreadLatencyMs()
        actions.append("Đo độ trễ Main Thread hiện tại: \(String(format: "%.1f ms", latency)).")

        await DiagnosticLogger.shared.log(
            "Booster Pro Launch Optimization applied. Main thread latency=\(String(format: "%.1f", latency))ms.",
            category: "LaunchOptimizer"
        )

        return actions
    }

    // MARK: - 6. Launch Performance History

    func loadLaunchHistory() -> [LaunchMetricRecord] {
        guard let data = UserDefaults.standard.data(forKey: historyKey),
              let decoded = try? JSONDecoder().decode([LaunchMetricRecord].self, from: data) else {
            return []
        }
        return decoded
    }

    func appendLaunchRecord(_ record: LaunchMetricRecord) {
        var current = loadLaunchHistory()
        current.insert(record, at: 0)
        if current.count > 100 {
            current = Array(current.prefix(100))
        }
        if let encoded = try? JSONEncoder().encode(current) {
            UserDefaults.standard.set(encoded, forKey: historyKey)
        }
    }

    func clearLaunchHistory() {
        UserDefaults.standard.removeObject(forKey: historyKey)
        lock.lock()
        currentColdLaunchMs = nil
        currentWarmLaunchMs = nil
        currentResumeMs = nil
        currentFirstFrameMs = nil
        currentDashboardReadyMs = nil
        lock.unlock()
    }

    func computeHistoryStatistics(from records: [LaunchMetricRecord]? = nil) -> LaunchHistoryStatistics {
        let list = records ?? loadLaunchHistory()
        guard !list.isEmpty else { return .empty }

        let sortedDurations = list.map(\.durationMs).sorted()
        let count = sortedDurations.count
        let avg = sortedDurations.reduce(0, +) / Double(count)
        let fastest = sortedDurations.first
        let slowest = sortedDurations.last

        let median: Double
        if count % 2 == 1 {
            median = sortedDurations[count / 2]
        } else {
            median = (sortedDurations[count / 2 - 1] + sortedDurations[count / 2]) / 2.0
        }

        // P95 reported when >= 5 real samples exist; nil otherwise so UI shows "Not enough data" honestly.
        let p95: Double?
        if count >= 5 {
            let idx = min(count - 1, Int(ceil(0.95 * Double(count))) - 1)
            p95 = sortedDurations[max(0, idx)]
        } else {
            p95 = nil
        }

        return LaunchHistoryStatistics(
            totalCount: count,
            averageMs: avg,
            medianMs: median,
            p95Ms: p95,
            fastestMs: fastest,
            slowestMs: slowest,
            coldLaunchCount: list.filter { $0.eventType == .coldLaunch }.count,
            warmLaunchCount: list.filter { $0.eventType == .warmLaunch }.count,
            resumeCount: list.filter { $0.eventType == .resume }.count
        )
    }
}
