import SwiftUI

/// Cyberpunk Neon + Liquid Glass App Launch & Exit Optimizer Dashboard for Booster Pro.
/// Shows strictly measured real telemetry ("Not enough data" when unavailable) with zero fake benchmarks.
struct AppLaunchOptimizerView: View {
    @StateObject private var viewModel = AppLaunchExitViewModel()
    @Binding var selectedTab: MainTabView.Tab
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dismiss) private var dismiss

    private var shouldReduceMotion: Bool {
        systemReduceMotion || viewModel.settings.reduceAnimations
    }

    var body: some View {
        ZStack {
            GamingTheme.darkBackground.ignoresSafeArea()

            // Subtle ambient neon glow backdrop
            RadialGradient(
                colors: [GamingTheme.neonCyan.opacity(0.14), Color.clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 340
            )
            .ignoresSafeArea()

            ScrollView {
                LazyVStack(spacing: 16) {
                    headerBannerCard

                    if let feedback = viewModel.actionFeedbackBanner {
                        feedbackBanner(feedback)
                    }

                    launchPerformanceCard
                    mainActionsCard

                    if let report = viewModel.lastAuditReport {
                        auditFindingsCard(report)
                    }

                    exitAndBackgroundCard
                    performanceHistoryCard
                    performanceMonitoringCard
                    integratedModulesCard
                    honestyDisclosureCard
                }
                .padding(16)
            }
        }
        .preferredColorScheme(.dark)
        .navigationTitle("App Launch & Exit Optimizer")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 12) {
                    Button {
                        Task { await viewModel.refreshAllAsync() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundStyle(GamingTheme.neonCyan)
                    }
                    .accessibilityLabel("Làm mới số liệu")

                    Button {
                        viewModel.showSettingsSheet = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .foregroundStyle(GamingTheme.neonGreen)
                    }
                    .accessibilityLabel("Cài đặt tối ưu khởi chạy")
                }
            }
        }
        .sheet(isPresented: $viewModel.showQuickLauncherSheet) {
            QuickAppLauncherView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showAppCloseAssistantSheet) {
            AppCloseAssistantView()
        }
        .sheet(isPresented: $viewModel.showSettingsSheet) {
            AppLifecycleSettingsView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showAutoCleanSheet) {
            AutoCleanSettingsView()
        }
        .task {
            await viewModel.refreshAllAsync()
        }
    }

    // MARK: - 1. Header Banner

    private var headerBannerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(GamingTheme.cyberGradient)
                        .frame(width: 48, height: 48)
                    Image(systemName: "bolt.horizontal.circle.fill")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("LAUNCH & EXIT ENGINE")
                            .font(.system(size: 12, weight: .black, design: .monospaced))
                            .foregroundStyle(GamingTheme.neonCyan)
                        Text("iOS PUBLIC API")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(GamingTheme.neonGreen)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(GamingTheme.neonGreen.opacity(0.16))
                            .clipShape(Capsule())
                    }

                    Text("Tối ưu tốc độ mở, Smart Resume và dọn tài nguyên nền an toàn cho Booster Pro.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.82))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .liquidGlassCard(glowColor: GamingTheme.neonCyan.opacity(0.32), cornerRadius: 20, padding: 16)
    }

    private func feedbackBanner(_ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(GamingTheme.neonGreen)
            Text(text)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button {
                viewModel.actionFeedbackBanner = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.bold())
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(12)
        .background(GamingTheme.neonGreen.opacity(0.14))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(GamingTheme.neonGreen.opacity(0.35), lineWidth: 1)
        )
    }

    // MARK: - 2. Launch Performance Section

    private var launchPerformanceCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("LAUNCH PERFORMANCE", systemImage: "gauge.with.dots.needle.67percent")
                    .font(.system(size: 12, weight: .heavy, design: .monospaced))
                    .foregroundStyle(GamingTheme.neonCyan)
                Spacer()
                Text(PerformanceDataSource.currentSession.badgeTitle)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(GamingTheme.neonGreen)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(GamingTheme.neonGreen.opacity(0.14))
                    .clipShape(Capsule())
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                metricTile(
                    title: "Cold Launch Time",
                    value: viewModel.formatMs(viewModel.coldLaunchMs),
                    subtitle: "Khởi chạy tiến trình mới",
                    accent: GamingTheme.neonCyan
                )
                metricTile(
                    title: "Warm Launch Time",
                    value: viewModel.formatMs(viewModel.warmLaunchMs),
                    subtitle: "Trở lại sau nền dài (>5p)",
                    accent: GamingTheme.neonPurple
                )
                metricTile(
                    title: "Resume Time",
                    value: viewModel.formatMs(viewModel.resumeMs),
                    subtitle: "Quay lại từ nền (không restart)",
                    accent: GamingTheme.neonGreen
                )
                metricTile(
                    title: "First Frame Time",
                    value: viewModel.formatMs(viewModel.firstFrameMs),
                    subtitle: "Khung hình đầu tiên",
                    accent: GamingTheme.neonOrange
                )
            }

            VStack(spacing: 8) {
                statusRow(label: "Dashboard First Render (Stage A)", value: viewModel.formatMs(viewModel.dashboardFirstRenderMs), accent: GamingTheme.neonCyan)
                statusRow(label: "Lightweight Data Ready (Stage B)", value: viewModel.formatMs(viewModel.dashboardLightweightReadyMs), accent: GamingTheme.neonGreen)
                statusRow(label: "Time to Interactive", value: viewModel.formatMs(viewModel.timeToInteractiveMs), accent: GamingTheme.neonGreen)
                statusRow(label: "Full Cache Scan Duration", value: viewModel.formatMs(viewModel.lastFullCacheScanMs), accent: GamingTheme.neonOrange)
                statusRow(label: "Full Junk Scan Duration", value: viewModel.formatMs(viewModel.lastFullJunkScanMs), accent: GamingTheme.neonPurple)
                statusRow(label: "Dashboard Ready Time", value: viewModel.formatMs(viewModel.dashboardReadyMs), accent: GamingTheme.neonGreen)
            }
        }
        .gamingCard(glowColor: GamingTheme.neonCyan.opacity(0.28), cornerRadius: 20, padding: 16)
    }

    private func metricTile(title: String, value: String, subtitle: String, accent: Color) -> some View {
        let isMissing = (value == "Not enough data")
        return VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.72))
                .lineLimit(1)
            Text(value)
                .font(.system(size: isMissing ? 12 : 17, weight: .heavy, design: .monospaced))
                .foregroundStyle(isMissing ? .white.opacity(0.45) : accent)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(subtitle)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.52))
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(GamingTheme.cardBackgroundAlt)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(accent.opacity(isMissing ? 0.12 : 0.28), lineWidth: 1)
        )
    }

    // MARK: - 3. Main Actions Section

    private var mainActionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("MAIN ACTIONS", systemImage: "command.circle.fill")
                .font(.system(size: 12, weight: .heavy, design: .monospaced))
                .foregroundStyle(GamingTheme.neonGreen)

            VStack(spacing: 10) {
                actionRowButton(
                    title: "Analyze Launch Performance",
                    subtitle: "Đo độ trễ Main Thread, trạng thái cache tái sử dụng & phiên khởi chạy",
                    icon: "waveform.path.ecg",
                    color: GamingTheme.neonCyan,
                    isLoading: viewModel.isAnalyzing
                ) {
                    Task { await viewModel.analyzeLaunchPerformance() }
                }

                actionRowButton(
                    title: "Optimize Booster Pro Launch",
                    subtitle: "Tối ưu giới hạn ImageCache/URLCache, bật Lazy Loading & Smart Resume",
                    icon: "bolt.fill",
                    color: GamingTheme.neonGreen,
                    isLoading: viewModel.isOptimizingLaunch
                ) {
                    Task { await viewModel.optimizeBoosterProLaunch() }
                }

                actionRowButton(
                    title: "Optimize Background Behavior",
                    subtitle: "Bảo toàn dữ liệu người dùng, hủy tác vụ thừa & giải phóng cache tạm an toàn",
                    icon: "moon.stars.fill",
                    color: GamingTheme.neonPurple,
                    isLoading: viewModel.isOptimizingBackground
                ) {
                    Task { await viewModel.optimizeBackgroundBehavior() }
                }

                HStack(spacing: 10) {
                    compactActionTile(
                        title: "Open Quick App Launcher",
                        icon: "square.grid.2x2.fill",
                        color: GamingTheme.neonOrange
                    ) {
                        viewModel.showQuickLauncherSheet = true
                    }

                    compactActionTile(
                        title: "App Close Instructions",
                        icon: "hand.draw.fill",
                        color: GamingTheme.neonPink
                    ) {
                        viewModel.showAppCloseAssistantSheet = true
                    }
                }
            }
        }
        .gamingCard(glowColor: GamingTheme.neonGreen.opacity(0.25), cornerRadius: 20, padding: 16)
    }

    private func actionRowButton(
        title: String,
        subtitle: String,
        icon: String,
        color: Color,
        isLoading: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(color.opacity(0.18))
                        .frame(width: 40, height: 40)
                    if isLoading {
                        ProgressView().tint(color)
                    } else {
                        Image(systemName: icon)
                            .font(.subheadline.bold())
                            .foregroundStyle(color)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.65))
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(color.opacity(0.8))
            }
            .padding(12)
            .background(GamingTheme.cardBackgroundAlt)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(color.opacity(0.26), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(isLoading)
    }

    private func compactActionTile(
        title: String,
        icon: String,
        color: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon)
                    .font(.title3.bold())
                    .foregroundStyle(color)
                Text(title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(GamingTheme.cardBackgroundAlt)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(color.opacity(0.32), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Audit Report Findings

    private func auditFindingsCard(_ report: LaunchOptimizationAuditReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("KẾT QUẢ PHÂN TÍCH PHIÊN HIỆN TẠI", systemImage: "doc.text.magnifyingglass")
                .font(.system(size: 11, weight: .heavy, design: .monospaced))
                .foregroundStyle(GamingTheme.neonCyan)

            ForEach(report.findings, id: \.self) { finding in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "circle.fill")
                        .font(.system(size: 5))
                        .foregroundStyle(GamingTheme.neonCyan)
                        .padding(.top, 5)
                    Text(finding)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.88))
                }
            }

            if !report.appliedOptimizations.isEmpty {
                Divider().overlay(Color.white.opacity(0.1))
                Text("Tối ưu đang kích hoạt:")
                    .font(.caption2.bold())
                    .foregroundStyle(GamingTheme.neonGreen)
                ForEach(report.appliedOptimizations, id: \.self) { opt in
                    Label(opt, systemImage: "checkmark.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.78))
                }
            }
        }
        .gamingCard(glowColor: GamingTheme.neonCyan.opacity(0.22), cornerRadius: 18, padding: 14)
    }

    // MARK: - 4. Exit & Background Section

    private var exitAndBackgroundCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("EXIT & BACKGROUND", systemImage: "arrow.down.to.line.circle.fill")
                    .font(.system(size: 12, weight: .heavy, design: .monospaced))
                    .foregroundStyle(GamingTheme.neonPurple)
                Spacer()
                if !viewModel.backgroundHistory.isEmpty {
                    Button("Xóa lịch sử") {
                        viewModel.clearBackgroundHistory()
                    }
                    .font(.caption2.bold())
                    .foregroundStyle(.white.opacity(0.6))
                }
            }

            VStack(spacing: 8) {
                statusRow(label: "Background Transition Status", value: viewModel.backgroundStatus.rawValue, accent: GamingTheme.neonPurple)
                statusRow(label: "Pending Tasks", value: "\(viewModel.pendingTasksCount) tác vụ", accent: GamingTheme.neonCyan)
                statusRow(label: "Reusable Cache", value: viewModel.reusableCacheAgeText, accent: viewModel.reusableCacheValid ? GamingTheme.neonGreen : .white.opacity(0.65))
                statusRow(
                    label: "Temporarily Released Memory",
                    value: viewModel.temporarilyReleasedMemoryBytes > 0
                        ? ByteFormatterUtil.formatMemorySize(UInt64(viewModel.temporarilyReleasedMemoryBytes))
                        : "Not enough data",
                    accent: GamingTheme.neonOrange
                )
            }

            Divider().overlay(Color.white.opacity(0.1))

            Text("Background Cleanup History")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white.opacity(0.8))

            if viewModel.backgroundHistory.isEmpty {
                Text("Not enough data — Chưa ghi nhận sự kiện chuyển nền hoặc cảnh báo bộ nhớ.")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.vertical, 6)
            } else {
                ForEach(viewModel.backgroundHistory.prefix(5)) { item in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: item.userDataPreserved ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(GamingTheme.neonGreen)
                            .font(.caption)
                            .padding(.top, 2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.triggerReason)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                            Text("Hủy \(item.cancelledTasksCount) tác vụ • Giải phóng \(ByteFormatterUtil.formatMemorySize(UInt64(item.releasedMemoryBytes))) • Bảo toàn dữ liệu: \(item.userDataPreserved ? "Có" : "Không")")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.62))
                        }
                        Spacer()
                        Text(item.timestamp, style: .time)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .padding(10)
                    .background(GamingTheme.cardBackgroundAlt)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
        .gamingCard(glowColor: GamingTheme.neonPurple.opacity(0.28), cornerRadius: 20, padding: 16)
    }

    private func statusRow(label: String, value: String, accent: Color) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.72))
            Spacer()
            Text(value)
                .font(.caption.weight(.bold))
                .foregroundStyle(accent)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(GamingTheme.cardBackgroundAlt)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - 5. Performance History & Neon Chart

    private var performanceHistoryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("PERFORMANCE HISTORY", systemImage: "chart.xyaxis.line")
                    .font(.system(size: 12, weight: .heavy, design: .monospaced))
                    .foregroundStyle(GamingTheme.neonOrange)
                Spacer()
                if !viewModel.launchHistory.isEmpty {
                    Button("Đặt lại") {
                        viewModel.clearPerformanceHistory()
                    }
                    .font(.caption2.bold())
                    .foregroundStyle(.white.opacity(0.6))
                }
            }

            HStack(spacing: 8) {
                statPill(title: "Trung bình", value: viewModel.formatMs(viewModel.historyStats.averageMs), color: GamingTheme.neonCyan)
                statPill(title: "Median", value: viewModel.formatMs(viewModel.historyStats.medianMs), color: GamingTheme.neonPurple)
                statPill(title: "P95", value: viewModel.formatMs(viewModel.historyStats.p95Ms), color: GamingTheme.neonOrange)
            }

            HStack(spacing: 8) {
                statPill(title: "Nhanh nhất", value: viewModel.formatMs(viewModel.historyStats.fastestMs), color: GamingTheme.neonGreen)
                statPill(title: "Chậm nhất", value: viewModel.formatMs(viewModel.historyStats.slowestMs), color: GamingTheme.neonPink)
            }

            if viewModel.launchHistory.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.title2)
                        .foregroundStyle(.white.opacity(0.35))
                    Text("Not enough data")
                        .font(.caption.bold())
                        .foregroundStyle(.white.opacity(0.65))
                    Text("Biểu đồ hiệu năng sẽ hiển thị khi có dữ liệu khởi chạy hoặc quay lại thực tế.")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.45))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .background(GamingTheme.cardBackgroundAlt)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                performanceBarChart(Array(viewModel.launchHistory.prefix(12).reversed()))

                VStack(spacing: 6) {
                    ForEach(viewModel.launchHistory.prefix(5)) { entry in
                        HStack {
                            Text(entry.eventType.shortTitle)
                                .font(.system(size: 10, weight: .black, design: .monospaced))
                                .foregroundStyle(colorForEventType(entry.eventType))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(colorForEventType(entry.eventType).opacity(0.16))
                                .clipShape(Capsule())

                            VStack(alignment: .leading, spacing: 1) {
                                Text(entry.eventType.localizedTitle)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white)
                                Text(entry.usedCachedDashboard ? "Tái sử dụng cache hợp lệ" : "Tải mới dữ liệu")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.white.opacity(0.55))
                            }

                            Spacer()

                            Text(viewModel.formatMs(entry.durationMs))
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                        }
                        .padding(8)
                        .background(GamingTheme.cardBackgroundAlt)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
        }
        .gamingCard(glowColor: GamingTheme.neonOrange.opacity(0.25), cornerRadius: 20, padding: 16)
    }

    private func statPill(title: String, value: String, color: Color) -> some View {
        let missing = (value == "Not enough data")
        return VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.65))
            Text(value)
                .font(.system(size: missing ? 10 : 13, weight: .heavy, design: .monospaced))
                .foregroundStyle(missing ? .white.opacity(0.45) : color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .background(GamingTheme.cardBackgroundAlt)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func performanceBarChart(_ items: [LaunchMetricRecord]) -> some View {
        let maxDuration = max(1.0, items.map(\.durationMs).max() ?? 1.0)
        return VStack(alignment: .leading, spacing: 6) {
            Text("Biểu đồ thời gian khởi chạy / quay lại (ms)")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.6))

            HStack(alignment: .bottom, spacing: 6) {
                ForEach(items) { item in
                    let ratio = CGFloat(min(1.0, max(0.08, item.durationMs / maxDuration)))
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(colorForEventType(item.eventType))
                            .frame(height: 84 * ratio)
                            .animation(shouldReduceMotion ? nil : .easeOut(duration: 0.35), value: item.durationMs)
                        Text(String(item.eventType.shortTitle.prefix(1)))
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 105, alignment: .bottom)
            .padding(10)
            .background(GamingTheme.cardBackgroundAlt)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func colorForEventType(_ type: LaunchEventType) -> Color {
        switch type {
        case .coldLaunch: return GamingTheme.neonCyan
        case .warmLaunch: return GamingTheme.neonPurple
        case .resume: return GamingTheme.neonGreen
        }
    }

    // MARK: - 6. Performance Monitoring (Session vs MetricKit)

    private var performanceMonitoringCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("PERFORMANCE MONITORING", systemImage: "cpu.fill")
                .font(.system(size: 12, weight: .heavy, design: .monospaced))
                .foregroundStyle(GamingTheme.neonCyan)

            // Current session measurements
            VStack(alignment: .leading, spacing: 8) {
                Text("1. Đo trong phiên hiện tại (os_signpost & Mach)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(GamingTheme.neonGreen)

                statusRow(
                    label: "Main Thread Dispatch Latency",
                    value: viewModel.formatPreciseMs(viewModel.mainThreadHealth.mainThreadDispatchLatencyMs),
                    accent: GamingTheme.neonCyan
                )
                statusRow(
                    label: "UI Hangs (>100 ms)",
                    value: "\(viewModel.mainThreadHealth.detectedHangsCount) sự kiện",
                    accent: viewModel.mainThreadHealth.detectedHangsCount == 0 ? GamingTheme.neonGreen : GamingTheme.neonOrange
                )
                statusRow(
                    label: "Animation Hitch đo được",
                    value: viewModel.formatPreciseMs(viewModel.mainThreadHealth.measuredHitchMs),
                    accent: GamingTheme.neonPurple
                )
                statusRow(
                    label: "Memory Footprint (Booster Pro)",
                    value: ByteFormatterUtil.formatMemorySize(viewModel.mainThreadHealth.appMemoryFootprintBytes),
                    accent: GamingTheme.neonCyan
                )
                statusRow(
                    label: "CPU Usage (Booster Pro)",
                    value: String(format: "%.1f%%", viewModel.mainThreadHealth.appCPUUsagePercent),
                    accent: GamingTheme.neonOrange
                )
            }

            Divider().overlay(Color.white.opacity(0.1))

            // MetricKit aggregated diagnostics
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("2. Thống kê từ Apple MetricKit")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(GamingTheme.neonPurple)
                    Spacer()
                    Text(viewModel.metricKitSummary.hasData ? "\(viewModel.metricKitSummary.payloadCount) gói" : "Not enough data")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(viewModel.metricKitSummary.hasData ? GamingTheme.neonPurple : .white.opacity(0.5))
                }

                if viewModel.metricKitSummary.hasData {
                    statusRow(label: "MetricKit Avg Launch", value: viewModel.formatMs(viewModel.metricKitSummary.averageLaunchTimeMs), accent: GamingTheme.neonCyan)
                    statusRow(label: "MetricKit Avg Resume", value: viewModel.formatMs(viewModel.metricKitSummary.averageResumeTimeMs), accent: GamingTheme.neonGreen)
                    statusRow(label: "MetricKit Hang Time", value: viewModel.formatMs(viewModel.metricKitSummary.cumulativeHangTimeMs), accent: GamingTheme.neonOrange)
                    if let peak = viewModel.metricKitSummary.peakMemoryBytes {
                        statusRow(label: "MetricKit Peak Memory", value: ByteFormatterUtil.formatMemorySize(UInt64(max(0, peak))), accent: GamingTheme.neonPurple)
                    }
                    if let cpuSec = viewModel.metricKitSummary.cumulativeCPUTimeSeconds {
                        statusRow(label: "MetricKit Cumulative CPU", value: String(format: "%.1f s", cpuSec), accent: GamingTheme.neonCyan)
                    }
                } else {
                    Text("Not enough data — iOS chỉ tổng hợp và gửi báo cáo MetricKit định kỳ (thường mỗi 24 giờ trên thiết bị thật), không trả về tức thì.")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(GamingTheme.cardBackgroundAlt)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
        .gamingCard(glowColor: GamingTheme.neonCyan.opacity(0.24), cornerRadius: 20, padding: 16)
    }

    // MARK: - 7. Integrated Booster Pro Modules (Section 11)

    private var integratedModulesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("LIÊN KẾT MODULE BOOSTER PRO", systemImage: "link.circle.fill")
                .font(.system(size: 11, weight: .heavy, design: .monospaced))
                .foregroundStyle(.white.opacity(0.75))

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                NavigationLink {
                    CacheCleanerView()
                } label: {
                    moduleLinkChip(title: "App Cache Cleaner", icon: "tray.full.fill", color: GamingTheme.neonOrange)
                }
                .buttonStyle(.plain)

                Button {
                    selectedTab = .ram
                    dismiss()
                } label: {
                    moduleLinkChip(title: "RAM Monitor", icon: "memorychip.fill", color: GamingTheme.neonCyan)
                }
                .buttonStyle(.plain)

                NavigationLink {
                    DeviceBoosterView()
                } label: {
                    moduleLinkChip(title: "Device Health", icon: "bolt.shield.fill", color: GamingTheme.neonGreen)
                }
                .buttonStyle(.plain)

                Button {
                    viewModel.showAutoCleanSheet = true
                } label: {
                    moduleLinkChip(title: "Smart Auto Clean", icon: "timer", color: GamingTheme.neonPurple)
                }
                .buttonStyle(.plain)

                Button {
                    selectedTab = .gameBooster
                    dismiss()
                } label: {
                    moduleLinkChip(title: "Game Booster", icon: "gamecontroller.fill", color: GamingTheme.neonPink)
                }
                .buttonStyle(.plain)

                Button {
                    viewModel.showSettingsSheet = true
                } label: {
                    moduleLinkChip(title: "Optimizer Settings", icon: "gearshape.fill", color: GamingTheme.neonCyan)
                }
                .buttonStyle(.plain)
            }
        }
        .gamingCard(glowColor: GamingTheme.cardBorder, cornerRadius: 18, padding: 14)
    }

    private func moduleLinkChip(title: String, icon: String, color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption.bold())
                .foregroundStyle(color)
            Text(title)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background(GamingTheme.cardBackgroundAlt)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - 8. Transparent Scope Disclaimer

    private var honestyDisclosureCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Phạm vi kỹ thuật trên iOS", systemImage: "info.circle.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(GamingTheme.neonCyan)
            Text("Module này chỉ tối ưu tốc độ khởi chạy, Smart Resume và giải phóng tài nguyên nội bộ của chính Booster Pro bằng API công khai của Apple. Booster Pro không ép ứng dụng bên thứ ba mở nhanh hơn và không tự động đóng tiến trình ứng dụng khác.")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.65))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(GamingTheme.cardBackground.opacity(0.8))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }
}
