import SwiftUI

/// Animated splash reveal screen shown briefly on app launch.
struct AppSplashView: View {
    let onFinished: () -> Void

    @State private var scaleEffect: CGFloat = 0.75
    @State private var opacity: Double = 0.0
    @State private var ringRotation: Double = 0
    @State private var ringPulse: CGFloat = 1.0

    var body: some View {
        ZStack {
            // Dark elegant background
            Color(red: 0.05, green: 0.06, blue: 0.10)
                .ignoresSafeArea()

            // Subtle glowing backdrop
            RadialGradient(
                colors: [AppTheme.primaryAccent.opacity(0.25), Color.clear],
                center: .center,
                startRadius: 20,
                endRadius: 260
            )
            .ignoresSafeArea()

            VStack(spacing: 24) {
                // Branded logo with animated neon rings
                ZStack {
                    Circle()
                        .stroke(
                            AngularGradient(
                                colors: [AppTheme.primaryAccent, AppTheme.secondaryAccent, GamingTheme.neonGreen, AppTheme.primaryAccent],
                                center: .center
                            ),
                            lineWidth: 3
                        )
                        .frame(width: 130, height: 130)
                        .rotationEffect(.degrees(ringRotation))
                        .scaleEffect(ringPulse)

                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [AppTheme.primaryAccent, AppTheme.secondaryAccent],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 104, height: 104)
                        .shadow(color: AppTheme.primaryAccent.opacity(0.5), radius: 18, x: 0, y: 8)

                    Image(systemName: "sparkles.rectangle.stack.fill")
                        .font(.system(size: 46, weight: .bold))
                        .foregroundStyle(.white)
                }

                VStack(spacing: 6) {
                    Text("Booster Pro")
                        .font(.system(size: 32, weight: .black, design: .rounded))
                        .foregroundStyle(.white)

                    Text("DEVICE OPTIMIZER & GAME BOOSTER")
                        .font(.system(size: 10, weight: .heavy, design: .monospaced))
                        .foregroundStyle(AppTheme.secondaryAccent)
                        .tracking(1.5)
                }

                // Loading progress indicator
                ProgressView()
                    .tint(AppTheme.secondaryAccent)
                    .scaleEffect(0.9)
                    .padding(.top, 12)
            }
            .scaleEffect(scaleEffect)
            .opacity(opacity)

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
            .opacity(opacity)
        }
        .onAppear {
            let launchSettings = AppLaunchOptimizerService.shared.loadSettings()
            let reduce = launchSettings.reduceAnimations

            if reduce {
                scaleEffect = 1.0
                opacity = 1.0
            } else {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.78)) {
                    scaleEffect = 1.0
                    opacity = 1.0
                }

                withAnimation(.linear(duration: 3.0).repeatForever(autoreverses: false)) {
                    ringRotation = 360
                }

                withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                    ringPulse = 1.08
                }
            }

            // Use optimized splash delay so Dashboard renders quickly without blocking the user
            let delay = AppLaunchOptimizerService.shared.recommendedSplashDelaySeconds
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                onFinished()
            }
        }
    }
}
