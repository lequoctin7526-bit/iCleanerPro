import SwiftUI

/// Lightweight, non-blocking branded entrance view for Booster Pro.
/// Enforces ZERO mandatory startup timer delay, avoids infinite repeating animations on launch,
/// and respects Accessibility Reduce Motion.
struct AppSplashView: View {
    /// Kept explicitly at 0 seconds so tests and callers verify there is no mandatory 1.8s delay.
    static let mandatoryDelaySeconds: TimeInterval = 0.0

    /// Returning users bypass the splash screen completely to reach the Dashboard immediately.
    static func shouldShowBlockingSplash(hasCompletedOnboarding: Bool) -> Bool {
        false
    }

    let onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var opacity: Double = 0.0
    @State private var didComplete = false

    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.06, blue: 0.10)
                .ignoresSafeArea()

            VStack(spacing: 22) {
                ZStack {
                    Circle()
                        .stroke(
                            AngularGradient(
                                colors: [AppTheme.primaryAccent, AppTheme.secondaryAccent, GamingTheme.neonGreen, AppTheme.primaryAccent],
                                center: .center
                            ),
                            lineWidth: 2.5
                        )
                        .frame(width: 118, height: 118)

                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [AppTheme.primaryAccent, AppTheme.secondaryAccent],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 96, height: 96)

                    Image(systemName: "sparkles.rectangle.stack.fill")
                        .font(.system(size: 42, weight: .bold))
                        .foregroundStyle(.white)
                }

                VStack(spacing: 6) {
                    Text("Booster Pro")
                        .font(.system(size: 30, weight: .black, design: .rounded))
                        .foregroundStyle(.white)

                    Text("DEVICE OPTIMIZER & GAME BOOSTER")
                        .font(.system(size: 10, weight: .heavy, design: .monospaced))
                        .foregroundStyle(AppTheme.secondaryAccent)
                        .tracking(1.5)
                }

                Button {
                    finishImmediately()
                } label: {
                    Text("Tiếp tục ngay")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 10)
                        .background(GamingTheme.neonGradient)
                        .clipShape(Capsule())
                }
                .padding(.top, 8)
            }
            .opacity(reduceMotion ? 1.0 : opacity)

            // Creator Attribution & Facebook Link
            VStack {
                Spacer()

                VStack(spacing: 6) {
                    Text(DeveloperInfo.appCreatedBy)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))

                    Link(destination: URL(string: DeveloperInfo.facebookURL)!) {
                        HStack(spacing: 5) {
                            Image(systemName: "link.circle.fill")
                                .font(.system(size: 12, weight: .bold))
                            Text("Facebook: \(DeveloperInfo.creatorName)")
                                .font(.system(size: 11, weight: .bold))
                        }
                        .foregroundStyle(AppTheme.secondaryAccent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.12))
                        .clipShape(Capsule())
                    }
                }
                .padding(.bottom, 28)
            }
            .opacity(reduceMotion ? 1.0 : opacity)
        }
        .onAppear {
            if reduceMotion {
                opacity = 1.0
            } else {
                withAnimation(.easeOut(duration: 0.15)) {
                    opacity = 1.0
                }
            }
            // Complete immediately on the next runloop turn without any arbitrary blocking delay.
            DispatchQueue.main.async {
                finishImmediately()
            }
        }
    }

    private func finishImmediately() {
        guard !didComplete else { return }
        didComplete = true
        AppLaunchOptimizerService.shared.markSplashCompleted()
        onFinished()
    }
}
