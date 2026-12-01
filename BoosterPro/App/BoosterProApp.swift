import SwiftUI

@main
struct BoosterProApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding: Bool = false
    @State private var isShowingSplash: Bool = true

    init() {
        // Begin real Cold Launch timing and apply persisted launch optimization settings immediately.
        AppLaunchOptimizerService.shared.markProcessInit()

        // Register BGTaskScheduler tasks early during launch (required by Apple before launch completes).
        AutoCleanSchedulerService.shared.registerBackgroundTasks()
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                if isShowingSplash {
                    AppSplashView {
                        let reduce = AppLaunchOptimizerService.shared.loadSettings().reduceAnimations
                        withAnimation(reduce ? nil : .easeInOut(duration: 0.25)) {
                            isShowingSplash = false
                        }
                    }
                    .transition(.opacity)
                } else if !hasCompletedOnboarding {
                    OnboardingIntroView {
                        let reduce = AppLaunchOptimizerService.shared.loadSettings().reduceAnimations
                        withAnimation(reduce ? nil : .easeInOut(duration: 0.25)) {
                            hasCompletedOnboarding = true
                        }
                    }
                    .transition(.asymmetric(insertion: .opacity, removal: .opacity.combined(with: .scale(scale: 0.96))))
                } else {
                    MainTabView()
                        .transition(.opacity)
                }
            }
            .animation(
                AppLaunchOptimizerService.shared.loadSettings().reduceAnimations ? nil : .easeInOut(duration: 0.25),
                value: isShowingSplash
            )
            .animation(
                AppLaunchOptimizerService.shared.loadSettings().reduceAnimations ? nil : .easeInOut(duration: 0.25),
                value: hasCompletedOnboarding
            )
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
            Task {
                _ = await AppExitOptimizerService.shared.handleTransitionToBackground()
            }
            AutoCleanSchedulerService.shared.scheduleNextBackgroundTask()
        case .active:
            AppLaunchOptimizerService.shared.handleSceneDidBecomeActive()
            AppExitOptimizerService.shared.handleReturnToForeground()
            checkOnAppOpenTriggers()
        case .inactive:
            AppExitOptimizerService.shared.handleWillResignActive()
        @unknown default:
            break
        }
    }

    private func checkOnAppOpenTriggers() {
        let config = AutoCleanSchedulerService.shared.loadConfiguration()
        guard config.isMasterEnabled else { return }

        if config.schedule.frequency == .onAppOpen {
            Task {
                _ = await AutoCleanSchedulerService.shared.executeClean(
                    trigger: "Khi mở ứng dụng (On App Open)",
                    isBackground: false
                )
            }
        }
    }
}
