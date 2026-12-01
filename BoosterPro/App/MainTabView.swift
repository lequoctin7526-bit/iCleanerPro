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
    /// Tracks which tabs have been visited so inactive tabs do not eagerly instantiate
    /// heavy ViewModels or start timers during first app launch, while visited tabs preserve state.
    @State private var activatedTabs: Set<Tab>

    init() {
        let launchService = AppLaunchOptimizerService.shared
        let settings = launchService.loadSettings()
        let initial: Tab
        if settings.enableSmartResume,
           let restored = Tab(rawValue: launchService.loadRestorableState().selectedTabRawValue) {
            initial = restored
        } else {
            initial = .dashboard
        }
        _selectedTab = State(initialValue: initial)
        _activatedTabs = State(initialValue: [initial])
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            DashboardView(selectedTab: $selectedTab)
                .tabItem {
                    Label("Tổng quan", systemImage: "gauge.with.dots.needle.67percent")
                }
                .tag(Tab.dashboard)

            Group {
                if activatedTabs.contains(.gameBooster) {
                    GameBoosterDashboardView()
                } else {
                    Color.clear
                }
            }
            .tabItem {
                Label("Game Booster", systemImage: "gamecontroller.fill")
            }
            .tag(Tab.gameBooster)

            Group {
                if activatedTabs.contains(.junk) {
                    JunkCleanerView()
                } else {
                    Color.clear
                }
            }
            .tabItem {
                Label("Dọn rác", systemImage: "trash.slash")
            }
            .tag(Tab.junk)

            Group {
                if activatedTabs.contains(.ram) {
                    RAMCleanerView()
                } else {
                    Color.clear
                }
            }
            .tabItem {
                Label("RAM", systemImage: "memorychip")
            }
            .tag(Tab.ram)

            Group {
                if activatedTabs.contains(.storage) {
                    StorageManagerView()
                } else {
                    Color.clear
                }
            }
            .tabItem {
                Label("Dung lượng", systemImage: "externaldrive")
            }
            .tag(Tab.storage)
        }
        .tint(AppTheme.primaryAccent)
        .onChange(of: selectedTab) { newTab in
            if !activatedTabs.contains(newTab) {
                activatedTabs.insert(newTab)
            }
            AppLaunchOptimizerService.shared.updateSelectedTab(newTab.rawValue, screenTitle: newTab.screenTitle)
        }
    }
}
