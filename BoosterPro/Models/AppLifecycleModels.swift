import Foundation

// MARK: - 1. Launch & Performance Event Types

/// Distinguishes genuine cold launches, warm launches, and background-to-foreground resumes.
enum LaunchEventType: String, Codable, CaseIterable, Identifiable, Sendable {
    case coldLaunch = "Cold Launch"
    case warmLaunch = "Warm Launch"
    case resume = "Resume"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .coldLaunch: return "Khởi chạy lạnh (Cold Launch)"
        case .warmLaunch: return "Khởi chạy ấm (Warm Launch)"
        case .resume: return "Quay lại từ nền (Resume)"
        }
    }

    var shortTitle: String {
        switch self {
        case .coldLaunch: return "Cold"
        case .warmLaunch: return "Warm"
        case .resume: return "Resume"
        }
    }

    var explanation: String {
        switch self {
        case .coldLaunch:
            return "Tiến trình ứng dụng được hệ điều hành tạo mới hoàn toàn từ đầu."
        case .warmLaunch:
            return "Tiến trình vẫn còn trong bộ nhớ sau thời gian nền dài và cần khôi phục cảnh."
        case .resume:
            return "Quay lại từ trạng thái nền (không phải khởi động lại ứng dụng)."
        }
    }
}

/// Explicitly differentiates data measured in the current session, aggregated via MetricKit, or unavailable.
enum PerformanceDataSource: String, Codable, Sendable {
    case currentSession = "current_session"
    case metricKit = "metrickit"
    case insufficientData = "insufficient_data"

    var badgeTitle: String {
        switch self {
        case .currentSession: return "Đo trong phiên hiện tại"
        case .metricKit: return "Thống kê MetricKit"
        case .insufficientData: return "Not enough data"
        }
    }
}

// MARK: - 2. Measured Launch Telemetry

/// Single real measured launch or resume event recorded by AppLaunchOptimizerService.
struct LaunchMetricRecord: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let timestamp: Date
    let eventType: LaunchEventType
    let durationMs: Double
    let firstFrameMs: Double?
    let dashboardReadyMs: Double?
    let dataInitMs: Double?
    let assetLoadMs: Double?
    let usedCachedDashboard: Bool
    let dataSource: PerformanceDataSource
    let optimizationEnabled: Bool

    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        eventType: LaunchEventType,
        durationMs: Double,
        firstFrameMs: Double? = nil,
        dashboardReadyMs: Double? = nil,
        dataInitMs: Double? = nil,
        assetLoadMs: Double? = nil,
        usedCachedDashboard: Bool = false,
        dataSource: PerformanceDataSource = .currentSession,
        optimizationEnabled: Bool = true
    ) {
        self.id = id
        self.timestamp = timestamp
        self.eventType = eventType
        self.durationMs = max(0, durationMs)
        self.firstFrameMs = firstFrameMs.map { max(0, $0) }
        self.dashboardReadyMs = dashboardReadyMs.map { max(0, $0) }
        self.dataInitMs = dataInitMs.map { max(0, $0) }
        self.assetLoadMs = assetLoadMs.map { max(0, $0) }
        self.usedCachedDashboard = usedCachedDashboard
        self.dataSource = dataSource
        self.optimizationEnabled = optimizationEnabled
    }
}

/// Aggregated statistics derived strictly from real persisted LaunchMetricRecord entries.
struct LaunchHistoryStatistics: Sendable, Equatable {
    let totalCount: Int
    let averageMs: Double?
    let medianMs: Double?
    let p95Ms: Double?
    let fastestMs: Double?
    let slowestMs: Double?
    let coldLaunchCount: Int
    let warmLaunchCount: Int
    let resumeCount: Int

    static let empty = LaunchHistoryStatistics(
        totalCount: 0,
        averageMs: nil,
        medianMs: nil,
        p95Ms: nil,
        fastestMs: nil,
        slowestMs: nil,
        coldLaunchCount: 0,
        warmLaunchCount: 0,
        resumeCount: 0
    )

    var hasEnoughData: Bool {
        totalCount > 0 && averageMs != nil
    }
}

// MARK: - 3. Background & Exit Lifecycle Telemetry

enum AppBackgroundTransitionStatus: String, Codable, Sendable {
    case active = "Đang hoạt động (Foreground)"
    case inactive = "Đang chuyển tiếp (Inactive)"
    case backgroundedSafe = "Đã chuyển xuống nền an toàn"
    case memoryWarningHandled = "Đã xử lý cảnh báo bộ nhớ"
    case notRecorded = "Chưa ghi nhận chuyển nền"
}

/// Real event recorded when Booster Pro moves to background, receives a memory warning, or runs background optimization.
struct BackgroundTransitionRecord: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let timestamp: Date
    let triggerReason: String
    let savedStateKeys: [String]
    let cancelledTasksCount: Int
    let releasedMemoryBytes: Int64
    let clearedTempCacheBytes: Int64
    let pausedAnimations: Bool
    let userDataPreserved: Bool
    let success: Bool

    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        triggerReason: String,
        savedStateKeys: [String],
        cancelledTasksCount: Int,
        releasedMemoryBytes: Int64,
        clearedTempCacheBytes: Int64,
        pausedAnimations: Bool,
        userDataPreserved: Bool,
        success: Bool
    ) {
        self.id = id
        self.timestamp = timestamp
        self.triggerReason = triggerReason
        self.savedStateKeys = savedStateKeys
        self.cancelledTasksCount = cancelledTasksCount
        self.releasedMemoryBytes = max(0, releasedMemoryBytes)
        self.clearedTempCacheBytes = max(0, clearedTempCacheBytes)
        self.pausedAnimations = pausedAnimations
        self.userDataPreserved = userDataPreserved
        self.success = success
    }
}

// MARK: - 4. MetricKit & Live Performance Monitoring

/// Real aggregated diagnostics delivered asynchronously by Apple's MetricKit (typically ~24h cadence).
struct MetricKitTelemetrySummary: Codable, Equatable, Sendable {
    var lastReceivedDate: Date?
    var averageLaunchTimeMs: Double?
    var averageResumeTimeMs: Double?
    var cumulativeHangTimeMs: Double?
    var animationHitchTimeRatio: Double?
    var peakMemoryBytes: Int64?
    var cumulativeCPUTimeSeconds: Double?
    var payloadCount: Int

    static let empty = MetricKitTelemetrySummary(
        lastReceivedDate: nil,
        averageLaunchTimeMs: nil,
        averageResumeTimeMs: nil,
        cumulativeHangTimeMs: nil,
        animationHitchTimeRatio: nil,
        peakMemoryBytes: nil,
        cumulativeCPUTimeSeconds: nil,
        payloadCount: 0
    )

    var hasData: Bool {
        payloadCount > 0 && lastReceivedDate != nil
    }
}

/// Live in-session performance readings collected via Mach, Dispatch, and ProcessInfo.
struct MainThreadHealthMetrics: Sendable, Equatable {
    let mainThreadDispatchLatencyMs: Double?
    let detectedHangsCount: Int
    let measuredHitchMs: Double?
    let appMemoryFootprintBytes: UInt64
    let appCPUUsagePercent: Double
    let timestamp: Date

    static let empty = MainThreadHealthMetrics(
        mainThreadDispatchLatencyMs: nil,
        detectedHangsCount: 0,
        measuredHitchMs: nil,
        appMemoryFootprintBytes: 0,
        appCPUUsagePercent: 0,
        timestamp: Date()
    )
}

/// Real audit output produced by Analyze Launch Performance without synthetic scores or speedup percentages.
struct LaunchOptimizationAuditReport: Sendable {
    let timestamp: Date
    let coldLaunchMs: Double?
    let warmLaunchMs: Double?
    let resumeMs: Double?
    let firstFrameMs: Double?
    let dashboardReadyMs: Double?
    let mainThreadLatencyMs: Double?
    let reusableCacheValid: Bool
    let reusableCacheAgeSeconds: TimeInterval?
    let findings: [String]
    let appliedOptimizations: [String]
}

// MARK: - 5. Smart Resume & Restorable State

/// Cached dashboard metrics used to avoid redundant disk scans on fast Resume when data is still fresh.
struct DashboardCachedSnapshot: Codable, Sendable {
    let totalStorageBytes: Int64
    let availableStorageBytes: Int64
    let importantAvailableBytes: Int64
    let appSandboxUsedBytes: Int64
    let appCacheBytes: Int64
    let junkBytes: Int64
    let optimizationScore: Double
    let capturedAt: Date

    func isValid(ttlSeconds: TimeInterval = 60, now: Date = Date()) -> Bool {
        let age = now.timeIntervalSince(capturedAt)
        return age >= 0 && age <= ttlSeconds
    }
}

/// UI state persisted immediately on background transition so Booster Pro restores cleanly on return.
struct RestorableAppState: Codable, Equatable, Sendable {
    var selectedTabRawValue: String
    var lastActiveScreen: String
    var lastBackgroundedAt: Date?
    var dashboardCacheTimestamp: Date?
    var pendingTaskIdentifiers: [String]

    static let `default` = RestorableAppState(
        selectedTabRawValue: "dashboard",
        lastActiveScreen: "Tổng quan",
        lastBackgroundedAt: nil,
        dashboardCacheTimestamp: nil,
        pendingTaskIdentifiers: []
    )
}

// MARK: - 6. Quick App Launcher Models

enum QuickLaunchStatus: String, Codable, Sendable {
    case unknown = "Chưa kiểm tra"
    case ready = "Sẵn sàng mở"
    case openedSystemHandoff = "Đã gửi yêu cầu mở tới iOS"
    case undeclaredScheme = "URL Scheme chưa khai báo trước"
    case unsupportedScheme = "Scheme không được hỗ trợ"
    case invalidURL = "Liên kết không hợp lệ"
    case openFailed = "Không thể mở ứng dụng"
}

enum QuickLaunchValidationResult: Equatable, Sendable {
    case validUniversalLink(URL)
    case validDeclaredScheme(URL)
    case undeclaredCustomScheme(URL, scheme: String)
    case unsupportedOrUnsafeScheme(scheme: String)
    case invalidURL(reason: String)

    var isLaunchable: Bool {
        switch self {
        case .validUniversalLink, .validDeclaredScheme, .undeclaredCustomScheme:
            return true
        case .unsupportedOrUnsafeScheme, .invalidURL:
            return false
        }
    }

    var status: QuickLaunchStatus {
        switch self {
        case .validUniversalLink, .validDeclaredScheme:
            return .ready
        case .undeclaredCustomScheme:
            return .undeclaredScheme
        case .unsupportedOrUnsafeScheme:
            return .unsupportedScheme
        case .invalidURL:
            return .invalidURL
        }
    }

    var detailMessage: String {
        switch self {
        case .validUniversalLink:
            return "Universal Link hợp lệ (https://). iOS sẽ mở ứng dụng tương ứng hoặc Safari."
        case .validDeclaredScheme:
            return "URL Scheme hợp lệ và đã được khai báo trong LSApplicationQueriesSchemes."
        case .undeclaredCustomScheme(_, let scheme):
            return "URL Scheme '\(scheme)://' hợp lệ về cú pháp nhưng chưa khai báo trong Info.plist; iOS vẫn có thể thử mở khi bạn chạm."
        case .unsupportedOrUnsafeScheme(let scheme):
            return "Scheme '\(scheme)' không được hỗ trợ hoặc không an toàn để mở."
        case .invalidURL(let reason):
            return reason
        }
    }
}

/// User-added favorite app shortcut using an explicit URL Scheme or Universal Link.
struct QuickLaunchAppItem: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var urlString: String
    var iconName: String
    var accentHex: String
    var sortOrder: Int
    var lastLaunchedDate: Date?
    var launchCount: Int
    var lastLaunchStatus: QuickLaunchStatus

    init(
        id: UUID = UUID(),
        name: String,
        urlString: String,
        iconName: String = "app.fill",
        accentHex: String = "#00D9F5",
        sortOrder: Int = 0,
        lastLaunchedDate: Date? = nil,
        launchCount: Int = 0,
        lastLaunchStatus: QuickLaunchStatus = .unknown
    ) {
        self.id = id
        self.name = name
        self.urlString = urlString
        self.iconName = iconName
        self.accentHex = accentHex
        self.sortOrder = sortOrder
        self.lastLaunchedDate = lastLaunchedDate
        self.launchCount = launchCount
        self.lastLaunchStatus = lastLaunchStatus
    }

    var parsedURL: URL? {
        URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var isUniversalLink: Bool {
        guard let scheme = parsedURL?.scheme?.lowercased() else { return false }
        return scheme == "https" || scheme == "http"
    }
}

// MARK: - 7. Lifecycle Optimizer Settings (All 9 Requested Options)

struct AppLifecycleSettings: Codable, Equatable, Sendable {
    var enableLaunchOptimization: Bool
    var enableSmartResume: Bool
    var enableBackgroundCleanup: Bool
    var enableImageCacheOptimization: Bool
    var enableLazyLoading: Bool
    var enablePerformanceMonitoring: Bool
    var clearTemporaryCacheOnBackground: Bool
    var preserveUserData: Bool
    var reduceAnimations: Bool

    static let `default` = AppLifecycleSettings(
        enableLaunchOptimization: true,
        enableSmartResume: true,
        enableBackgroundCleanup: true,
        enableImageCacheOptimization: true,
        enableLazyLoading: true,
        enablePerformanceMonitoring: true,
        clearTemporaryCacheOnBackground: false,
        preserveUserData: true,
        reduceAnimations: false
    )
}
