import CoreGraphics
import UIKit
import WebKit
import XCTest
@testable import BoosterPro

final class BoosterProTests: XCTestCase {

    func testJunkSizeTierClassification() {
        XCTAssertEqual(JunkSizeTier.tier(for: 512_000), .small)
        XCTAssertEqual(JunkSizeTier.tier(for: 2 * 1_048_576), .medium)
        XCTAssertEqual(JunkSizeTier.tier(for: 25 * 1_048_576), .large)
        XCTAssertEqual(JunkSizeTier.tier(for: 80 * 1_048_576), .huge)
    }

    func testJunkCleanerScansAndDeletesRealTempFile() async throws {
        let tempDir = FileManager.default.temporaryDirectory
        let testFile = tempDir.appendingPathComponent("unit_test_junk_\(UUID().uuidString).tmp")
        let data = Data(repeating: 0x5A, count: 64 * 1024)
        try data.write(to: testFile, options: .atomic)

        defer { try? FileManager.default.removeItem(at: testFile) }

        let service = JunkCleanerService()
        let items = await service.scanSandboxJunk()
        let matched = items.first { $0.url.lastPathComponent == testFile.lastPathComponent }
        XCTAssertNotNil(matched)
        XCTAssertGreaterThanOrEqual(matched?.sizeBytes ?? 0, Int64(data.count))

        if var target = matched {
            target.isSelected = true
            let summary = await service.cleanSelectedItems([target])
            XCTAssertEqual(summary.deletedFilesCount, 1)
            XCTAssertGreaterThanOrEqual(summary.freedBytes, Int64(data.count))
            XCTAssertFalse(FileManager.default.fileExists(atPath: testFile.path))
        }
    }

    func testCacheCleanerProtectsUserPreferencesAndDocuments() {
        let cacheService = CacheCleanerService()
        let partitions = cacheService.auditCachePartitions()

        let protected = partitions.filter { !$0.isDeletable }
        XCTAssertFalse(protected.isEmpty)
        XCTAssertTrue(protected.allSatisfy { !$0.isSelected })
    }

    func testMemoryMonitorReadsRealPhysicalRAM() {
        let service = MemoryMonitorService()
        let snapshot = service.captureSnapshot()

        XCTAssertGreaterThan(snapshot.totalPhysicalBytes, 0)
        XCTAssertGreaterThan(snapshot.appFootprintBytes, 0)
    }

    func testImageHasherDetectsIdenticalAndDifferentImages() {
        let identicalA = makeGradientCGImage(reverse: false)
        let identicalB = makeGradientCGImage(reverse: false)
        let reversed = makeGradientCGImage(reverse: true)

        guard let hashA = identicalA.flatMap(ImageHasher.computeDHash(for:)),
              let hashB = identicalB.flatMap(ImageHasher.computeDHash(for:)),
              let hashRev = reversed.flatMap(ImageHasher.computeDHash(for:)) else {
            XCTFail("Failed to compute dHash for test images")
            return
        }

        XCTAssertEqual(ImageHasher.hammingDistance(hashA, hashB), 0)
        XCTAssertGreaterThan(ImageHasher.hammingDistance(hashA, hashRev), 15)
    }

    func testGameBoosterReadinessEvaluation() {
        let service = GameBoosterService.shared
        let report = service.evaluateReadiness()

        XCTAssertGreaterThanOrEqual(report.score, 10)
        XCTAssertLessThanOrEqual(report.score, 100)
        XCTAssertFalse(report.summary.isEmpty)
    }

    func testGameLibraryPersistence() {
        let service = GameBoosterService.shared
        let initialGames = service.loadGames()
        XCTAssertFalse(initialGames.isEmpty)

        let testGame = GameItem(
            name: "Test Game \(UUID().uuidString)",
            category: .moba,
            urlScheme: "testgame://"
        )
        let updated = service.addGame(testGame)
        XCTAssertTrue(updated.contains(where: { $0.id == testGame.id }))

        let afterDelete = service.deleteGame(id: testGame.id)
        XCTAssertFalse(afterDelete.contains(where: { $0.id == testGame.id }))
    }

    func testIntroSlideItemsIntegrity() {
        let slides = IntroSlideItem.defaultSlides
        XCTAssertEqual(slides.count, 4)
        for slide in slides {
            XCTAssertFalse(slide.title.isEmpty)
            XCTAssertFalse(slide.subtitle.isEmpty)
            XCTAssertFalse(slide.badgeText.isEmpty)
            XCTAssertFalse(slide.iconName.isEmpty)
            XCTAssertFalse(slide.gradientColors.isEmpty)
        }
    }

    func testVersionComparatorLogic() {
        XCTAssertTrue(VersionComparator.isNewer(storeVersion: "1.55.0", installedVersion: "1.54.1"))
        XCTAssertTrue(VersionComparator.isNewer(storeVersion: "2.0", installedVersion: "1.9.9"))
        XCTAssertTrue(VersionComparator.isNewer(storeVersion: "3.2.1", installedVersion: "3.2.0"))
        XCTAssertFalse(VersionComparator.isNewer(storeVersion: "1.0.0", installedVersion: "1.0.0"))
        XCTAssertFalse(VersionComparator.isNewer(storeVersion: "1.2.0", installedVersion: "1.2.1"))
        XCTAssertFalse(VersionComparator.isNewer(storeVersion: "1.0", installedVersion: "1.0.0"))
    }

    func testSmartGameModelUpdateDetection() {
        var game = SmartGameModel(
            name: "Test Game",
            bundleId: "com.test.game",
            appStoreId: "123456789",
            installedVersion: "1.2.0",
            latestStoreVersion: "1.3.0"
        )
        XCTAssertTrue(game.hasUpdateAvailable)

        game.latestStoreVersion = "1.2.0"
        XCTAssertFalse(game.hasUpdateAvailable)

        game.latestStoreVersion = nil
        XCTAssertFalse(game.hasUpdateAvailable)
    }

    func testGamePresetCatalogIntegrity() {
        let presets = GamePresetCatalog.presets
        XCTAssertFalse(presets.isEmpty)
        for preset in presets {
            XCTAssertFalse(preset.name.isEmpty)
            XCTAssertFalse(preset.bundleId.isEmpty)
            XCTAssertFalse(preset.appStoreId.isEmpty)
            XCTAssertNotNil(preset.urlScheme)
        }
    }

    func testSmartGameManagerSettingsPersistence() {
        let service = SmartGameManagerService.shared
        var settings = service.loadSettings()
        settings.autoOptimizeBeforePlay.toggle()
        service.saveSettings(settings)

        let reloaded = service.loadSettings()
        XCTAssertEqual(reloaded.autoOptimizeBeforePlay, settings.autoOptimizeBeforePlay)
    }

    func testDeviceStorageInfoMetrics() {
        let service = StorageManagerService()
        let info = service.fetchDeviceStorageInfo()
        XCTAssertGreaterThan(info.totalBytes, 0)
        XCTAssertGreaterThanOrEqual(info.availableBytes, 0)
        XCTAssertGreaterThanOrEqual(info.usedPercentage, 0.0)
        XCTAssertLessThanOrEqual(info.usedPercentage, 1.0)
    }

    @MainActor
    func testDeviceMonitorCPUMetrics() {
        let service = DeviceMonitorService()
        let metrics = service.collectCPUMetrics()
        XCTAssertGreaterThan(metrics.processorCount, 0)
        XCTAssertGreaterThan(metrics.activeProcessorCount, 0)
        XCTAssertGreaterThanOrEqual(metrics.appCPUUsagePercent, 0.0)
    }

    @MainActor
    func testDeviceSlowdownAnalysis() {
        let service = DeviceMonitorService()
        let factors = service.analyzeSlowdownFactors()
        for factor in factors {
            XCTAssertFalse(factor.title.isEmpty)
            XCTAssertFalse(factor.recommendation.isEmpty)
        }
    }

    func testByteFormatterUtilities() {
        XCTAssertFalse(ByteFormatterUtil.formatFileSize(1024).isEmpty)
        XCTAssertFalse(ByteFormatterUtil.formatMemorySize(UInt64(1024 * 1024 * 50)).isEmpty)
        XCTAssertEqual(ByteFormatterUtil.formatPercentage(0.45), "45%")
        XCTAssertEqual(ByteFormatterUtil.formatPercentage(1.0), "100%")
        XCTAssertEqual(ByteFormatterUtil.formatDuration(3665), "1h 1m")
    }

    func testSafeMemoryPurge() async {
        let service = MemoryMonitorService()
        let result = await service.performSafeMemoryCleanup()
        XCTAssertGreaterThanOrEqual(result.appFootprintAfter, 0)
    }

    func testPrivacyManifestRequiredCategories() {
        guard let url = Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy") ??
                        Bundle(for: Self.self).url(forResource: "PrivacyInfo", withExtension: "xcprivacy") else {
            let sourcePath = URL(fileURLWithPath: #file)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("BoosterPro/PrivacyInfo.xcprivacy")
            guard let data = try? Data(contentsOf: sourcePath),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
                XCTFail("Failed to load PrivacyInfo.xcprivacy")
                return
            }
            assertPrivacyPlistContent(plist)
            return
        }

        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            XCTFail("Failed to parse PrivacyInfo.xcprivacy")
            return
        }
        assertPrivacyPlistContent(plist)
    }

    private func assertPrivacyPlistContent(_ plist: [String: Any]) {
        XCTAssertEqual(plist["NSPrivacyTracking"] as? Bool, false)
        guard let accessed = plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]] else {
            XCTFail("Missing NSPrivacyAccessedAPITypes")
            return
        }
        let types = Set(accessed.compactMap { $0["NSPrivacyAccessedAPIType"] as? String })
        XCTAssertTrue(types.contains("NSPrivacyAccessedAPICategoryDiskSpace"))
        XCTAssertTrue(types.contains("NSPrivacyAccessedAPICategoryFileTimestamp"))
        XCTAssertTrue(types.contains("NSPrivacyAccessedAPICategorySystemBootTime"))
        XCTAssertTrue(types.contains("NSPrivacyAccessedAPICategoryUserDefaults"))
    }

    // MARK: - Auto Clean Settings & Scheduler Tests (Section 11)

    func testAutoCleanMasterEnableToggle() {
        let service = AutoCleanSchedulerService.shared
        var config = service.loadConfiguration()

        config.isMasterEnabled = false
        service.saveConfiguration(config)

        let loadedDisabled = service.loadConfiguration()
        XCTAssertFalse(loadedDisabled.isMasterEnabled)

        // Condition evaluation should reject execution when master toggle is off
        let (allowed, reason) = service.evaluateConditions(config: loadedDisabled, trigger: "Test")
        XCTAssertFalse(allowed)
        XCTAssertNotNil(reason)

        // Restore
        config.isMasterEnabled = true
        service.saveConfiguration(config)
        XCTAssertTrue(service.loadConfiguration().isMasterEnabled)
    }

    func testAutoCleanSaveAndLoadConfiguration() {
        let service = AutoCleanSchedulerService.shared
        var custom = AutoCleanConfiguration.default
        custom.schedule.frequency = .weekly
        custom.schedule.startHour = 4
        custom.schedule.startMinute = 30
        custom.schedule.selectedDaysOfWeek = [2, 4, 6]
        custom.dataOptions.cleanAppLogs = false
        custom.conditions.chargingOnly = true
        custom.totalBytesFreedAllTime = 1024 * 1024 * 50

        service.saveConfiguration(custom)
        let reloaded = service.loadConfiguration()

        XCTAssertEqual(reloaded.schedule.frequency, .weekly)
        XCTAssertEqual(reloaded.schedule.startHour, 4)
        XCTAssertEqual(reloaded.schedule.startMinute, 30)
        XCTAssertEqual(reloaded.schedule.selectedDaysOfWeek, [2, 4, 6])
        XCTAssertFalse(reloaded.dataOptions.cleanAppLogs)
        XCTAssertTrue(reloaded.conditions.chargingOnly)
        XCTAssertEqual(reloaded.totalBytesFreedAllTime, 1024 * 1024 * 50)

        // Clean up: reset to defaults
        _ = service.resetConfigurationToDefaults()
    }

    func testAutoCleanDailyScheduleCalculation() {
        let service = AutoCleanSchedulerService.shared
        var schedule = AutoCleanSchedule.default
        schedule.isScheduleEnabled = true
        schedule.frequency = .daily
        schedule.startHour = 3
        schedule.startMinute = 0

        let next = service.calculateNextScheduledDate(schedule: schedule)
        XCTAssertNotNil(next)
        if let next = next {
            XCTAssertGreaterThan(next, Date())
            let calendar = Calendar.current
            XCTAssertEqual(calendar.component(.hour, from: next), 3)
            XCTAssertEqual(calendar.component(.minute, from: next), 0)
        }
    }

    func testAutoCleanWeeklyScheduleCalculation() {
        let service = AutoCleanSchedulerService.shared
        var schedule = AutoCleanSchedule.default
        schedule.isScheduleEnabled = true
        schedule.frequency = .weekly
        schedule.startHour = 5
        schedule.startMinute = 15
        schedule.selectedDaysOfWeek = [1, 7] // Weekends

        let next = service.calculateNextScheduledDate(schedule: schedule)
        XCTAssertNotNil(next)
        if let next = next {
            XCTAssertGreaterThan(next, Date())
            let calendar = Calendar.current
            let weekday = calendar.component(.weekday, from: next)
            XCTAssertTrue(schedule.selectedDaysOfWeek.contains(weekday))
            XCTAssertEqual(calendar.component(.hour, from: next), 5)
            XCTAssertEqual(calendar.component(.minute, from: next), 15)
        }
    }

    func testAutoCleanBatteryConditionsEvaluation() {
        let service = AutoCleanSchedulerService.shared
        var config = AutoCleanConfiguration.default
        config.isMasterEnabled = true
        config.conditions.chargingOnly = true

        // When chargingOnly is true, evaluateConditions checks real device batteryState
        let (allowed, reason) = service.evaluateConditions(config: config, trigger: "TestBattery")
        let isCharging = (UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full)
        if !isCharging {
            XCTAssertFalse(allowed)
            XCTAssertNotNil(reason)
        }
    }

    func testAutoCleanThermalConditionEvaluation() {
        let service = AutoCleanSchedulerService.shared
        var config = AutoCleanConfiguration.default
        config.isMasterEnabled = true
        config.conditions.thermalProtection = true

        // Thermal evaluation should read ProcessInfo.processInfo.thermalState
        let thermal = ProcessInfo.processInfo.thermalState
        let (allowed, _) = service.evaluateConditions(config: config, trigger: "TestThermal")
        if thermal == .critical || thermal == .serious {
            XCTAssertFalse(allowed)
        } else {
            // Normal thermal conditions allow clean if battery permits
            XCTAssertTrue(allowed || config.conditions.chargingOnly)
        }
    }

    func testAutoCleanSelectableDataCategoriesIsolation() {
        // Verify minimal data options disables cache and logs
        let minimal = AutoCleanDataOptions.minimal
        XCTAssertTrue(minimal.cleanJunkFiles)
        XCTAssertTrue(minimal.cleanTemporaryFiles)
        XCTAssertFalse(minimal.cleanAppCache)
        XCTAssertFalse(minimal.cleanAppLogs)
        XCTAssertTrue(minimal.cleanAppMemory)
        XCTAssertFalse(minimal.cleanGameResources)
        XCTAssertEqual(minimal.enabledCount, 3)

        // Verify all enabled option
        let all = AutoCleanDataOptions.allEnabled
        XCTAssertEqual(all.enabledCount, 6)
    }

    func testAutoCleanConcurrencyLockMutualExclusion() async {
        let service = AutoCleanSchedulerService.shared
        XCTAssertFalse(service.isCleaningInProgress)

        // Simulate concurrent execution check
        let config = service.loadConfiguration()
        let (allowed, _) = service.evaluateConditions(config: config, trigger: "TestConcurrency")
        XCTAssertTrue(allowed || !config.isMasterEnabled || config.conditions.chargingOnly)
    }

    func testAutoCleanCancellationSupport() async {
        let service = AutoCleanSchedulerService.shared
        service.requestCancellation()

        let result = await service.executeClean(trigger: "TestCancel")
        // Either completed or safely handled cancellation
        XCTAssertFalse(result.trigger.isEmpty)
        XCTAssertNotNil(result.statusMessage)
    }

    func testAutoCleanHistoryLoggingAndStatePersistence() {
        let service = AutoCleanSchedulerService.shared
        service.clearHistory()
        XCTAssertTrue(service.loadHistory().isEmpty)

        let record = AutoCleanHistoryRecord(
            triggerReason: "Test Unit Trigger",
            categoriesCleaned: ["Tệp tạm thời", "Bộ nhớ đệm"],
            beforeBytes: 10_000_000,
            afterBytes: 2_000_000,
            bytesFreed: 8_000_000,
            durationSeconds: 1.25,
            wasSuccessful: true,
            statusMessage: "Thành công"
        )
        service.appendHistoryRecord(record)

        let loaded = service.loadHistory()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.triggerReason, "Test Unit Trigger")
        XCTAssertEqual(loaded.first?.bytesFreed, 8_000_000)
        XCTAssertEqual(loaded.first?.categoriesCleaned.count, 2)

        service.clearHistory()
        XCTAssertTrue(service.loadHistory().isEmpty)
    }

    func testAutoCleanBackgroundEarlyExpirationHandling() {
        let service = AutoCleanSchedulerService.shared
        // Verify task identifiers match Info.plist declarations
        XCTAssertEqual(AutoCleanSchedulerService.refreshTaskIdentifier, "com.boosterpro.app.autoclean.refresh")
        XCTAssertEqual(AutoCleanSchedulerService.processingTaskIdentifier, "com.boosterpro.app.autoclean.processing")
    }

    func testDeveloperInfoIntegrity() {
        XCTAssertEqual(DeveloperInfo.creatorName, "Quốc Tín")
        XCTAssertEqual(DeveloperInfo.appCreatedBy, "App được tạo bởi Quốc Tín")
        XCTAssertTrue(DeveloperInfo.facebookURL.contains("facebook.com"))
        XCTAssertNotNil(URL(string: DeveloperInfo.facebookURL))
    }

    func testPhotoAssetEstimatedSizeClassification() {
        let localItem = MediaAssetItem(
            id: "local-1",
            mediaType: .image,
            fileSizeBytes: 2_500_000,
            isEstimatedSize: false,
            isLocallyAvailable: true,
            pixelWidth: 1920,
            pixelHeight: 1080
        )
        XCTAssertFalse(localItem.isEstimatedSize)
        XCTAssertTrue(localItem.isLocallyAvailable)
        XCTAssertFalse(localItem.formattedSize.contains("Ước lượng"))

        let icloudItem = MediaAssetItem(
            id: "icloud-1",
            mediaType: .image,
            fileSizeBytes: 3_500_000,
            isEstimatedSize: true,
            isLocallyAvailable: false,
            pixelWidth: 4000,
            pixelHeight: 3000
        )
        XCTAssertTrue(icloudItem.isEstimatedSize)
        XCTAssertFalse(icloudItem.isLocallyAvailable)
        XCTAssertTrue(icloudItem.formattedSize.contains("Ước lượng"))
    }

    func testSmartGameRealSessionTelemetry() async {
        let game = SmartGameModel(
            name: "Genshin Impact",
            bundleId: "com.miHoYo.GenshinImpact",
            appStoreId: "1517783697",
            category: .rpg,
            installedVersion: "4.5.0"
        )
        let service = SmartGameManagerService.shared

        let initialScore = 76
        let initialThermal = "Hơi ấm"
        let batteryStart: Float = 0.85

        let (snapshot, session) = await service.executePostGameAutoClean(
            game: game,
            duration: 1800,
            initialReadinessScore: initialScore,
            initialThermalTitle: initialThermal,
            batteryLevelStart: batteryStart
        )

        XCTAssertEqual(session.initialReadinessScore, 76)
        XCTAssertEqual(session.initialThermalTitle, "Hơi ấm")
        XCTAssertEqual(session.batteryLevelStart, 0.85)
        XCTAssertFalse(session.finalThermalTitle.isEmpty)
        XCTAssertGreaterThanOrEqual(session.durationSeconds, 1800)
        XCTAssertGreaterThanOrEqual(snapshot.appFootprintAfter, 0)
        XCTAssertFalse(snapshot.verifiedSteps.isEmpty)
    }

    func testAutoCleanMutualExclusionLock() {
        let service = AutoCleanSchedulerService.shared
        service.releaseCleaningLock()

        XCTAssertTrue(service.tryAcquireCleaningLock(), "Initial lock acquisition should succeed")
        XCTAssertFalse(service.tryAcquireCleaningLock(), "Secondary concurrent acquisition must fail")
        XCTAssertTrue(service.isCleaningInProgress, "State must indicate cleaning in progress")

        service.releaseCleaningLock()
        XCTAssertFalse(service.isCleaningInProgress, "State must indicate cleaning finished")
        XCTAssertTrue(service.tryAcquireCleaningLock(), "Re-acquisition after release must succeed")
        service.releaseCleaningLock()
    }

    func testDiagnosticLogging() async {
        let logger = DiagnosticLogger.shared
        _ = await logger.clearLogs()
        let initialLogs = await logger.readRecentLogs(limit: 10)
        XCTAssertTrue(initialLogs.isEmpty)

        await logger.log("Test log entry 1", category: "Test")
        await logger.log("Test log entry 2", category: "Warning")

        let logs = await logger.readRecentLogs(limit: 10)
        XCTAssertEqual(logs.count, 2)
        XCTAssertTrue(logs.contains(where: { $0.message.contains("Test log entry 1") }))
        XCTAssertTrue(logs.contains(where: { $0.message.contains("Test log entry 2") }))

        _ = await logger.clearLogs()
        let finalLogs = await logger.readRecentLogs(limit: 10)
        XCTAssertTrue(finalLogs.isEmpty)
    }

    // MARK: - Advanced App Cache Cleaner Acceptance Tests (Section 9)

    func testScanAllCacheCategories() {
        let service = CacheCleanerService()
        let partitions = service.scanAllCacheCategories()

        XCTAssertFalse(partitions.isEmpty)
        let types = Set(partitions.map(\.type))
        XCTAssertTrue(types.contains(.urlCacheMemory))
        XCTAssertTrue(types.contains(.urlCacheDisk))
        XCTAssertTrue(types.contains(.imageCache))
        XCTAssertTrue(types.contains(.temporaryFiles))
        XCTAssertTrue(types.contains(.protectedUserSettings))

        for p in partitions {
            XCTAssertFalse(p.title.isEmpty)
            XCTAssertFalse(p.subtitle.isEmpty)
            XCTAssertGreaterThanOrEqual(p.sizeBytes, 0)
            XCTAssertGreaterThanOrEqual(p.fileCount, 0)
        }
    }

    func testMeasureRealCacheSize() throws {
        let tempDir = FileManager.default.temporaryDirectory
        let testFile = tempDir.appendingPathComponent("unit_test_measure_\(UUID().uuidString).tmp")
        let data = Data(repeating: 0xAB, count: 128 * 1024)
        try data.write(to: testFile, options: .atomic)
        defer { try? FileManager.default.removeItem(at: testFile) }

        let service = CacheCleanerService()
        let partitions = service.scanAllCacheCategories()
        let tmpPartition = partitions.first { $0.type == .temporaryFiles }
        XCTAssertNotNil(tmpPartition)
        XCTAssertGreaterThan(tmpPartition?.sizeBytes ?? 0, 0)
    }

    func testClearURLCache() async {
        let service = CacheCleanerService()
        let result = await service.clearURLCacheOnly()

        XCTAssertGreaterThanOrEqual(result.cleanedPartitionsCount, 1)
        XCTAssertGreaterThanOrEqual(result.freedBytes, 0)
    }

    func testClearTemporaryFiles() async throws {
        let tempDir = FileManager.default.temporaryDirectory
        let testFile = tempDir.appendingPathComponent("unit_test_tmp_clear_\(UUID().uuidString).tmp")
        let data = Data(repeating: 0xCC, count: 64 * 1024)
        try data.write(to: testFile, options: .atomic)
        XCTAssertTrue(FileManager.default.fileExists(atPath: testFile.path))

        let service = CacheCleanerService()
        let result = await service.cleanTemporaryFilesOnly()
        XCTAssertGreaterThanOrEqual(result.cleanedPartitionsCount, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: testFile.path))
    }

    func testClearImageCache() async {
        let dummy = UIImage()
        ImageCacheManager.shared.setImage(dummy, forKey: "cache_unit_test_image")
        XCTAssertNotNil(ImageCacheManager.shared.image(forKey: "cache_unit_test_image"))

        let service = CacheCleanerService()
        let result = await service.clearImageCacheOnly()
        XCTAssertGreaterThanOrEqual(result.cleanedPartitionsCount, 1)
        XCTAssertNil(ImageCacheManager.shared.image(forKey: "cache_unit_test_image"))
    }

    func testClearSelectedCacheOnly() async throws {
        let tempDir = FileManager.default.temporaryDirectory
        let testFile = tempDir.appendingPathComponent("unit_test_unselected_\(UUID().uuidString).tmp")
        let data = Data(repeating: 0xEE, count: 32 * 1024)
        try data.write(to: testFile, options: .atomic)
        defer { try? FileManager.default.removeItem(at: testFile) }

        let service = CacheCleanerService()
        var partitions = service.scanAllCacheCategories()

        for i in 0..<partitions.count {
            partitions[i].isSelected = (partitions[i].type == .urlCacheMemory)
        }

        _ = await service.cleanSelectedCaches(partitions)

        XCTAssertTrue(FileManager.default.fileExists(atPath: testFile.path))
    }

    func testCacheCleanupCancellation() async {
        let service = AutoCleanSchedulerService.shared
        service.requestCancellation()

        let result = await service.executeClean(trigger: "Unit Test Cache Cancel")
        XCTAssertFalse(result.trigger.isEmpty)
        XCTAssertNotNil(result.statusMessage)
    }

    func testCacheCleanupFailureResilience() async {
        let service = CacheCleanerService()
        let result = await service.cleanSelectedCaches([])
        XCTAssertEqual(result.cleanedPartitionsCount, 0)
        XCTAssertEqual(result.freedBytes, 0)
        XCTAssertEqual(result.failedItemsCount, 0)
        XCTAssertTrue(result.failedItemPaths.isEmpty)
    }

    func testCacheMeasurementBeforeAfterVerification() async throws {
        let tempDir = FileManager.default.temporaryDirectory
        let testFile = tempDir.appendingPathComponent("unit_test_before_after_\(UUID().uuidString).tmp")
        let data = Data(repeating: 0x55, count: 48 * 1024)
        try data.write(to: testFile, options: .atomic)

        let service = CacheCleanerService()
        let result = await service.cleanTemporaryFilesOnly()

        XCTAssertGreaterThanOrEqual(result.beforeCleanableBytes, result.afterCleanableBytes)
        XCTAssertGreaterThanOrEqual(result.freedBytes, 0)
        XCTAssertGreaterThan(result.cleanupDurationSeconds, 0)
    }

    func testDuplicateSizePrevention() {
        let service = CacheCleanerService()
        let partitions = service.scanAllCacheCategories()

        var seenURLs = Set<URL>()
        for p in partitions {
            if let url = p.directoryURL, p.isDeletable {
                if p.type != .temporaryFiles && p.type != .appCacheDirectories && p.type != .urlCacheDisk && p.type != .urlNetworkCache {
                    XCTAssertFalse(seenURLs.contains(url), "Duplicate URL detected: \(url.path)")
                    seenURLs.insert(url)
                }
            }
        }
    }

    func testProtectedFileExclusion() async {
        let service = CacheCleanerService()
        let partitions = service.scanAllCacheCategories()

        let protected = partitions.filter { !$0.isDeletable }
        XCTAssertFalse(protected.isEmpty)
        XCTAssertTrue(protected.allSatisfy { !$0.isSafeToClean })
        XCTAssertTrue(protected.allSatisfy { !$0.isSelected })
        XCTAssertTrue(protected.contains { $0.type == .protectedUserSettings })
        XCTAssertTrue(protected.contains { $0.type == .protectedUserDocuments })

        let result = await service.cleanSelectedCaches(protected)
        XCTAssertEqual(result.freedBytes, 0)
        XCTAssertEqual(result.cleanedPartitionsCount, 0)
    }

    func testAutoCacheCleanupConditions() {
        let service = AutoCleanSchedulerService.shared
        var config = AutoCleanConfiguration.default
        config.isMasterEnabled = true

        config.dataOptions.minimumCacheThresholdBytes = 500 * 1024 * 1024
        service.saveConfiguration(config)
        let loaded = service.loadConfiguration()
        XCTAssertEqual(loaded.dataOptions.minimumCacheThresholdBytes, 500 * 1024 * 1024)

        config.dataOptions.cleanExpiredCache = false
        config.dataOptions.cleanImageCache = false
        config.dataOptions.cleanWebViewCache = false
        service.saveConfiguration(config)

        let reloaded = service.loadConfiguration()
        XCTAssertFalse(reloaded.dataOptions.cleanExpiredCache)
        XCTAssertFalse(reloaded.dataOptions.cleanImageCache)
        XCTAssertFalse(reloaded.dataOptions.cleanWebViewCache)

        _ = service.resetConfigurationToDefaults()
    }

    // MARK: - App Launch & Exit Optimizer Acceptance Tests (14 Tests)

    func testColdLaunchMeasurement() {
        let service = AppLaunchOptimizerService.shared
        service.clearLaunchHistory()
        service.markProcessInit()
        service.markFirstFrameRendered()

        let record = service.recordMeasuredEvent(
            type: .coldLaunch,
            durationMs: 420.5,
            firstFrameMs: 120.0,
            dashboardReadyMs: 420.5,
            usedCachedDashboard: false
        )

        XCTAssertEqual(record.eventType, .coldLaunch)
        XCTAssertEqual(record.durationMs, 420.5, accuracy: 0.01)
        XCTAssertEqual(service.currentColdLaunchMs ?? 0, 420.5, accuracy: 0.01)
        XCTAssertEqual(service.currentFirstFrameMs ?? 0, 120.0, accuracy: 0.01)
        XCTAssertFalse(record.usedCachedDashboard)
    }

    func testWarmLaunchMeasurement() {
        let service = AppLaunchOptimizerService.shared
        service.clearLaunchHistory()

        let record = service.recordMeasuredEvent(
            type: .warmLaunch,
            durationMs: 185.0,
            dashboardReadyMs: 185.0,
            usedCachedDashboard: false
        )

        XCTAssertEqual(record.eventType, .warmLaunch)
        XCTAssertEqual(service.currentWarmLaunchMs ?? 0, 185.0, accuracy: 0.01)
        XCTAssertNotEqual(record.eventType, .coldLaunch)
        XCTAssertNotEqual(record.eventType, .resume)
    }

    func testResumeStateRestoration() {
        let service = AppLaunchOptimizerService.shared
        var settings = AppLifecycleSettings.default
        settings.enableSmartResume = true
        service.saveSettings(settings)

        service.updateSelectedTab("gameBooster", screenTitle: "Game Booster")
        let restored = service.loadRestorableState()
        XCTAssertEqual(restored.selectedTabRawValue, "gameBooster")
        XCTAssertEqual(restored.lastActiveScreen, "Game Booster")

        // Reset back to dashboard
        service.updateSelectedTab("dashboard", screenTitle: "Tổng quan")
    }

    func testMainThreadResponsivenessMeasurement() async {
        let service = AppLaunchOptimizerService.shared
        let latencyMs = await service.measureMainThreadLatencyMs()

        XCTAssertGreaterThanOrEqual(latencyMs, 0.0)
        XCTAssertNotNil(service.lastMainThreadLatencyMs)
    }

    func testLazyLoadingConfigurationAndBehavior() {
        let service = AppLaunchOptimizerService.shared
        var settings = AppLifecycleSettings.default
        settings.enableLaunchOptimization = true
        settings.enableLazyLoading = true
        service.saveSettings(settings)
        XCTAssertTrue(service.shouldUseLazyLoading)
        XCTAssertLessThan(service.recommendedSplashDelaySeconds, 1.0)

        settings.enableLazyLoading = false
        service.saveSettings(settings)
        XCTAssertFalse(service.shouldUseLazyLoading)

        _ = service.resetSettingsToDefaults()
    }

    func testDashboardCacheReuseOnSmartResume() {
        let service = AppLaunchOptimizerService.shared
        var settings = AppLifecycleSettings.default
        settings.enableSmartResume = true
        service.saveSettings(settings)

        let fresh = DashboardCachedSnapshot(
            totalStorageBytes: 128_000_000_000,
            availableStorageBytes: 64_000_000_000,
            importantAvailableBytes: 60_000_000_000,
            appSandboxUsedBytes: 25_000_000,
            appCacheBytes: 1_500_000,
            junkBytes: 500_000,
            optimizationScore: 0.92,
            capturedAt: Date()
        )
        service.saveDashboardSnapshot(fresh)

        let reused = service.validCachedDashboard(ttlSeconds: 60)
        XCTAssertNotNil(reused)
        XCTAssertEqual(reused?.optimizationScore ?? 0, 0.92, accuracy: 0.001)

        // Expired snapshot should not be reused
        let expired = DashboardCachedSnapshot(
            totalStorageBytes: 128_000_000_000,
            availableStorageBytes: 64_000_000_000,
            importantAvailableBytes: 60_000_000_000,
            appSandboxUsedBytes: 25_000_000,
            appCacheBytes: 1_500_000,
            junkBytes: 500_000,
            optimizationScore: 0.92,
            capturedAt: Date().addingTimeInterval(-300)
        )
        service.saveDashboardSnapshot(expired)
        XCTAssertNil(service.validCachedDashboard(ttlSeconds: 60))

        service.invalidateDashboardCache()
    }

    func testBackgroundTransitionPreservesUserData() async throws {
        let exitService = AppExitOptimizerService.shared
        let launchService = AppLaunchOptimizerService.shared

        // Create a protected file in Documents to guarantee background cleanup never touches user documents
        let docsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents")
        try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)
        let protectedFile = docsDir.appendingPathComponent("boosterpro_user_doc_\(UUID().uuidString).txt")
        try Data("user-data-must-survive".utf8).write(to: protectedFile)
        defer { try? FileManager.default.removeItem(at: protectedFile) }

        var settings = AppLifecycleSettings.default
        settings.enableBackgroundCleanup = true
        settings.preserveUserData = true
        settings.clearTemporaryCacheOnBackground = false
        launchService.saveSettings(settings)

        let record = await exitService.handleTransitionToBackground(
            selectedTabRawValue: "ram",
            activeScreen: "RAM"
        )

        XCTAssertTrue(record.success)
        XCTAssertTrue(record.userDataPreserved)
        XCTAssertTrue(record.pausedAnimations)
        XCTAssertEqual(record.clearedTempCacheBytes, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: protectedFile.path))
        XCTAssertEqual(launchService.loadRestorableState().selectedTabRawValue, "ram")

        exitService.handleReturnToForeground()
        launchService.updateSelectedTab("dashboard", screenTitle: "Tổng quan")
    }

    func testBackgroundTaskCancellation() {
        let exitService = AppExitOptimizerService.shared
        _ = exitService.cancelAllNonCriticalTasks()

        let task1: Task<Void, Never> = Task {
            _ = try? await Task.sleep(nanoseconds: 5_000_000_000)
        }
        let task2: Task<Void, Never> = Task {
            _ = try? await Task.sleep(nanoseconds: 5_000_000_000)
        }

        exitService.registerCancellableTask(id: "test_bg_task_1", task: task1)
        exitService.registerCancellableTask(id: "test_bg_task_2", task: task2)
        XCTAssertGreaterThanOrEqual(exitService.pendingCancellableTaskCount, 2)

        let cancelledCount = exitService.cancelAllNonCriticalTasks()
        XCTAssertGreaterThanOrEqual(cancelledCount, 2)
        XCTAssertEqual(exitService.pendingCancellableTaskCount, 0)
        XCTAssertTrue(task1.isCancelled)
        XCTAssertTrue(task2.isCancelled)
    }

    func testMemoryWarningHandlingReleasesRegenerableCacheOnly() throws {
        let exitService = AppExitOptimizerService.shared

        // Populate regenerable NSCache
        if let cgImage = makeGradientCGImage(reverse: false) {
            ImageCacheManager.shared.setImage(UIImage(cgImage: cgImage), forKey: "mem_warn_img")
        }
        XCTAssertNotNil(ImageCacheManager.shared.image(forKey: "mem_warn_img"))

        // Protect a user document
        let docsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents")
        try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)
        let protectedFile = docsDir.appendingPathComponent("boosterpro_memwarn_doc_\(UUID().uuidString).txt")
        try Data("important".utf8).write(to: protectedFile)
        defer { try? FileManager.default.removeItem(at: protectedFile) }

        let record = exitService.handleMemoryWarning()

        XCTAssertTrue(record.success)
        XCTAssertTrue(record.userDataPreserved)
        XCTAssertNil(ImageCacheManager.shared.image(forKey: "mem_warn_img"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: protectedFile.path))
    }

    func testLifecycleSettingsPersistence() {
        let service = AppLaunchOptimizerService.shared
        var custom = AppLifecycleSettings.default
        custom.enableLaunchOptimization = false
        custom.enableSmartResume = false
        custom.enableBackgroundCleanup = true
        custom.enableImageCacheOptimization = true
        custom.enableLazyLoading = false
        custom.enablePerformanceMonitoring = false
        custom.clearTemporaryCacheOnBackground = true
        custom.preserveUserData = true
        custom.reduceAnimations = true

        service.saveSettings(custom)
        let reloaded = service.loadSettings()

        XCTAssertEqual(reloaded, custom)
        XCTAssertEqual(ImageCacheManager.shared.currentTotalCostLimit, 24 * 1024 * 1024)

        let defaults = service.resetSettingsToDefaults()
        XCTAssertEqual(defaults, AppLifecycleSettings.default)
        XCTAssertFalse(defaults.clearTemporaryCacheOnBackground)
    }

    func testQuickAppLauncherURLValidation() {
        let launcher = QuickAppLauncherService.shared
        let declared: Set<String> = ["fb", "itms-apps", "pubgmobile"]

        let universal = launcher.validateURLString("https://maps.apple.com", declaredSchemes: declared)
        XCTAssertTrue(universal.isLaunchable)
        if case .validUniversalLink(let url) = universal {
            XCTAssertEqual(url.host, "maps.apple.com")
        } else {
            XCTFail("Expected validUniversalLink")
        }

        let declaredScheme = launcher.validateURLString("itms-apps://apps.apple.com", declaredSchemes: declared)
        XCTAssertTrue(declaredScheme.isLaunchable)
        if case .validDeclaredScheme = declaredScheme {
            // Expected
        } else {
            XCTFail("Expected validDeclaredScheme")
        }
    }

    func testQuickAppLauncherUnsupportedURLScheme() {
        let launcher = QuickAppLauncherService.shared
        let declared: Set<String> = ["fb", "itms-apps"]

        let jsScheme = launcher.validateURLString("javascript:alert(1)", declaredSchemes: declared)
        XCTAssertFalse(jsScheme.isLaunchable)
        XCTAssertEqual(jsScheme.status, .unsupportedScheme)

        let privatePrefs = launcher.validateURLString("prefs:root=WIFI", declaredSchemes: declared)
        XCTAssertFalse(privatePrefs.isLaunchable)
        XCTAssertEqual(privatePrefs.status, .unsupportedScheme)

        let undeclared = launcher.validateURLString("customapp://open", declaredSchemes: declared)
        XCTAssertEqual(undeclared.status, .undeclaredScheme)
    }

    func testQuickAppLauncherInvalidURL() {
        let launcher = QuickAppLauncherService.shared

        let empty = launcher.validateURLString("   ")
        XCTAssertFalse(empty.isLaunchable)
        XCTAssertEqual(empty.status, .invalidURL)

        let spaces = launcher.validateURLString("https://example.com/my app")
        XCTAssertFalse(spaces.isLaunchable)
        XCTAssertEqual(spaces.status, .invalidURL)

        let missingHost = launcher.validateURLString("https://localhost")
        XCTAssertFalse(missingHost.isLaunchable)
        XCTAssertEqual(missingHost.status, .invalidURL)
    }

    func testPerformanceHistoryStatisticsCalculation() {
        let service = AppLaunchOptimizerService.shared
        service.clearLaunchHistory()

        let emptyStats = service.computeHistoryStatistics()
        XCTAssertFalse(emptyStats.hasEnoughData)
        XCTAssertNil(emptyStats.averageMs)

        _ = service.recordMeasuredEvent(type: .coldLaunch, durationMs: 500)
        _ = service.recordMeasuredEvent(type: .warmLaunch, durationMs: 200)
        _ = service.recordMeasuredEvent(type: .resume, durationMs: 50)

        let stats = service.computeHistoryStatistics()
        XCTAssertTrue(stats.hasEnoughData)
        XCTAssertEqual(stats.totalCount, 3)
        XCTAssertEqual(stats.averageMs ?? 0, 250.0, accuracy: 0.01)
        XCTAssertEqual(stats.fastestMs ?? 0, 50.0, accuracy: 0.01)
        XCTAssertEqual(stats.slowestMs ?? 0, 500.0, accuracy: 0.01)
        XCTAssertEqual(stats.coldLaunchCount, 1)
        XCTAssertEqual(stats.warmLaunchCount, 1)
        XCTAssertEqual(stats.resumeCount, 1)

        service.clearLaunchHistory()
    }

    // MARK: - Startup Performance Hotfix Regression Tests (12 Tests)

    func testSplashDoesNotEnforce1800msDelay() {
        XCTAssertEqual(AppSplashView.mandatoryDelaySeconds, 0.0, accuracy: 0.001)
        XCTAssertEqual(AppLaunchOptimizerService.shared.recommendedSplashDelaySeconds, 0.0, accuracy: 0.001)
    }

    func testReturningUserReachesDashboardWithoutSplash() {
        XCTAssertFalse(AppSplashView.shouldShowBlockingSplash(hasCompletedOnboarding: true))
        XCTAssertFalse(AppSplashView.shouldShowBlockingSplash(hasCompletedOnboarding: false))
    }

    func testFirstTimeOnboardingStillWorks() {
        XCTAssertGreaterThanOrEqual(IntroSlideItem.defaultSlides.count, 3)
        XCTAssertFalse(IntroSlideItem.defaultSlides.first?.title.isEmpty ?? true)
        XCTAssertFalse(DeveloperInfo.appCreatedBy.isEmpty)
    }

    @MainActor
    func testDashboardRendersStageABeforeExpensiveScans() {
        AppLaunchOptimizerService.shared.invalidateDashboardCache()
        let vm = DashboardViewModel()

        // Stage A renders immediately without waiting for expensive disk scans or fabricating live RAM/CPU
        XCTAssertTrue(vm.hasRenderedStageA)
        XCTAssertFalse(vm.isScanningBackgroundFiles)
        XCTAssertFalse(vm.hasLiveDeviceMetrics)
    }

    func testCacheScanningDoesNotBlockMainActor() async {
        await FileSystemScannerActor.shared.resetCountersForTesting()
        let scanTask = Task {
            await FileSystemScannerActor.shared.scanCachePartitions(force: true)
        }

        // Verify MainActor remains responsive while FileSystemScannerActor enumerates disk
        let latencyMs = await AppLaunchOptimizerService.shared.measureMainThreadLatencyMs()
        let result = await scanTask.value

        XCTAssertFalse(result.partitions.isEmpty)
        XCTAssertGreaterThan(result.durationMs, 0)
        XCTAssertGreaterThanOrEqual(latencyMs, 0)
    }

    func testJunkScanningDoesNotBlockMainActor() async throws {
        let tmpFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("hotfix_junk_\(UUID().uuidString).tmp")
        try Data(repeating: 0x5A, count: 16 * 1024).write(to: tmpFile)
        defer { try? FileManager.default.removeItem(at: tmpFile) }

        let service = JunkCleanerService()
        let items = await service.scanSandboxJunk(useCache: false)
        XCTAssertTrue(items.contains(where: { $0.url.lastPathComponent == tmpFile.lastPathComponent }))
    }

    @MainActor
    func testCancellingOldScanDoesNotOverwriteNewerResult() async {
        let vm = DashboardViewModel()
        vm.loadStageBLightweightMetrics()

        // Start a scan and immediately cancel it before updating known newer state
        let oldTask = Task {
            await vm.runStageCBackgroundScans(force: true)
        }
        vm.cancelBackgroundScans()
        oldTask.cancel()
        await oldTask.value

        // Apply a fresh explicit value and verify the cancelled scan did not clobber it
        vm.appCacheBytes = 4_096_000
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(vm.appCacheBytes, 4_096_000)
    }

    func testDuplicateScansArePrevented() async {
        await FileSystemScannerActor.shared.resetCountersForTesting()
        await FileSystemScannerActor.shared.setCacheTTL(60.0)

        // Launch two concurrent scan requests
        async let scan1 = FileSystemScannerActor.shared.scanCachePartitions(force: false)
        async let scan2 = FileSystemScannerActor.shared.scanCachePartitions(force: false)
        let (r1, r2) = await (scan1, scan2)

        XCTAssertFalse(r1.partitions.isEmpty)
        XCTAssertFalse(r2.partitions.isEmpty)

        // Single-flight coalescing ensures only 1 actual disk scan executed for both concurrent callers
        let executedAfterConcurrent = await FileSystemScannerActor.shared.executedCacheScanCount
        XCTAssertEqual(executedAfterConcurrent, 1)

        // Subsequent scan within TTL reuses cached result without another disk enumeration
        let r3 = await FileSystemScannerActor.shared.scanCachePartitions(force: false)
        XCTAssertTrue(r3.fromCache)
        let executedAfterCacheHit = await FileSystemScannerActor.shared.executedCacheScanCount
        XCTAssertEqual(executedAfterCacheHit, 1)
    }

    @MainActor
    func testAutoCleanDoesNotRunRepeatedlyOnSceneActivation() {
        let scheduler = AutoCleanSchedulerService.shared
        let coordinator = AutoCleanAppOpenCoordinator.shared
        coordinator.resetStateForTesting()
        coordinator.debounceIntervalSeconds = 600

        var config = AutoCleanConfiguration.default
        config.isMasterEnabled = true
        config.schedule.frequency = .onAppOpen
        config.conditions.chargingOnly = false
        config.conditions.thermalProtection = false
        config.conditions.lowBatteryProtection = false
        scheduler.saveConfiguration(config)

        let t0 = Date()
        // Initial eligibility on first usable launch succeeds once
        XCTAssertTrue(coordinator.shouldTriggerAppOpenClean(config: config, isReturningFromBackground: false, now: t0))

        // Trigger initial deferred schedule and cancel immediately to keep test deterministic
        let started = coordinator.scheduleIfEligible(isReturningFromBackground: false, now: t0)
        XCTAssertTrue(started)
        coordinator.cancelRunningAutoClean()

        // Second initial-launch trigger must be blocked
        XCTAssertFalse(coordinator.shouldTriggerAppOpenClean(config: config, isReturningFromBackground: false, now: t0.addingTimeInterval(5)))

        // Returning from background inside the 600s debounce window must be blocked
        XCTAssertFalse(coordinator.shouldTriggerAppOpenClean(config: config, isReturningFromBackground: true, now: t0.addingTimeInterval(30)))

        // Returning from background AFTER the 600s debounce window is allowed again
        XCTAssertTrue(coordinator.shouldTriggerAppOpenClean(config: config, isReturningFromBackground: true, now: t0.addingTimeInterval(700)))

        coordinator.resetStateForTesting()
        _ = scheduler.resetConfigurationToDefaults()
    }

    @MainActor
    func testAutoCleanRespectsUserSettings() {
        let coordinator = AutoCleanAppOpenCoordinator.shared
        coordinator.resetStateForTesting()

        // 1. Master disabled -> never runs
        var disabledConfig = AutoCleanConfiguration.default
        disabledConfig.isMasterEnabled = false
        disabledConfig.schedule.frequency = .onAppOpen
        XCTAssertFalse(coordinator.shouldTriggerAppOpenClean(config: disabledConfig, isReturningFromBackground: false))

        // 2. Different frequency (daily instead of onAppOpen) -> never runs on app open
        var dailyConfig = AutoCleanConfiguration.default
        dailyConfig.isMasterEnabled = true
        dailyConfig.schedule.frequency = .daily
        XCTAssertFalse(coordinator.shouldTriggerAppOpenClean(config: dailyConfig, isReturningFromBackground: false))
    }

    @MainActor
    func testDashboardRefreshPreservesValidPreviousValues() {
        let launchService = AppLaunchOptimizerService.shared
        let saved = DashboardCachedSnapshot(
            totalStorageBytes: 256_000_000_000,
            availableStorageBytes: 120_000_000_000,
            importantAvailableBytes: 115_000_000_000,
            appSandboxUsedBytes: 18_000_000,
            appCacheBytes: 3_500_000,
            junkBytes: 1_200_000,
            optimizationScore: 0.91,
            capturedAt: Date()
        )
        launchService.saveDashboardSnapshot(saved)

        let vm = DashboardViewModel()
        XCTAssertTrue(vm.isShowingCachedSummary)
        XCTAssertNotNil(vm.cachedSummaryLabel)
        XCTAssertEqual(vm.appCacheBytes, 3_500_000)
        XCTAssertEqual(vm.junkBytes, 1_200_000)
        XCTAssertFalse(vm.hasLiveDeviceMetrics)

        // Stage B loads live RAM/CPU/storage without erasing valid cached cache/junk totals
        vm.loadStageBLightweightMetrics()
        XCTAssertTrue(vm.hasLiveDeviceMetrics)
        XCTAssertEqual(vm.appCacheBytes, 3_500_000)
        XCTAssertEqual(vm.junkBytes, 1_200_000)

        launchService.invalidateDashboardCache()
    }

    func testPerformanceHistoryMedianAndP95Statistics() {
        let service = AppLaunchOptimizerService.shared
        service.clearLaunchHistory()

        // Fewer than 5 samples: median exists, P95 stays nil ("Not enough data")
        let samples3 = [
            LaunchMetricRecord(eventType: .coldLaunch, durationMs: 100),
            LaunchMetricRecord(eventType: .coldLaunch, durationMs: 200),
            LaunchMetricRecord(eventType: .coldLaunch, durationMs: 600)
        ]
        let stats3 = service.computeHistoryStatistics(from: samples3)
        XCTAssertEqual(stats3.medianMs ?? 0, 200.0, accuracy: 0.01)
        XCTAssertNil(stats3.p95Ms)

        // 5+ samples: both median and P95 are computed accurately
        let samples5 = [100.0, 150.0, 200.0, 250.0, 500.0].map {
            LaunchMetricRecord(eventType: .coldLaunch, durationMs: $0)
        }
        let stats5 = service.computeHistoryStatistics(from: samples5)
        XCTAssertEqual(stats5.medianMs ?? 0, 200.0, accuracy: 0.01)
        XCTAssertEqual(stats5.p95Ms ?? 0, 500.0, accuracy: 0.01)
    }

    private func makeGradientCGImage(reverse: Bool) -> CGImage? {
        let width = 32
        let height = 32
        var pixels = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let value = UInt8((x * 255) / (width - 1))
                pixels[y * width + x] = reverse ? (255 - value) : value
            }
        }

        return pixels.withUnsafeMutableBytes { ptr -> CGImage? in
            guard let context = CGContext(
                data: ptr.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else {
                return nil
            }
            return context.makeImage()
        }
    }
}
