import Foundation
import SwiftUI
import WebKit

enum CacheFilterOption: String, CaseIterable, Identifiable {
    case all = "Tất cả"
    case safe = "An toàn"
    case sensitive = "Cần lưu ý"
    case protected = "Bảo vệ"

    var id: String { rawValue }
}

@MainActor
final class CacheCleanerViewModel: ObservableObject {
    @Published var partitions: [CachePartitionItem] = []
    @Published var webViewRecords: [WebViewWebsiteDataRecordItem] = []
    @Published var cacheHistory: [CacheHistoryRecord] = []

    @Published var phase: ScanPhase = .idle
    @Published var isScanning: Bool = false
    @Published var isCleaning: Bool = false
    @Published var scanProgress: Double = 0.0

    @Published var lastResult: CacheCleanupResult?
    @Published var showConfirmDialog: Bool = false
    @Published var showSensitiveConfirmDialog: Bool = false
    @Published var showOtherAppsGuideSheet: Bool = false
    @Published var showWebViewSheet: Bool = false
    @Published var showHistorySheet: Bool = false
    @Published var selectedFilter: CacheFilterOption = .all

    private let cacheService = CacheCleanerService()
    private var scanTask: Task<Void, Never>?
    private var scanGeneration: UInt64 = 0

    init() {
        self.cacheHistory = cacheService.loadHistory()
    }

    // MARK: - Filtered Lists
    var filteredPartitions: [CachePartitionItem] {
        switch selectedFilter {
        case .all:
            return partitions
        case .safe:
            return partitions.filter { $0.isDeletable && $0.isSafeToClean }
        case .sensitive:
            return partitions.filter { $0.isDeletable && !$0.isSafeToClean }
        case .protected:
            return partitions.filter { !$0.isDeletable }
        }
    }

    var deletablePartitions: [CachePartitionItem] {
        partitions.filter(\.isDeletable)
    }

    var safePartitions: [CachePartitionItem] {
        partitions.filter { $0.isDeletable && $0.isSafeToClean }
    }

    var sensitivePartitions: [CachePartitionItem] {
        partitions.filter { $0.isDeletable && !$0.isSafeToClean }
    }

    var protectedPartitions: [CachePartitionItem] {
        partitions.filter { !$0.isDeletable }
    }

    // MARK: - Metrics
    var totalCleanableBytes: Int64 {
        deletablePartitions.reduce(0) { $0 + $1.sizeBytes }
    }

    var selectedCleanableBytes: Int64 {
        deletablePartitions.filter(\.isSelected).reduce(0) { $0 + $1.sizeBytes }
    }

    var safeCleanableBytes: Int64 {
        safePartitions.reduce(0) { $0 + $1.sizeBytes }
    }

    var totalProtectedBytes: Int64 {
        protectedPartitions.reduce(0) { $0 + $1.sizeBytes }
    }

    var totalFileCount: Int {
        deletablePartitions.reduce(0) { $0 + $1.fileCount }
    }

    var hasSensitiveSelection: Bool {
        deletablePartitions.contains { $0.isSelected && $0.requiresExplicitConfirmation }
    }

    // MARK: - Actions: Scanning
    func scanCaches(force: Bool = false) {
        if isScanning && !force { return }
        scanTask?.cancel()
        scanGeneration &+= 1
        let expectedGen = scanGeneration

        isScanning = true
        phase = .scanningCache
        scanProgress = 0.2

        scanTask = Task { [weak self] in
            guard let self else { return }
            let scanned = await self.cacheService.auditCachePartitionsAsync(force: force)
            guard !Task.isCancelled, self.scanGeneration == expectedGen else { return }

            self.partitions = scanned
            self.scanProgress = 0.75

            let records = await self.cacheService.fetchWebViewRecords()
            guard !Task.isCancelled, self.scanGeneration == expectedGen else { return }

            self.webViewRecords = records
            self.cacheHistory = self.cacheService.loadHistory()
            self.scanProgress = 1.0
            self.phase = .completed
            self.isScanning = false
        }
    }

    func cancelActiveScan() {
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
    }

    func togglePartition(id: UUID) {
        guard let idx = partitions.firstIndex(where: { $0.id == id }),
              partitions[idx].isDeletable else {
            return
        }
        partitions[idx].isSelected.toggle()
    }

    func selectAllSafe() {
        for idx in 0..<partitions.count {
            if partitions[idx].isDeletable {
                partitions[idx].isSelected = partitions[idx].isSafeToClean
            }
        }
    }

    func deselectAll() {
        for idx in 0..<partitions.count {
            if partitions[idx].isDeletable {
                partitions[idx].isSelected = false
            }
        }
    }

    // MARK: - Actions: Cleanup
    func cleanSelectedCaches() async {
        guard selectedCleanableBytes > 0, !isCleaning else { return }
        isCleaning = true
        phase = .cleaning

        let result = await cacheService.cleanSelectedCaches(partitions)
        self.lastResult = result

        // Refresh state off MainActor with forced post-cleanup verification
        self.partitions = await cacheService.auditCachePartitionsAsync(force: true)
        self.webViewRecords = await cacheService.fetchWebViewRecords()
        self.cacheHistory = cacheService.loadHistory()

        isCleaning = false
        phase = .cleaned
    }

    func cleanAllSafeCaches() async {
        guard !isCleaning else { return }
        isCleaning = true
        phase = .cleaning

        let result = await cacheService.cleanAllSafeCaches()
        self.lastResult = result

        self.partitions = await cacheService.auditCachePartitionsAsync(force: true)
        self.webViewRecords = await cacheService.fetchWebViewRecords()
        self.cacheHistory = cacheService.loadHistory()

        isCleaning = false
        phase = .cleaned
    }

    func cleanOldCaches() async {
        guard !isCleaning else { return }
        isCleaning = true
        phase = .cleaning

        let result = await cacheService.cleanOldCaches(olderThanDays: 3)
        self.lastResult = result

        self.partitions = await cacheService.auditCachePartitionsAsync(force: true)
        self.cacheHistory = cacheService.loadHistory()

        isCleaning = false
        phase = .cleaned
    }

    func cleanTemporaryFiles() async {
        guard !isCleaning else { return }
        isCleaning = true
        phase = .cleaning

        let result = await cacheService.cleanTemporaryFilesOnly()
        self.lastResult = result

        self.partitions = await cacheService.auditCachePartitionsAsync(force: true)
        self.cacheHistory = cacheService.loadHistory()

        isCleaning = false
        phase = .cleaned
    }

    func clearImageCache() async {
        guard !isCleaning else { return }
        isCleaning = true
        phase = .cleaning

        let result = await cacheService.clearImageCacheOnly()
        self.lastResult = result

        self.partitions = await cacheService.auditCachePartitionsAsync(force: true)
        self.cacheHistory = cacheService.loadHistory()

        isCleaning = false
        phase = .cleaned
    }

    func clearURLCache() async {
        guard !isCleaning else { return }
        isCleaning = true
        phase = .cleaning

        let result = await cacheService.clearURLCacheOnly()
        self.lastResult = result

        self.partitions = await cacheService.auditCachePartitionsAsync(force: true)
        self.cacheHistory = cacheService.loadHistory()

        isCleaning = false
        phase = .cleaned
    }

    func clearWebViewCache(includeCookies: Bool = false) async {
        guard !isCleaning else { return }
        isCleaning = true
        phase = .cleaning

        let result = await cacheService.clearWebViewCacheOnly(includeCookies: includeCookies)
        self.lastResult = result

        self.partitions = await cacheService.auditCachePartitionsAsync(force: true)
        self.webViewRecords = await cacheService.fetchWebViewRecords()
        self.cacheHistory = cacheService.loadHistory()

        isCleaning = false
        phase = .cleaned
    }

    // MARK: - Actions: WebView Records
    func toggleWebViewRecord(id: String) {
        guard let idx = webViewRecords.firstIndex(where: { $0.id == id }) else { return }
        webViewRecords[idx].isSelected.toggle()
    }

    func deleteSelectedWebViewRecords(types: Set<String>) async {
        let targets = webViewRecords.filter(\.isSelected)
        guard !targets.isEmpty else { return }

        await cacheService.removeWebViewData(for: targets, types: types)
        self.webViewRecords = await cacheService.fetchWebViewRecords()
        self.partitions = await cacheService.auditCachePartitionsAsync(force: true)
    }
}
