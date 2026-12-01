import SwiftUI

/// Real persisted settings controlling Launch Optimization, Smart Resume, Background Cleanup,
/// Image Cache limits, Lazy Loading, Performance Monitoring, User Data Protection, and Reduced Animations.
struct AppLifecycleSettingsView: View {
    @ObservedObject var viewModel: AppLaunchExitViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var draft: AppLifecycleSettings = .default

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Enable Launch Optimization", isOn: $draft.enableLaunchOptimization)
                    Toggle("Enable Smart Resume", isOn: $draft.enableSmartResume)
                    Toggle("Enable Lazy Loading", isOn: $draft.enableLazyLoading)
                    Toggle("Enable Image Cache Optimization", isOn: $draft.enableImageCacheOptimization)
                } header: {
                    Text("Khởi chạy & Quay lại (Launch & Resume)")
                } footer: {
                    Text("Giảm tải công việc đồng bộ trên Main Thread, giới hạn vùng đệm hình ảnh nội bộ (24 MB) và tái sử dụng dữ liệu Dashboard còn hạn khi quay lại ứng dụng.")
                }

                Section {
                    Toggle("Enable Background Cleanup", isOn: $draft.enableBackgroundCleanup)
                    Toggle("Clear Temporary Cache on Background", isOn: $draft.clearTemporaryCacheOnBackground)
                        .disabled(!draft.enableBackgroundCleanup)
                    Toggle("Preserve User Data", isOn: $draft.preserveUserData)
                } header: {
                    Text("Thoát ứng dụng & Trạng thái nền (Exit & Background)")
                } footer: {
                    Text("Booster Pro luôn bảo toàn dữ liệu người dùng, Documents và cài đặt ngay khi chuyển xuống nền. Tùy chọn 'Clear Temporary Cache on Background' mặc định TẮT và chỉ dọn tệp tạm trong tmp/ nếu bạn chủ động bật.")
                }

                Section {
                    Toggle("Enable Performance Monitoring", isOn: $draft.enablePerformanceMonitoring)
                    Toggle("Reduce Animations", isOn: $draft.reduceAnimations)
                } header: {
                    Text("Giám sát hiệu năng & Giao diện")
                } footer: {
                    Text("Sử dụng os_signpost và MetricKit để đo lường hiệu năng thực tế hoàn toàn trên thiết bị. Bật 'Reduce Animations' giúp hạn chế chuyển động nền và giảm tải GPU.")
                }

                Section {
                    Button(role: .destructive) {
                        draft = .default
                        viewModel.resetSettingsToDefaults()
                    } label: {
                        Label("Khôi phục thiết lập mặc định", systemImage: "arrow.counterclockwise")
                    }
                }
            }
            .preferredColorScheme(.dark)
            .navigationTitle("Lifecycle Optimizer Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Lưu") {
                        viewModel.updateSettings(draft)
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .foregroundStyle(GamingTheme.neonGreen)
                }
            }
            .onAppear {
                draft = viewModel.settings
            }
        }
    }
}
