import SwiftUI
import HalcyonCore

/// Root object: owns settings, stores and every feature model, and wires scanners to the UI.
@MainActor
@Observable
final class AppState {
    let settings: AppSettings
    let locations = SystemLocations.current
    let history: HistoryStore
    let quarantine: QuarantineStore
    let account: AccountStore

    var navigation: SidebarItem = .dashboard
    var system: SystemSnapshot = SystemInfoReader.read()
    var historyRecords: [HistoryRecord] = []
    var browserStatuses: [BrowserStatus] = []
    var lastSmartScan: Date?
    /// The launch animation is shown once per launch (UI tests pass -skipSplash YES).
    var showSplash = false

    let systemJunk = ModuleModel(category: .systemJunk)
    let appCache = ModuleModel(category: .appCache)
    let largeFiles = ModuleModel(category: .largeFiles)
    let duplicates = ModuleModel(category: .duplicates)
    let browser = ModuleModel(category: .browserCache)
    let leftovers = ModuleModel(category: .leftovers)
    let uninstaller: UninstallerModel
    let malware: MalwareModel
    let disk = DiskAnalyzerModel()
    let smartScan = SmartScanModel()

    init(settings: AppSettings = AppSettings()) {
        self.settings = settings
        let support = URL(fileURLWithPath: SystemLocations.current.appSupport)
        history = HistoryStore(fileURL: support.appendingPathComponent("History.json"))
        quarantine = QuarantineStore(directory: SystemLocations.current.quarantineDirectory)
        account = AccountStore(directory: support.appendingPathComponent("Account"))
        uninstaller = UninstallerModel()
        malware = MalwareModel()
        showSplash = settings.showLaunchAnimation && !UserDefaults.standard.bool(forKey: "skipSplash")
        configureModules()
        uninstaller.app = self
        malware.app = self
        disk.app = self
        smartScan.app = self
        Task { await reloadHistory() }
    }

    /// The protected-path policy, including the user's excluded locations.
    var policy: ProtectedPathPolicy {
        ProtectedPathPolicy(locations: locations, userExclusions: settings.excludedPaths)
    }

    func model(for category: ScanCategory) -> ModuleModel? {
        switch category {
        case .systemJunk: systemJunk
        case .appCache: appCache
        case .largeFiles: largeFiles
        case .duplicates: duplicates
        case .browserCache: browser
        case .leftovers: leftovers
        case .uninstaller: uninstaller.module
        case .malware: nil
        }
    }

    func refreshSystem() {
        system = SystemInfoReader.read()
    }

    // MARK: Wiring

    private func configureModules() {
        let locations = self.locations

        systemJunk.makeOperation = { [unowned self] in
            let scanner = JunkScanner(category: .systemJunk, locations: locations, policy: self.policy, runningBundleIDs: Workspace.runningBundleIDs())
            return { progress in try await scanner.scan(progress: progress) }
        }
        appCache.makeOperation = { [unowned self] in
            let scanner = JunkScanner(category: .appCache, locations: locations, policy: self.policy, runningBundleIDs: Workspace.runningBundleIDs())
            return { progress in try await scanner.scan(progress: progress) }
        }
        largeFiles.makeOperation = { [unowned self] in
            let scanner = LargeFileScanner(roots: self.settings.largeFileRoots, minimumSize: self.settings.largeFileThresholdBytes,
                                           includeHiddenItems: self.settings.includeHiddenFiles, policy: self.policy)
            return { progress in try await scanner.scan(progress: progress) }
        }
        duplicates.makeOperation = { [unowned self] in
            let finder = DuplicateFinder(roots: self.settings.duplicateRoots, minimumSize: Int64(max(self.settings.duplicateMinimumKB, 1)) * 1024,
                                         includeHiddenItems: self.settings.includeHiddenFiles,
                                         confirmByteByByte: self.settings.duplicateByteComparison, policy: self.policy)
            return { progress in try await finder.scan(progress: progress).moduleResult }
        }
        browser.makeOperation = { [unowned self] in
            let installed = Set(BrowserCatalog.all.flatMap(\.bundleIdentifiers).filter { Workspace.isInstalled(bundleID: $0) })
            let scanner = BrowserScanner(locations: locations, policy: self.policy, runningBundleIDs: Workspace.runningBundleIDs(),
                                         isInstalled: { installed.contains($0) })
            return { progress in
                let result = try await scanner.scan(progress: progress)
                await MainActor.run { [weak self] in self?.browserStatuses = result.browsers }
                return result.module
            }
        }
        leftovers.makeOperation = { [unowned self] in
            let scanPolicy = self.policy
            let running = Workspace.runningBundleIDs()
            return { progress in
                let apps = try await AppInventory(searchRoots: AppInventory.defaultRoots(locations: locations), measureSizes: false).scan()
                let scanner = LeftoverScanner(locations: locations, policy: scanPolicy,
                                              installedBundleIDs: Set(apps.compactMap(\.bundleIdentifier)), runningBundleIDs: running)
                let raw = try await scanner.scan(progress: progress)
                // Second opinion from LaunchServices, which also knows apps outside /Applications.
                return await MainActor.run { Self.filterKnownToLaunchServices(raw) }
            }
        }

        for module in [systemJunk, appCache, largeFiles, duplicates, browser, leftovers] {
            module.makeCleanupService = { [unowned self] in self.cleanupService(for: module.category) }
            module.onScanFinished = { [weak self] result in self?.record(HistoryRecord.from(result)) }
            module.onCleanupFinished = { [weak self] report in self?.recordCleanup(report) }
        }
        // Large files and duplicates are never pre-selected, whatever the scanner suggests.
        largeFiles.initialSelection = { _ in [] }
        duplicates.initialSelection = { _ in [] }
        leftovers.initialSelection = { _ in [] }
    }

    private static func filterKnownToLaunchServices(_ result: ModuleScanResult) -> ModuleScanResult {
        let groups = result.groups.filter { !Workspace.isInstalled(bundleID: $0.id) }
        return ModuleScanResult(category: result.category, groups: groups, inspectedCount: result.inspectedCount,
                                inaccessibleLocations: result.inaccessibleLocations, warnings: result.warnings,
                                startedAt: result.startedAt, finishedAt: result.finishedAt)
    }

    /// A cleanup service whose pre-flight check refuses to touch data of apps that are running right now.
    func cleanupService(for category: ScanCategory) -> CleanupService {
        #if DEBUG
        if ProcessInfo.processInfo.environment["HALCYON_UI_TEST_TRASH"] != nil {
            return CleanupService(policy: policy, trash: UITestTrash())
        }
        #endif
        let running = Workspace.runningBundleIDs().map { $0.lowercased() }
        let runningSet = Set(running)
        return CleanupService(policy: policy, trash: SystemTrash()) { item in
            guard let app = item.relatedApp?.lowercased() else { return nil }
            switch category {
            case .browserCache:
                return runningSet.contains(app) ? "The browser is running. Quit it and try again — Halcyon never closes apps for you." : nil
            case .appCache, .uninstaller:
                return runningSet.contains(app) ? "The app is running. Quit it and try again — Halcyon never closes apps for you." : nil
            default:
                return nil
            }
        }
    }

    // MARK: History

    func record(_ record: HistoryRecord) {
        Task {
            try? await history.append(record, retentionDays: settings.historyRetentionDays)
            await reloadHistory()
        }
    }

    func recordCleanup(_ report: CleanupReport) {
        refreshSystem()
        guard settings.keepCleanupHistory else { return }
        record(HistoryRecord.from(report))
    }

    func reloadHistory() async {
        historyRecords = await history.all()
    }

    func clearHistory() async {
        try? await history.clear()
        await reloadHistory()
    }
}

#if DEBUG
/// Used only by UI tests (HALCYON_UI_TEST_TRASH): refuses every move so tests can never touch real files.
struct UITestTrash: TrashProvider {
    func moveToTrash(path: String) throws -> String? { throw CocoaError(.featureUnsupported) }
}
#endif
