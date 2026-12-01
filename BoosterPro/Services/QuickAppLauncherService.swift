import Foundation
import UIKit

/// Manages user-configured Quick App Launcher shortcuts strictly using official Apple URL APIs (`UIApplication.open`).
/// Never scans installed apps, never collects private app inventories, and never assumes an app is installed by name.
final class QuickAppLauncherService: @unchecked Sendable {
    static let shared = QuickAppLauncherService()

    private let storageKey = "boosterpro_quick_app_launcher_v1"

    /// Unsafe schemes strictly rejected to protect users.
    private let forbiddenSchemes: Set<String> = [
        "javascript", "data", "file", "vbscript", "about", "blob"
    ]

    private init() {}

    // MARK: - 1. Declared Schemes Inspection (Info.plist)

    /// Reads schemes officially declared under `LSApplicationQueriesSchemes` in Info.plist.
    func declaredQuerySchemes() -> Set<String> {
        guard let schemes = Bundle.main.object(forInfoDictionaryKey: "LSApplicationQueriesSchemes") as? [String] else {
            return []
        }
        return Set(schemes.map { $0.lowercased() })
    }

    // MARK: - 2. URL & Scheme Validation

    func validateURLString(_ raw: String, declaredSchemes: Set<String>? = nil) -> QuickLaunchValidationResult {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .invalidURL(reason: "URL không được để trống.")
        }

        guard !trimmed.contains(" ") else {
            return .invalidURL(reason: "URL không được chứa khoảng trắng.")
        }

        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              !scheme.isEmpty else {
            return .invalidURL(reason: "Định dạng URL không hợp lệ. Ví dụ: https://maps.apple.com hoặc itms-apps://")
        }

        if forbiddenSchemes.contains(scheme) {
            return .unsupportedOrUnsafeScheme(scheme: scheme)
        }

        // Standard Universal Links (https / http)
        if scheme == "https" || scheme == "http" {
            guard let host = url.host, !host.isEmpty, host.contains(".") else {
                return .invalidURL(reason: "Universal Link cần tên miền đầy đủ (ví dụ: https://apple.com).")
            }
            return .validUniversalLink(url)
        }

        // Reject private/undocumented Apple prefs schemes
        if scheme == "prefs" || scheme == "app-prefs" {
            return .unsupportedOrUnsafeScheme(scheme: scheme)
        }

        // Custom URL Scheme validation
        let allowed = declaredSchemes ?? declaredQuerySchemes()
        if allowed.contains(scheme) {
            return .validDeclaredScheme(url)
        }

        // Valid custom URL scheme syntax, though not pre-declared in LSApplicationQueriesSchemes
        // Must contain "://" or valid scheme body
        if trimmed.contains("://") || !url.absoluteString.hasSuffix(":") {
            return .undeclaredCustomScheme(url, scheme: scheme)
        }

        return .invalidURL(reason: "URL Scheme chưa đúng định dạng (ví dụ: tenapp://).")
    }

    /// Checks whether iOS reports that a declared URL scheme or universal link can be handled.
    /// Does not claim installation for undeclared schemes.
    @MainActor
    func canOpenDeclaredURL(_ raw: String) -> QuickLaunchStatus {
        let validation = validateURLString(raw)
        switch validation {
        case .validUniversalLink(let url):
            return UIApplication.shared.canOpenURL(url) ? .ready : .openFailed
        case .validDeclaredScheme(let url):
            return UIApplication.shared.canOpenURL(url) ? .ready : .unsupportedScheme
        case .undeclaredCustomScheme:
            return .undeclaredScheme
        case .unsupportedOrUnsafeScheme:
            return .unsupportedScheme
        case .invalidURL:
            return .invalidURL
        }
    }

    // MARK: - 3. Safe One-Tap Launch

    /// Requests iOS to open the user-provided URL via `UIApplication.shared.open`.
    /// Returning `.openedSystemHandoff` means iOS accepted the handoff, not that the target app finished rendering.
    @MainActor
    func launchApp(_ item: QuickLaunchAppItem) async -> (status: QuickLaunchStatus, message: String) {
        let validation = validateURLString(item.urlString)

        switch validation {
        case .invalidURL(let reason):
            updateLaunchStatus(for: item.id, status: .invalidURL, incrementCount: false)
            return (.invalidURL, reason)

        case .unsupportedOrUnsafeScheme(let scheme):
            updateLaunchStatus(for: item.id, status: .unsupportedScheme, incrementCount: false)
            return (.unsupportedScheme, "Scheme '\(scheme)' không được hỗ trợ hoặc không an toàn trên iOS.")

        case .validUniversalLink(let url), .validDeclaredScheme(let url), .undeclaredCustomScheme(let url, _):
            let opened: Bool = await withCheckedContinuation { continuation in
                UIApplication.shared.open(url, options: [:]) { success in
                    continuation.resume(returning: success)
                }
            }

            if opened {
                updateLaunchStatus(for: item.id, status: .openedSystemHandoff, incrementCount: true)
                return (
                    .openedSystemHandoff,
                    "Đã bàn giao liên kết cho iOS mở '\(item.name)'. Hệ điều hành sẽ tiếp quản hiển thị ứng dụng."
                )
            } else {
                let failStatus: QuickLaunchStatus = item.isUniversalLink ? .openFailed : .unsupportedScheme
                updateLaunchStatus(for: item.id, status: failStatus, incrementCount: false)
                return (
                    failStatus,
                    "iOS không thể mở '\(item.urlString)'. Ứng dụng có thể chưa được cài đặt hoặc không hỗ trợ liên kết này."
                )
            }
        }
    }

    // MARK: - 4. Persistence & Ordering

    func loadApps() -> [QuickLaunchAppItem] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([QuickLaunchAppItem].self, from: data) else {
            return []
        }
        return decoded.sorted { $0.sortOrder < $1.sortOrder }
    }

    func saveApps(_ apps: [QuickLaunchAppItem]) {
        var reindexed = apps
        for idx in reindexed.indices {
            reindexed[idx].sortOrder = idx
        }
        if let encoded = try? JSONEncoder().encode(reindexed) {
            UserDefaults.standard.set(encoded, forKey: storageKey)
        }
    }

    @discardableResult
    func addApp(
        name: String,
        urlString: String,
        iconName: String = "app.fill",
        accentHex: String = "#00D9F5"
    ) -> QuickLaunchAppItem {
        var current = loadApps()
        let validation = validateURLString(urlString)
        let newItem = QuickLaunchAppItem(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            urlString: urlString.trimmingCharacters(in: .whitespacesAndNewlines),
            iconName: iconName,
            accentHex: accentHex,
            sortOrder: current.count,
            lastLaunchStatus: validation.status
        )
        current.append(newItem)
        saveApps(current)
        return newItem
    }

    func removeApps(at offsets: IndexSet) {
        var current = loadApps()
        for index in offsets.sorted(by: >) where current.indices.contains(index) {
            current.remove(at: index)
        }
        saveApps(current)
    }

    func removeApp(id: UUID) {
        var current = loadApps()
        current.removeAll { $0.id == id }
        saveApps(current)
    }

    func moveApps(from source: IndexSet, to destination: Int) {
        var current = loadApps()
        let movingItems = source.sorted().compactMap { current.indices.contains($0) ? current[$0] : nil }
        for index in source.sorted(by: >) where current.indices.contains(index) {
            current.remove(at: index)
        }
        let adjustedDestination = destination - source.filter { $0 < destination }.count
        let clampedDestination = max(0, min(current.count, adjustedDestination))
        current.insert(contentsOf: movingItems, at: clampedDestination)
        saveApps(current)
    }

    private func updateLaunchStatus(for id: UUID, status: QuickLaunchStatus, incrementCount: Bool) {
        var current = loadApps()
        if let idx = current.firstIndex(where: { $0.id == id }) {
            current[idx].lastLaunchStatus = status
            if incrementCount {
                current[idx].launchCount += 1
                current[idx].lastLaunchedDate = Date()
            }
            saveApps(current)
        }
    }

    // MARK: - 5. Optional User-Selected Starter Templates (Never Auto-Assumed Installed)

    struct StarterTemplate: Identifiable, Sendable {
        let id: String
        let name: String
        let url: String
        let icon: String
        let hex: String

        init(name: String, url: String, icon: String, hex: String) {
            self.id = url
            self.name = name
            self.url = url
            self.icon = icon
            self.hex = hex
        }
    }

    /// Curated Universal Link & declared scheme templates users can opt in to add manually.
    static let optionalTemplates: [StarterTemplate] = [
        StarterTemplate(name: "App Store", url: "itms-apps://apps.apple.com", icon: "bag.fill", hex: "#0088FF"),
        StarterTemplate(name: "Apple Maps", url: "https://maps.apple.com", icon: "map.fill", hex: "#00F5A0"),
        StarterTemplate(name: "Facebook", url: "fb://", icon: "person.2.fill", hex: "#1877F2"),
        StarterTemplate(name: "YouTube (Web/App)", url: "https://youtube.com", icon: "play.rectangle.fill", hex: "#FF2D55"),
        StarterTemplate(name: "Safari / Apple", url: "https://www.apple.com", icon: "safari.fill", hex: "#00D9F5")
    ]
}
