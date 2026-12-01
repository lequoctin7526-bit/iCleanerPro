import SwiftUI

/// User-controlled Quick App Launcher using valid URL Schemes or Universal Links via UIApplication.open.
/// Never auto-scans installed apps and never assumes an app is installed from its name alone.
struct QuickAppLauncherView: View {
    @ObservedObject var viewModel: AppLaunchExitViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var showAddAppSheet = false
    @State private var editMode: EditMode = .inactive

    var body: some View {
        NavigationStack {
            ZStack {
                GamingTheme.darkBackground.ignoresSafeArea()

                VStack(spacing: 0) {
                    if let feedback = viewModel.lastLaunchFeedback {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(GamingTheme.neonCyan)
                            Text(feedback)
                                .font(.caption2)
                                .foregroundStyle(.white)
                            Spacer()
                            Button {
                                viewModel.lastLaunchFeedback = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                        }
                        .padding(12)
                        .background(GamingTheme.cardBackground)
                        .overlay(
                            Rectangle()
                                .frame(height: 1)
                                .foregroundStyle(GamingTheme.neonCyan.opacity(0.25)),
                            alignment: .bottom
                        )
                    }

                    if viewModel.quickLaunchApps.isEmpty {
                        emptyStateView
                    } else {
                        List {
                            Section {
                                ForEach(viewModel.quickLaunchApps) { app in
                                    quickAppRow(app)
                                        .listRowBackground(GamingTheme.cardBackground)
                                        .listRowSeparatorTint(Color.white.opacity(0.08))
                                }
                                .onDelete(perform: viewModel.deleteQuickLaunchApps)
                                .onMove(perform: viewModel.moveQuickLaunchApps)
                            } header: {
                                Text("DANH SÁCH ỨNG DỤNG YÊU THÍCH (\(viewModel.quickLaunchApps.count))")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(GamingTheme.neonCyan)
                            } footer: {
                                Text("Chạm để gửi yêu cầu mở liên kết tới iOS qua UIApplication.open. Mở URL thành công đồng nghĩa iOS đã tiếp quản bàn giao, không đảm bảo ứng dụng đích đã tải xong giao diện.")
                                    .font(.caption2)
                                    .foregroundStyle(.white.opacity(0.55))
                            }
                        }
                        .scrollContentBackground(.hidden)
                        .environment(\.editMode, $editMode)
                    }
                }
            }
            .preferredColorScheme(.dark)
            .navigationTitle("Quick App Launcher")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Đóng") { dismiss() }
                        .foregroundStyle(GamingTheme.neonCyan)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        if !viewModel.quickLaunchApps.isEmpty {
                            Button(editMode == .active ? "Xong" : "Sắp xếp") {
                                editMode = (editMode == .active) ? .inactive : .active
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(GamingTheme.neonOrange)
                        }

                        Button {
                            showAddAppSheet = true
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                                .foregroundStyle(GamingTheme.neonGreen)
                        }
                        .accessibilityLabel("Thêm ứng dụng")
                    }
                }
            }
            .sheet(isPresented: $showAddAppSheet) {
                AddQuickLaunchAppSheet(viewModel: viewModel)
            }
        }
    }

    private var emptyStateView: some View {
        ScrollView {
            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(GamingTheme.neonCyan.opacity(0.14))
                        .frame(width: 84, height: 84)
                    Image(systemName: "square.grid.2x2.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(GamingTheme.neonCyan)
                }
                .padding(.top, 28)

                VStack(spacing: 6) {
                    Text("Chưa có ứng dụng nào trong danh sách")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                    Text("Thêm URL Scheme hoặc Universal Link do bạn chọn để mở nhanh bằng một chạm. Booster Pro không tự quét danh sách ứng dụng riêng tư trên thiết bị.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.68))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                }

                Button {
                    showAddAppSheet = true
                } label: {
                    Label("Thêm ứng dụng / liên kết mới", systemImage: "plus")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(GamingTheme.neonGradient)
                        .clipShape(Capsule())
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("GỢI Ý MẪU LIÊN KẾT PHỔ BIẾN (TÙY CHỌN THÊM)")
                        .font(.system(size: 10, weight: .heavy, design: .monospaced))
                        .foregroundStyle(GamingTheme.neonOrange)

                    ForEach(QuickAppLauncherService.optionalTemplates) { tpl in
                        HStack(spacing: 12) {
                            Image(systemName: tpl.icon)
                                .foregroundStyle(GamingTheme.colorForHex(tpl.hex))
                                .frame(width: 32, height: 32)
                                .background(GamingTheme.colorForHex(tpl.hex).opacity(0.16))
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(tpl.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                Text(tpl.url)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.55))
                            }

                            Spacer()

                            Button("Thêm") {
                                viewModel.addQuickLaunchApp(
                                    name: tpl.name,
                                    urlString: tpl.url,
                                    iconName: tpl.icon,
                                    accentHex: tpl.hex
                                )
                            }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(GamingTheme.neonGreen)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(GamingTheme.neonGreen.opacity(0.16))
                            .clipShape(Capsule())
                        }
                        .padding(10)
                        .background(GamingTheme.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .padding(.top, 8)
            }
            .padding(16)
        }
    }

    private func quickAppRow(_ item: QuickLaunchAppItem) -> some View {
        let tint = GamingTheme.colorForHex(item.accentHex)
        return HStack(spacing: 12) {
            Image(systemName: item.iconName)
                .font(.title3.bold())
                .foregroundStyle(tint)
                .frame(width: 42, height: 42)
                .background(tint.opacity(0.18))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)

                Text(item.urlString)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.58))
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(item.lastLaunchStatus.rawValue)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(statusColor(item.lastLaunchStatus))
                    if item.launchCount > 0 {
                        Text("• \(item.launchCount) lần mở")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }
            }

            Spacer()

            Button {
                Task { await viewModel.launchQuickApp(item) }
            } label: {
                Text("Mở")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(GamingTheme.neonGradient)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
    }

    private func statusColor(_ status: QuickLaunchStatus) -> Color {
        switch status {
        case .ready, .openedSystemHandoff:
            return GamingTheme.neonGreen
        case .undeclaredScheme, .unknown:
            return GamingTheme.neonOrange
        case .unsupportedScheme, .invalidURL, .openFailed:
            return GamingTheme.neonRed
        }
    }
}

/// Modal form for adding a user-provided URL Scheme or Universal Link with real-time validation.
private struct AddQuickLaunchAppSheet: View {
    @ObservedObject var viewModel: AppLaunchExitViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var urlString: String = ""
    @State private var selectedIcon: String = "app.fill"
    @State private var selectedHex: String = "#00D9F5"

    private let iconChoices = ["app.fill", "safari.fill", "map.fill", "play.rectangle.fill", "message.fill", "bag.fill", "gamecontroller.fill", "music.note"]
    private let colorChoices = ["#00D9F5", "#00F5A0", "#AE47FA", "#FF851F", "#FA2E9E", "#0088FF"]

    private var validation: QuickLaunchValidationResult {
        viewModel.validateQuickAppURL(urlString)
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && validation.isLaunchable
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Thông tin ứng dụng / liên kết") {
                    TextField("Tên hiển thị (vd: Apple Maps)", text: $name)
                    TextField("URL Scheme hoặc Universal Link (vd: https://maps.apple.com)", text: $urlString)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                }

                if !urlString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Section("Kiểm tra tính hợp lệ URL") {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: validation.isLaunchable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(validation.isLaunchable ? GamingTheme.neonGreen : GamingTheme.neonRed)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(validation.status.rawValue)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(validation.isLaunchable ? GamingTheme.neonGreen : GamingTheme.neonRed)
                                Text(validation.detailMessage)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Biểu tượng & màu neon") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 10) {
                        ForEach(iconChoices, id: \.self) { icon in
                            Button {
                                selectedIcon = icon
                            } label: {
                                Image(systemName: icon)
                                    .font(.title3)
                                    .foregroundStyle(selectedIcon == icon ? .black : GamingTheme.colorForHex(selectedHex))
                                    .frame(width: 44, height: 44)
                                    .background(selectedIcon == icon ? GamingTheme.colorForHex(selectedHex) : GamingTheme.cardBackgroundAlt)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack(spacing: 12) {
                        ForEach(colorChoices, id: \.self) { hex in
                            Circle()
                                .fill(GamingTheme.colorForHex(hex))
                                .frame(width: 28, height: 28)
                                .overlay(
                                    Circle()
                                        .stroke(Color.white, lineWidth: selectedHex == hex ? 2.5 : 0)
                                )
                                .onTapGesture {
                                    selectedHex = hex
                                }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .preferredColorScheme(.dark)
            .navigationTitle("Thêm phím tắt ứng dụng")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Lưu") {
                        viewModel.addQuickLaunchApp(
                            name: name,
                            urlString: urlString,
                            iconName: selectedIcon,
                            accentHex: selectedHex
                        )
                        dismiss()
                    }
                    .disabled(!canSave)
                    .fontWeight(.bold)
                }
            }
        }
    }
}
