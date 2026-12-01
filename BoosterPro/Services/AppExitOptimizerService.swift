import Foundation
import Photos
import UIKit

extension Notification.Name {
    static let boosterProAnimationsShouldPause = Notification.Name("com.boosterpro.animationsShouldPause")
    static let boosterProAnimationsShouldResume = Notification.Name("com.boosterpro.animationsShouldResume")
}

/// Manages Booster Pro's safe background transitions, pending task cancellation, animation/timer pausing,
/// memory warning recovery, and user data preservation without private APIs or forced termination.
final class AppExitOptimizerService: @unchecked Sendable {
    static let shared = AppExitOptimizerService()

    private let historyKey = "boosterpro_background_cleanup_history_v1"
    private let lock = NSLock()

    private var cancellableTasks: [String: Task<Void, Never>] = [:]
    private var activeTimers: [String: Timer] = [:]
    private var memoryWarningObserver: NSObjectProtocol?

    private(set) var currentTransitionStatus: AppBackgroundTransitionStatus = .active
    private(set) var isAnimationsPaused: Bool = false
    private(set) var lastTemporarilyReleasedMemoryBytes: Int64 = 0

    private let memoryService = MemoryMonitorService()
    private let cacheService = CacheCleanerService()

    private init() {
        registerMemoryWarningObserver()
    }

    deinit {
        if let observer = memoryWarningObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - 1. Pending Non-Critical Task & Timer Registry

    func registerCancellableTask(id: String, task: Task<Void, Never>) {
        lock.lock()
        cancellableTasks[id]?.cancel()
        cancellableTasks[id] = task
        lock.unlock()
    }

    func unregisterCancellableTask(id: String) {
        lock.lock()
        cancellableTasks.removeValue(forKey: id)
        lock.unlock()
    }

    func registerManagedTimer(id: String, timer: Timer) {
        lock.lock()
        activeTimers[id]?.invalidate()
        activeTimers[id] = timer
        lock.unlock()
    }

    var pendingCancellableTaskCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return cancellableTasks.count + activeTimers.count
    }

    var pendingTaskIdentifiers: [String] {
        lock.lock()
        defer { lock.unlock() }
        return Array(cancellableTasks.keys) + Array(activeTimers.keys)
    }

    /// Cancels all registered non-critical tasks and invalidates non-essential timers safely.
    @discardableResult
    func cancelAllNonCriticalTasks() -> Int {
        lock.lock()
        let tasksToCancel = cancellableTasks
        let timersToStop = activeTimers
        cancellableTasks.removeAll()
        activeTimers.removeAll()
        lock.unlock()

        for (_, task) in tasksToCancel {
            task.cancel()
        }
        for (_, timer) in timersToStop {
            timer.invalidate()
        }

        return tasksToCancel.count + timersToStop.count
    }

    // MARK: - 2. Background Transition Lifecycle (Never Assumes applicationWillTerminate)

    /// Executed immediately when Booster Pro moves to Background.
    /// Saves user state, cancels non-critical requests, pauses animations, and safely releases regenerable memory.
    func handleTransitionToBackground(
        selectedTabRawValue: String? = nil,
        activeScreen: String? = nil
    ) async -> BackgroundTransitionRecord {
        let launchService = AppLaunchOptimizerService.shared
        let settings = launchService.loadSettings()

        // Mark background entry timestamp for accurate Warm Launch vs Resume classification
        launchService.markEnteredBackground(at: Date())

        // 1. Always preserve user data & restorable UI state immediately on background transition
        var savedKeys: [String] = []
        var state = launchService.loadRestorableState()
        if let tab = selectedTabRawValue {
            state.selectedTabRawValue = tab
        }
        if let screen = activeScreen {
            state.lastActiveScreen = screen
        }
        state.lastBackgroundedAt = Date()
        state.pendingTaskIdentifiers = pendingTaskIdentifiers
        if settings.preserveUserData {
            launchService.saveRestorableState(state)
            UserDefaults.standard.synchronize()
            savedKeys.append("RestorableAppState")
            savedKeys.append("AppLifecycleSettings")
            savedKeys.append("PerformanceHistory")
        }

        // 2. Cancel non-critical pending tasks & timers
        let cancelledCount = cancelAllNonCriticalTasks()

        // 3. Pause non-essential animations
        lock.lock()
        isAnimationsPaused = true
        currentTransitionStatus = .backgroundedSafe
        lock.unlock()
        NotificationCenter.default.post(name: .boosterProAnimationsShouldPause, object: nil)

        // 4. Release regenerable in-memory objects if Background Cleanup is enabled
        var releasedMemoryBytes: Int64 = 0
        var clearedTempBytes: Int64 = 0

        if settings.enableBackgroundCleanup {
            let beforeRAM = memoryService.captureSnapshot()
            let estimatedImageCache = ImageCacheManager.shared.estimatedBytesUsed

            autoreleasepool {
                ImageCacheManager.shared.purgeAll()
                let auth = PHPhotoLibrary.authorizationStatus(for: .readWrite)
                if auth == .authorized || auth == .limited {
                    PhotoAnalysisService.sharedCachingManager.stopCachingImagesForAllAssets()
                }
            }

            // Strictly only clear sandbox temporary files if user explicitly opted in.
            // Important caches, Documents, and UserDefaults are NEVER deleted on background.
            if settings.clearTemporaryCacheOnBackground {
                let tempResult = await cacheService.cleanTemporaryFilesOnly()
                clearedTempBytes = tempResult.freedBytes
            }

            let afterRAM = memoryService.captureSnapshot()
            let footprintDelta = max(0, Int64(beforeRAM.appFootprintBytes) - Int64(afterRAM.appFootprintBytes))
            releasedMemoryBytes = max(footprintDelta, estimatedImageCache)
        }

        lock.lock()
        lastTemporarilyReleasedMemoryBytes = releasedMemoryBytes
        lock.unlock()

        let record = BackgroundTransitionRecord(
            triggerReason: "Chuyển xuống nền (Background)",
            savedStateKeys: savedKeys,
            cancelledTasksCount: cancelledCount,
            releasedMemoryBytes: releasedMemoryBytes,
            clearedTempCacheBytes: clearedTempBytes,
            pausedAnimations: true,
            userDataPreserved: settings.preserveUserData,
            success: true
        )

        saveHistoryRecord(record)

        await DiagnosticLogger.shared.log(
            "Background transition safe cleanup completed: cancelled \(cancelledCount) tasks, released \(releasedMemoryBytes) bytes, tempCleared \(clearedTempBytes) bytes.",
            category: "ExitOptimizer"
        )

        return record
    }

    /// Called when returning to foreground.
    func handleReturnToForeground() {
        let settings = AppLaunchOptimizerService.shared.loadSettings()

        lock.lock()
        currentTransitionStatus = .active
        isAnimationsPaused = settings.reduceAnimations
        lock.unlock()

        if !settings.reduceAnimations {
            NotificationCenter.default.post(name: .boosterProAnimationsShouldResume, object: nil)
        }
    }

    func handleWillResignActive() {
        lock.lock()
        currentTransitionStatus = .inactive
        lock.unlock()
    }

    // MARK: - 3. Memory Warning Handling (Regenerable Objects Only)

    private func registerMemoryWarningObserver() {
        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            _ = self?.handleMemoryWarning()
        }
    }

    /// Releases regenerable in-memory caches while preserving user Documents, settings, and protected state.
    @discardableResult
    func handleMemoryWarning() -> BackgroundTransitionRecord {
        let beforeRAM = memoryService.captureSnapshot()
        let estimatedImageBytes = ImageCacheManager.shared.estimatedBytesUsed
        let urlMemBefore = Int64(URLCache.shared.currentMemoryUsage)

        autoreleasepool {
            // 1. Release regenerable image cache
            ImageCacheManager.shared.purgeAll()

            // 2. Release volatile URLCache memory responses (never deletes Documents or UserDefaults)
            URLCache.shared.removeAllCachedResponses()

            // 3. Stop PhotoKit caching if authorized
            let auth = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            if auth == .authorized || auth == .limited {
                PhotoAnalysisService.sharedCachingManager.stopCachingImagesForAllAssets()
            }
        }

        let cancelled = cancelAllNonCriticalTasks()
        let afterRAM = memoryService.captureSnapshot()
        let footprintDelta = max(0, Int64(beforeRAM.appFootprintBytes) - Int64(afterRAM.appFootprintBytes))
        let estimatedReleased = max(footprintDelta, estimatedImageBytes + urlMemBefore)

        lock.lock()
        currentTransitionStatus = .memoryWarningHandled
        lastTemporarilyReleasedMemoryBytes = estimatedReleased
        lock.unlock()

        let record = BackgroundTransitionRecord(
            triggerReason: "Cảnh báo bộ nhớ hệ thống (Memory Warning)",
            savedStateKeys: ["Documents (Bảo toàn)", "UserDefaults (Bảo toàn)"],
            cancelledTasksCount: cancelled,
            releasedMemoryBytes: estimatedReleased,
            clearedTempCacheBytes: 0,
            pausedAnimations: isAnimationsPaused,
            userDataPreserved: true,
            success: true
        )

        saveHistoryRecord(record)

        Task {
            await DiagnosticLogger.shared.log(
                "Memory warning handled safely: released ~\(estimatedReleased) bytes regenerable cache; user Documents preserved.",
                category: "ExitOptimizer"
            )
        }

        return record
    }

    // MARK: - 4. Manual Background Behavior Optimization

    /// Verifies and optimizes background behavior immediately on user request.
    func optimizeBackgroundBehaviorNow() async -> BackgroundTransitionRecord {
        let launchService = AppLaunchOptimizerService.shared
        var settings = launchService.loadSettings()
        settings.enableBackgroundCleanup = true
        settings.preserveUserData = true
        launchService.saveSettings(settings)

        let beforeRAM = memoryService.captureSnapshot()
        let estimatedImageBytes = ImageCacheManager.shared.estimatedBytesUsed

        // Persist current state safely
        let state = launchService.loadRestorableState()
        launchService.saveRestorableState(state)

        // Cancel stale tasks
        let cancelled = cancelAllNonCriticalTasks()

        // Release regenerable image memory safely
        autoreleasepool {
            ImageCacheManager.shared.purgeAll()
        }

        var tempCleared: Int64 = 0
        if settings.clearTemporaryCacheOnBackground {
            let tempResult = await cacheService.cleanTemporaryFilesOnly()
            tempCleared = tempResult.freedBytes
        }

        let afterRAM = memoryService.captureSnapshot()
        let delta = max(0, Int64(beforeRAM.appFootprintBytes) - Int64(afterRAM.appFootprintBytes))
        let released = max(delta, estimatedImageBytes)

        lock.lock()
        lastTemporarilyReleasedMemoryBytes = released
        lock.unlock()

        let record = BackgroundTransitionRecord(
            triggerReason: "Tối ưu hành vi nền thủ công",
            savedStateKeys: ["RestorableAppState", "AppLifecycleSettings"],
            cancelledTasksCount: cancelled,
            releasedMemoryBytes: released,
            clearedTempCacheBytes: tempCleared,
            pausedAnimations: false,
            userDataPreserved: true,
            success: true
        )

        saveHistoryRecord(record)
        return record
    }

    // MARK: - 5. History Persistence

    func loadBackgroundHistory() -> [BackgroundTransitionRecord] {
        guard let data = UserDefaults.standard.data(forKey: historyKey),
              let decoded = try? JSONDecoder().decode([BackgroundTransitionRecord].self, from: data) else {
            return []
        }
        return decoded
    }

    func saveHistoryRecord(_ record: BackgroundTransitionRecord) {
        var current = loadBackgroundHistory()
        current.insert(record, at: 0)
        if current.count > 50 {
            current = Array(current.prefix(50))
        }
        if let encoded = try? JSONEncoder().encode(current) {
            UserDefaults.standard.set(encoded, forKey: historyKey)
        }
    }

    func clearBackgroundHistory() {
        UserDefaults.standard.removeObject(forKey: historyKey)
        lock.lock()
        lastTemporarilyReleasedMemoryBytes = 0
        lock.unlock()
    }
}
