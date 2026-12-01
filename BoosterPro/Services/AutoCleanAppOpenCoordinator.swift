import Foundation
import SwiftUI

/// Coordinates deferred, debounced, single-run Auto Clean execution on app open.
/// Ensures Auto Clean NEVER runs before the first Dashboard frame, does not fire repeatedly on
/// rapid scene activations, does not compete with Dashboard full scans, and allows safe user cancellation.
@MainActor
final class AutoCleanAppOpenCoordinator: ObservableObject {
    static let shared = AutoCleanAppOpenCoordinator()

    @Published private(set) var isRunning: Bool = false
    @Published private(set) var statusMessage: String?

    /// Minimum debounce interval between automatic app-open cleanups (10 minutes).
    var debounceIntervalSeconds: TimeInterval = 600

    private var hasTriggeredOnInitialLaunch: Bool = false
    private var hasBeenBackgroundedSinceLastActive: Bool = false
    private var isDashboardUsable: Bool = false
    private var lastExecutionDate: Date?
    private var activeTask: Task<Void, Never>?

    private let scheduler = AutoCleanSchedulerService.shared

    private init() {}

    /// Called by DashboardView once Stage A has rendered its first interactive frame.
    func markDashboardBecameUsable() {
        let wasUsable = isDashboardUsable
        isDashboardUsable = true
        if !wasUsable {
            scheduleIfEligible(isReturningFromBackground: false)
        }
    }

    func markEnteredBackground() {
        hasBeenBackgroundedSinceLastActive = true
    }

    /// Called on `.active` scene transitions; ignores non-background flickers (e.g. Control Center / Face ID).
    func handleSceneDidBecomeActive() {
        guard isDashboardUsable else { return }
        guard hasBeenBackgroundedSinceLastActive else {
            // Rapid .inactive -> .active transition without backgrounding: do NOT re-trigger Auto Clean.
            return
        }
        hasBeenBackgroundedSinceLastActive = false
        scheduleIfEligible(isReturningFromBackground: true)
    }

    /// Pure eligibility check used both at runtime and in regression unit tests.
    func shouldTriggerAppOpenClean(
        config: AutoCleanConfiguration,
        isReturningFromBackground: Bool,
        now: Date = Date()
    ) -> Bool {
        guard config.isMasterEnabled else { return false }
        guard config.schedule.frequency == .onAppOpen else { return false }
        guard !isRunning, activeTask == nil, !scheduler.isCleaningInProgress else { return false }

        if !isReturningFromBackground && hasTriggeredOnInitialLaunch {
            return false
        }

        if let lastRun = lastExecutionDate, now.timeIntervalSince(lastRun) < debounceIntervalSeconds {
            return false
        }

        let eval = scheduler.evaluateConditions(
            config: config,
            trigger: isReturningFromBackground ? "Quay lại ứng dụng (Resume)" : "Khởi chạy ứng dụng",
            isBackground: false
        )
        return eval.allowed
    }

    @discardableResult
    func scheduleIfEligible(isReturningFromBackground: Bool, now: Date = Date()) -> Bool {
        let config = scheduler.loadConfiguration()
        guard shouldTriggerAppOpenClean(
            config: config,
            isReturningFromBackground: isReturningFromBackground,
            now: now
        ) else {
            return false
        }

        if !isReturningFromBackground {
            hasTriggeredOnInitialLaunch = true
        }
        lastExecutionDate = now
        isRunning = true
        statusMessage = "Đang tự động dọn dẹp an toàn ở chế độ ưu tiên thấp..."

        let triggerLabel = isReturningFromBackground
            ? "Quay lại ứng dụng (On Resume)"
            : "Sau khi mở ứng dụng (Deferred On App Open)"

        let task = Task(priority: .utility) { [weak self] in
            // Wait cooperatively if Dashboard is currently performing a full file-system scan
            // so Auto Clean never competes for disk I/O with the user's initial Dashboard load.
            var waitCycles = 0
            while await FileSystemScannerActor.shared.isAnyFullScanInProgress && waitCycles < 30 {
                guard !Task.isCancelled else { break }
                try? await Task.sleep(nanoseconds: 250_000_000)
                waitCycles += 1
            }

            guard !Task.isCancelled else {
                await MainActor.run {
                    self?.finishState(message: nil)
                }
                return
            }

            let result = await AutoCleanSchedulerService.shared.executeClean(
                trigger: triggerLabel,
                isBackground: false
            )

            await MainActor.run {
                if Task.isCancelled {
                    self?.finishState(message: "Đã hủy tự động dọn dẹp an toàn.")
                } else if result.wasSuccessful {
                    let freed = ByteFormatterUtil.formatFileSize(result.bytesFreed)
                    self?.finishState(message: "Auto Clean hoàn tất (\(freed) đã giải phóng).")
                } else if let skipped = result.skippedReason, !skipped.isEmpty {
                    self?.finishState(message: skipped)
                } else {
                    self?.finishState(message: nil)
                }
            }
        }

        activeTask = task
        AppExitOptimizerService.shared.registerCancellableTask(id: "deferred_autoclean_on_open", task: task)
        return true
    }

    func cancelRunningAutoClean() {
        scheduler.requestCancellation()
        activeTask?.cancel()
        activeTask = nil
        AppExitOptimizerService.shared.unregisterCancellableTask(id: "deferred_autoclean_on_open")
        isRunning = false
        statusMessage = "Đã hủy tự động dọn dẹp."
    }

    func dismissStatusBanner() {
        if !isRunning {
            statusMessage = nil
        }
    }

    private func finishState(message: String?) {
        isRunning = false
        activeTask = nil
        AppExitOptimizerService.shared.unregisterCancellableTask(id: "deferred_autoclean_on_open")
        statusMessage = message
    }

    /// Resets in-memory guards cleanly for deterministic unit testing.
    func resetStateForTesting() {
        activeTask?.cancel()
        activeTask = nil
        isRunning = false
        statusMessage = nil
        hasTriggeredOnInitialLaunch = false
        hasBeenBackgroundedSinceLastActive = false
        isDashboardUsable = false
        lastExecutionDate = nil
    }
}
