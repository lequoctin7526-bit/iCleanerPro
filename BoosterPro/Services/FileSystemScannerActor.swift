import Foundation
import os.signpost

/// Lightweight, non-recursive cache summary computed in O(1) without enumerating disk directories.
struct LightweightCacheSummary: Sendable, Equatable {
    let urlCacheMemoryBytes: Int64
    let urlCacheDiskBytes: Int64
    let imageCacheBytes: Int64
    let totalInstantBytes: Int64
    let timestamp: Date
}

/// Dedicated Swift actor executing all recursive FileManager enumerations off the MainActor.
/// Provides single-flight scan deduplication, short-lived TTL result reuse across Dashboard & Cleaner screens,
/// structured cancellation support, and explicit cache invalidation after cleanup.
actor FileSystemScannerActor {
    static let shared = FileSystemScannerActor()

    private let signpostLog = OSLog(subsystem: "com.boosterpro.app", category: .pointsOfInterest)

    /// Short-lived cache window shared across Dashboard, CacheCleaner, and JunkCleaner to prevent duplicate enumeration.
    var cacheTTLSeconds: TimeInterval = 45.0

    // Cached scan results with timestamps
    private var cachedCachePartitions: (items: [CachePartitionItem], timestamp: Date, durationMs: Double)?
    private var cachedJunkItems: (items: [JunkItem], timestamp: Date, durationMs: Double)?
    private var cachedSandboxSize: (bytes: Int64, timestamp: Date)?

    // Single-flight deduplication handles
    private var inFlightCacheTask: Task<(partitions: [CachePartitionItem], durationMs: Double), Never>?
    private var inFlightJunkTask: Task<(items: [JunkItem], durationMs: Double), Never>?
    private var inFlightSandboxSizeTask: Task<Int64, Never>?

    // Generation tokens so invalidated/cancelled scans never populate stale cache entries
    private var cacheGeneration: UInt64 = 0
    private var junkGeneration: UInt64 = 0
    private var sandboxSizeGeneration: UInt64 = 0

    // Metrics counters for verification & regression tests
    private(set) var executedCacheScanCount: Int = 0
    private(set) var executedJunkScanCount: Int = 0

    var isAnyFullScanInProgress: Bool {
        inFlightCacheTask != nil || inFlightJunkTask != nil || inFlightSandboxSizeTask != nil
    }

    // MARK: - 1. Instant Non-Recursive Summary (Stage A / Stage B)

    /// Returns O(1) in-memory/URLCache summary without performing any recursive FileManager enumeration.
    nonisolated func lightweightCacheSummary() -> LightweightCacheSummary {
        let urlMem = Int64(URLCache.shared.currentMemoryUsage)
        let urlDisk = Int64(URLCache.shared.currentDiskUsage)
        let imgBytes = ImageCacheManager.shared.estimatedBytesUsed
        return LightweightCacheSummary(
            urlCacheMemoryBytes: urlMem,
            urlCacheDiskBytes: urlDisk,
            imageCacheBytes: imgBytes,
            totalInstantBytes: urlMem + urlDisk + imgBytes,
            timestamp: Date()
        )
    }

    // MARK: - 2. Deduplicated Background Cache Scan (Stage C / On-Demand)

    func scanCachePartitions(force: Bool = false) async -> (partitions: [CachePartitionItem], durationMs: Double, fromCache: Bool) {
        if !force, let cached = cachedCachePartitions, Date().timeIntervalSince(cached.timestamp) <= cacheTTLSeconds {
            return (cached.items, cached.durationMs, true)
        }

        // Coalesce concurrent callers onto the same single-flight scan task
        if let existing = inFlightCacheTask {
            let result = await existing.value
            return (result.partitions, result.durationMs, false)
        }

        let currentGen = cacheGeneration
        let log = signpostLog
        let task = Task.detached(priority: .utility) { () -> (partitions: [CachePartitionItem], durationMs: Double) in
            let start = CFAbsoluteTimeGetCurrent()
            os_signpost(.begin, log: log, name: "FullCacheScan")
            let service = CacheCleanerService()
            let scanned = service.scanAllCacheCategories()
            let elapsedMs = max(0.1, (CFAbsoluteTimeGetCurrent() - start) * 1000.0)
            os_signpost(.end, log: log, name: "FullCacheScan")
            return (scanned, elapsedMs)
        }

        inFlightCacheTask = task
        executedCacheScanCount += 1

        let result = await task.value
        inFlightCacheTask = nil

        if !Task.isCancelled && cacheGeneration == currentGen {
            cachedCachePartitions = (result.partitions, Date(), result.durationMs)
        }

        AppLaunchOptimizerService.shared.recordFullCacheScanDuration(result.durationMs)
        return (result.partitions, result.durationMs, false)
    }

    // MARK: - 3. Deduplicated Background Junk Scan (Stage C / On-Demand)

    func scanSandboxJunk(force: Bool = false) async -> (items: [JunkItem], durationMs: Double, fromCache: Bool) {
        if !force, let cached = cachedJunkItems, Date().timeIntervalSince(cached.timestamp) <= cacheTTLSeconds {
            return (cached.items, cached.durationMs, true)
        }

        if let existing = inFlightJunkTask {
            let result = await existing.value
            return (result.items, result.durationMs, false)
        }

        let currentGen = junkGeneration
        let log = signpostLog
        let task = Task.detached(priority: .utility) { () -> (items: [JunkItem], durationMs: Double) in
            let start = CFAbsoluteTimeGetCurrent()
            os_signpost(.begin, log: log, name: "FullJunkScan")
            let service = JunkCleanerService()
            let scanned = service.scanSandboxJunkSynchronously()
            let elapsedMs = max(0.1, (CFAbsoluteTimeGetCurrent() - start) * 1000.0)
            os_signpost(.end, log: log, name: "FullJunkScan")
            return (scanned, elapsedMs)
        }

        inFlightJunkTask = task
        executedJunkScanCount += 1

        let result = await task.value
        inFlightJunkTask = nil

        if !Task.isCancelled && junkGeneration == currentGen {
            cachedJunkItems = (result.items, Date(), result.durationMs)
        }

        AppLaunchOptimizerService.shared.recordFullJunkScanDuration(result.durationMs)
        return (result.items, result.durationMs, false)
    }

    // MARK: - 4. Non-Blocking Directory Size Enumeration

    func calculateSandboxSize(force: Bool = false) async -> Int64 {
        if !force, let cached = cachedSandboxSize, Date().timeIntervalSince(cached.timestamp) <= cacheTTLSeconds {
            return cached.bytes
        }

        if let existing = inFlightSandboxSizeTask {
            return await existing.value
        }

        let currentGen = sandboxSizeGeneration
        let homeURL = URL(fileURLWithPath: NSHomeDirectory())
        let task = Task.detached(priority: .utility) { () -> Int64 in
            Self.enumerateDirectorySize(at: homeURL)
        }

        inFlightSandboxSizeTask = task
        let total = await task.value
        inFlightSandboxSizeTask = nil

        if !Task.isCancelled && sandboxSizeGeneration == currentGen {
            cachedSandboxSize = (total, Date())
        }

        return total
    }

    func calculateDirectorySize(at url: URL) async -> Int64 {
        Self.enumerateDirectorySize(at: url)
    }

    /// Cooperative, cancellation-aware directory enumeration executed strictly inside background actor contexts.
    private static func enumerateDirectorySize(at url: URL) -> Int64 {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return 0 }
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }

        var totalSize: Int64 = 0
        var inspectedCount = 0
        for case let fileURL as URL in enumerator {
            inspectedCount += 1
            if inspectedCount % 64 == 0 && Task.isCancelled {
                break
            }
            guard let values = try? fileURL.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true else {
                continue
            }
            let allocated = values.totalFileAllocatedSize.map(Int64.init)
            let regular = values.fileSize.map(Int64.init)
            totalSize += allocated ?? regular ?? 0
        }
        return totalSize
    }

    // MARK: - 5. Cache Invalidation & Test Controls

    func invalidateCacheScan() {
        cacheGeneration &+= 1
        cachedCachePartitions = nil
    }

    func invalidateJunkScan() {
        junkGeneration &+= 1
        cachedJunkItems = nil
    }

    func invalidateSandboxSize() {
        sandboxSizeGeneration &+= 1
        cachedSandboxSize = nil
    }

    func invalidateAllScanCaches() {
        invalidateCacheScan()
        invalidateJunkScan()
        invalidateSandboxSize()
    }

    func setCacheTTL(_ seconds: TimeInterval) {
        cacheTTLSeconds = max(0, seconds)
    }

    func resetCountersForTesting() {
        executedCacheScanCount = 0
        executedJunkScanCount = 0
        invalidateAllScanCaches()
    }
}
