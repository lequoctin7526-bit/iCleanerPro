import SwiftUI

struct MainTabView: View {
    enum Tab: String, Hashable {
        case dashboard
        case gameBooster
        case junk
        case ram
        case storage

        var screenTitle: String {
            switch self {
            case .dashboard: return "Tổng quan"
            case .gameBooster: return "Game Booster"
            case .junk: return "Dọn rác"
            case .ram: return "RAM"
            case .storage: return "Dung lượng"
            }
        }
    }

    @State private var selectedTab: Tab

    init() {
        let launchService = AppLaunchOptimizerService.shared
        let settings = launchService.loadSettings()
        if settings.enableSmartResume,
           let restored = Tab(rawValue: launchService.loadRestorableState().selectedTabRawValue) {
            _selectedTab = State(initialValue: restored)
        } else {
            _selectedTab = State(initialValue: .dashboard)
        }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            DashboardView(selectedTab: $selectedTab)
                .tabItem {
                    Label("Tổng quan", systemImage: "gauge.with.dots.needle.67percent")
                }
                .tag(Tab.dashboard)

            GameBoosterDashboardView()
                .tabItem {
                    Label("Game Booster", systemImage: "gamecontroller.fill")
                }
                .tag(Tab.gameBooster)

            JunkCleanerView()
                .tabItem {
                    Label("Dọn rác", systemImage: "trash.slash")
                }
                .tag(Tab.junk)

            RAMCleanerView()
                .tabItem {
                    Label("RAM", systemImage: "memorychip")
                }
                .tag(Tab.ram)

            StorageManagerView()
                .tabItem {
                    Label("Dung lượng", systemImage: "externaldrive")
                }
                .tag(Tab.storage)
        }
        .tint(AppTheme.primaryAccent)
        .onChange(of: selectedTab) { newTab in
            AppLaunchOptimizerService.shared.updateSelectedTab(newTab.rawValue, screenTitle: newTab.screenTitle)
        }
    }
}
