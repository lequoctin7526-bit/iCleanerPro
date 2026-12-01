import SwiftUI

@main
struct BoosterProApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding: Bool = false

    init() {
        // Begin real Cold Launch timing and apply persisted launch optimization settings immediately.
        AppLaunchOptimizerService.shared.markProcessInit()

        // Returning users bypass splash completely (0ms artificial wait).
        if UserDefaults.standard.bool(forKey: "hasCompletedOnboarding") {
            AppLaunchOptimizerService.shared.markSplashCompleted()
        }

        // Register BGTaskScheduler tasks early during launch (required by Apple before launch completes).
        AutoCleanSchedulerService.shared.registerBackgroundTasks()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if !hasCompletedOnboarding {
                    OnboardingIntroView {
                        let reduce = systemReduceMotion || AppLaunchOptimizerService.shared.loadSettings().reduceAnimations
                        withAnimation(reduce ? nil : .easeInOut(duration: 0.2)) {
                            hasCompletedOnboarding = true
                        }
                    }
                } else {
                    MainTabView()
                }
            }
            .onAppear {
                DispatchQueue.main.async {
                    AppLaunchOptimizerService.shared.markFirstFrameRendered()
                }
            }
            .onChange(of: scenePhase) { phase in
                handleScenePhaseChange(phase)
            }
        }
    }

    private func handleScenePhaseChange(_ phase: ScenePhase) {
        switch phase {
        case .background:
            AutoCleanAppOpenCoordinator.shared.markEnteredBackground()
            Task {
                _ = await AppExitOptimizerService.shared.handleTransitionToBackground()
            }
            AutoCleanSchedulerService.shared.scheduleNextBackgroundTask()
        case .active:
            AppLaunchOptimizerService.shared.handleSceneDidBecomeActive()
            AppExitOptimizerService.shared.handleReturnToForeground()
            // Deferred & debounced: never runs before first Dashboard frame and never loops on every .active flicker.
            AutoCleanAppOpenCoordinator.shared.handleSceneDidBecomeActive()
        case .inactive:
            AppExitOptimizerService.shared.handleWillResignActive()
        @unknown default:
            break
        }
    }
}
