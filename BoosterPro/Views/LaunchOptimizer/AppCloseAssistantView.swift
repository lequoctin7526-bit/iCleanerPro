import SwiftUI

/// Honest, educational iOS App Close Assistant with visual gesture illustrations.
/// Strictly complies with Apple guidelines: never offers a fake "Close All Apps" button
/// and never claims bulk force-quitting makes iPhone faster.
struct AppCloseAssistantView: View {
    enum DeviceGestureType: String, CaseIterable, Identifiable {
        case faceID = "iPhone có Face ID"
        case homeButton = "iPhone có nút Home"

        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedDevice: DeviceGestureType = .faceID
    @State private var showDetailedInstructions: Bool = false
    @State private var cardSwipeOffset: CGFloat = 0

    var body: some View {
        NavigationStack {
            ZStack {
                GamingTheme.darkBackground.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        devicePickerCard
                        visualGestureIllustrationCard
                        viewInstructionsButton
                        if showDetailedInstructions {
                            stepByStepInstructionsCard
                        }
                        backgroundVsForceQuitCard
                        whenToForceQuitCard
                    }
                    .padding(16)
                }
            }
            .preferredColorScheme(.dark)
            .navigationTitle("App Close Assistant")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") { dismiss() }
                        .foregroundStyle(GamingTheme.neonCyan)
                }
            }
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                    cardSwipeOffset = -32
                }
            }
        }
    }

    // MARK: - 1. Device Type Selector

    private var devicePickerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("CHỌN KIỂU THIẾT BỊ CỦA BẠN", systemImage: "iphone")
                .font(.system(size: 11, weight: .heavy, design: .monospaced))
                .foregroundStyle(GamingTheme.neonCyan)

            Picker("Loại iPhone", selection: $selectedDevice) {
                ForEach(DeviceGestureType.allCases) { type in
                    Text(type.rawValue).tag(type)
                }
            }
            .pickerStyle(.segmented)
        }
        .gamingCard(glowColor: GamingTheme.neonCyan.opacity(0.24), cornerRadius: 18, padding: 14)
    }

    // MARK: - 2. Visual Gesture Illustration

    private var visualGestureIllustrationCard: some View {
        VStack(spacing: 14) {
            Text(selectedDevice == .faceID ? "Minh họa mở App Switcher & vuốt đóng (Face ID)" : "Minh họa mở App Switcher & vuốt đóng (Nút Home)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)

            ZStack {
                // Stylized iPhone frame
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Color.black.opacity(0.75))
                    .frame(width: 170, height: 240)
                    .overlay(
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .stroke(GamingTheme.neonCyan.opacity(0.45), lineWidth: 2)
                    )

                // Background card inside App Switcher
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(GamingTheme.cardBackgroundAlt.opacity(0.7))
                    .frame(width: 90, height: 120)
                    .offset(x: -24, y: -6)

                // Active app card being swiped upward
                VStack(spacing: 6) {
                    Image(systemName: "app.badge.fill")
                        .font(.title2)
                        .foregroundStyle(GamingTheme.neonPink)
                    Text("Ứng dụng treo")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                    Image(systemName: "arrow.up")
                        .font(.caption.bold())
                        .foregroundStyle(GamingTheme.neonGreen)
                }
                .frame(width: 104, height: 136)
                .background(GamingTheme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(GamingTheme.neonPink.opacity(0.7), lineWidth: 1.5)
                )
                .offset(y: cardSwipeOffset)

                // Bottom indicator: Face ID Home Bar OR Home Button
                VStack {
                    Spacer()
                    if selectedDevice == .faceID {
                        VStack(spacing: 3) {
                            Image(systemName: "chevron.up")
                                .font(.caption2.bold())
                                .foregroundStyle(GamingTheme.neonCyan)
                            Capsule()
                                .fill(Color.white.opacity(0.85))
                                .frame(width: 68, height: 4)
                        }
                        .padding(.bottom, 10)
                    } else {
                        ZStack {
                            Circle()
                                .stroke(GamingTheme.neonCyan, lineWidth: 2)
                                .frame(width: 28, height: 28)
                            Text("2x")
                                .font(.system(size: 10, weight: .black, design: .monospaced))
                                .foregroundStyle(GamingTheme.neonCyan)
                        }
                        .padding(.bottom, 8)
                    }
                }
                .frame(height: 240)
            }

            Text(
                selectedDevice == .faceID
                    ? "Vuốt từ cạnh dưới lên giữa màn hình và dừng nhẹ 1 giây để mở App Switcher, sau đó vuốt thẻ ứng dụng lên trên."
                    : "Nhấn đúp (2 lần nhanh) vào nút Home để mở App Switcher, sau đó vuốt thẻ ứng dụng lên trên để đóng."
            )
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.75))
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .liquidGlassCard(glowColor: GamingTheme.neonPink.opacity(0.28), cornerRadius: 20, padding: 16)
    }

    // MARK: - 3. View Instructions Button (Explicitly Requested)

    private var viewInstructionsButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                showDetailedInstructions.toggle()
            }
        } label: {
            HStack {
                Image(systemName: showDetailedInstructions ? "book.closed.fill" : "list.bullet.rectangle.portrait.fill")
                Text(showDetailedInstructions ? "Hide Instructions" : "View Instructions")
                    .font(.subheadline.weight(.bold))
                Spacer()
                Image(systemName: showDetailedInstructions ? "chevron.up" : "chevron.down")
            }
            .foregroundStyle(.black)
            .padding(14)
            .background(GamingTheme.neonGradient)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var stepByStepInstructionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("HƯỚNG DẪN CHI TIẾT TỪNG BƯỚC")
                .font(.system(size: 11, weight: .heavy, design: .monospaced))
                .foregroundStyle(GamingTheme.neonGreen)

            if selectedDevice == .faceID {
                instructionStep(number: "1", title: "Mở Trình chuyển đổi ứng dụng (App Switcher)", detail: "Đặt ngón tay ở thanh ngang cạnh dưới cùng màn hình, vuốt lên giữa màn hình rồi giữ nhẹ khoảng 0.5–1 giây đến khi các thẻ ứng dụng xuất hiện.")
                instructionStep(number: "2", title: "Tìm ứng dụng không phản hồi", detail: "Vuốt sang trái hoặc sang phải để tìm đúng thẻ ứng dụng đang bị treo hoặc đứng hình.")
                instructionStep(number: "3", title: "Vuốt lên để đóng ứng dụng", detail: "Vuốt thẳng thẻ ứng dụng đó lên phía trên đỉnh màn hình để kết thúc tiến trình.")
            } else {
                instructionStep(number: "1", title: "Nhấn đúp nút Home", detail: "Nhấn nhanh 2 lần liên tiếp vào nút Home vật lý/cảm ứng ở cạnh dưới iPhone để mở App Switcher.")
                instructionStep(number: "2", title: "Chọn ứng dụng cần đóng", detail: "Vuốt ngang để định vị đúng ứng dụng đang bị treo hoặc gặp lỗi hiển thị.")
                instructionStep(number: "3", title: "Vuốt thẻ ứng dụng lên trên", detail: "Đẩy thẻ ứng dụng lên cạnh trên màn hình để đóng hoàn toàn.")
            }
        }
        .gamingCard(glowColor: GamingTheme.neonGreen.opacity(0.26), cornerRadius: 18, padding: 14)
    }

    private func instructionStep(number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.system(size: 12, weight: .black, design: .monospaced))
                .foregroundStyle(.black)
                .frame(width: 24, height: 24)
                .background(GamingTheme.neonGreen)
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.72))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - 4. Background vs Force Quit Comparison

    private var backgroundVsForceQuitCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("PHÂN BIỆT BACKGROUND & FORCE QUIT", systemImage: "arrow.left.arrow.right.circle.fill")
                .font(.system(size: 11, weight: .heavy, design: .monospaced))
                .foregroundStyle(GamingTheme.neonPurple)

            VStack(alignment: .leading, spacing: 8) {
                comparisonBox(
                    title: "Đưa xuống nền (Background / Suspended)",
                    accent: GamingTheme.neonGreen,
                    points: [
                        "iOS tự động đóng băng tiến trình ở trạng thái nghỉ (Suspended), gần như không tiêu thụ CPU.",
                        "Giúp mở lại ứng dụng tức thì (Resume) mà không phải tải lại toàn bộ từ đầu.",
                        "iOS tự thu hồi RAM khi ứng dụng khác cần thêm bộ nhớ."
                    ]
                )

                comparisonBox(
                    title: "Đóng cưỡng bức (Force Quit)",
                    accent: GamingTheme.neonOrange,
                    points: [
                        "Chấm dứt hoàn toàn tiến trình ứng dụng khỏi bộ nhớ.",
                        "Lần mở kế tiếp buộc phải chạy Cold Launch, tốn nhiều CPU và pin hơn.",
                        "Vuốt đóng hàng loạt KHÔNG làm iPhone nhanh hơn theo khuyến nghị chính thức của Apple."
                    ]
                )
            }
        }
        .gamingCard(glowColor: GamingTheme.neonPurple.opacity(0.24), cornerRadius: 18, padding: 14)
    }

    private func comparisonBox(title: String, accent: Color, points: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(accent)
            ForEach(points, id: \.self) { point in
                HStack(alignment: .top, spacing: 6) {
                    Text("•")
                        .foregroundStyle(accent)
                    Text(point)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.78))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GamingTheme.cardBackgroundAlt)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - 5. When to Force Quit

    private var whenToForceQuitCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Khi nào bạn nên đóng ứng dụng?", systemImage: "exclamationmark.shield.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(GamingTheme.neonCyan)

            Text("Theo hướng dẫn của Apple, bạn chỉ nên vuốt đóng thủ công khi ứng dụng bị treo, không phản hồi cảm ứng, kẹt màn hình tải hoặc gặp lỗi âm thanh/camera bất thường. Booster Pro không cung cấp nút 'Close All Apps' giả vì iOS không cho phép ứng dụng bên thứ ba đóng tiến trình của ứng dụng khác.")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.72))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(GamingTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(GamingTheme.neonCyan.opacity(0.2), lineWidth: 1)
        )
    }
}
