import Foundation

public struct BrowserStatus: Identifiable, Sendable {
    public let browser: BrowserDefinition
    public let isRunning: Bool
    /// Cache locations macOS refused to show (typically Safari without Full Disk Access).
    public let deniedLocations: [String]
    public var id: String { browser.id }
}

public struct BrowserScanResult: Sendable {
    public let module: ModuleScanResult
    public let browsers: [BrowserStatus]
}

/// Measures the cache of installed browsers only. Read-only.
public struct BrowserScanner: Sendable {
    public let locations: SystemLocations
    public let policy: ProtectedPathPolicy
    public let catalog: [BrowserDefinition]
    public let isInstalled: @Sendable (String) -> Bool
    public let runningBundleIDs: Set<String>

    public init(locations: SystemLocations, policy: ProtectedPathPolicy, catalog: [BrowserDefinition] = BrowserCatalog.all,
                runningBundleIDs: Set<String>, isInstalled: @escaping @Sendable (String) -> Bool) {
        self.locations = locations
        self.policy = policy
        self.catalog = catalog
        self.isInstalled = isInstalled
        self.runningBundleIDs = runningBundleIDs
    }

    public func scan(progress: ProgressHandler? = nil) async throws -> BrowserScanResult {
        let started = Date()
        let throttle = progress.map { ProgressThrottle(handler: $0) }
        var groups: [ScanGroup] = []
        var statuses: [BrowserStatus] = []
        var inspected = 0
        var found = 0
        var foundBytes: Int64 = 0
        var inaccessible: [String] = []

        for browser in catalog where browser.bundleIdentifiers.contains(where: isInstalled) {
            try Task.checkCancellation()
            let running = browser.bundleIdentifiers.contains { runningBundleIDs.contains($0) }
            var denied: [String] = []
            var items: [ScanItem] = []

            var candidates: [(path: String, label: String)] = browser.cacheRoots.map { (path: PathUtilities.join(locations.home, $0), label: "Cache") }
            if let profileRootRel = browser.profileRoot {
                let profileRoot = PathUtilities.join(locations.home, profileRootRel)
                for folder in browser.profileCacheFolders {
                    candidates.append((path: PathUtilities.join(profileRoot, folder), label: folder))
                }
                if let profiles = try? FileManager.default.contentsOfDirectory(atPath: profileRoot) {
                    for profile in profiles.sorted() where profile == "Default" || profile.hasPrefix("Profile ") || profile == "Guest Profile" || profile == "System Profile" {
                        for folder in browser.profileCacheFolders {
                            candidates.append((path: PathUtilities.join(profileRoot, profile, folder), label: "\(profile) · \(folder)"))
                        }
                        candidates.append((path: PathUtilities.join(profileRoot, profile, "Code Cache"), label: "\(profile) · Code Cache"))
                    }
                }
            }

            for candidate in candidates {
                guard let info = FileInfo.readIfPresent(atPath: candidate.path), info.isDirectory else { continue }
                throttle?.report(ScanProgress(phase: browser.name, inspected: inspected, found: found, foundBytes: foundBytes, currentLocation: candidate.path))
                guard (try? FileManager.default.contentsOfDirectory(atPath: candidate.path)) != nil else {
                    denied.append(candidate.path)
                    inaccessible.append(candidate.path)
                    continue
                }
                let verdict = policy.evaluate(candidate.path, context: .browserCache)
                guard !verdict.isBlocked else { continue }
                let size = try DirectorySizer.measure(candidate.path, forbiddenNames: ProtectedPathPolicy.personalDataNames)
                inspected += size.fileCount
                guard size.logicalBytes > 0 else { continue }

                var notes: [String] = []
                var selectable = true
                if !size.forbiddenMatches.isEmpty {
                    selectable = false
                    notes.append("This folder unexpectedly contains personal browsing data, so it is excluded.")
                }
                if running { notes.append("\(browser.name) is running. Quit it before cleaning — Halcyon will not close it for you.") }
                let item = ScanItem(path: candidate.path, info: info, size: size.logicalBytes, allocatedSize: size.allocatedBytes,
                                    fileCount: size.fileCount, modified: size.newestModification, category: .browserCache,
                                    group: browser.id, relatedApp: browser.bundleIdentifiers.first,
                                    reason: "\(candidate.label) of \(browser.name). Pages load a little slower the first time after cleaning. Cookies, history, passwords and sessions are not affected.",
                                    safety: running ? .review : .safe, protectionContext: .browserCache, notes: notes,
                                    isSelectable: selectable)
                items.append(item)
                found += 1
                foundBytes += item.size
            }
            statuses.append(BrowserStatus(browser: browser, isRunning: running, deniedLocations: denied))
            groups.append(ScanGroup(id: browser.id, title: browser.name, subtitle: running ? "Running" : nil, items: items))
        }

        throttle?.report(ScanProgress(phase: "Finished", inspected: inspected, found: found, foundBytes: foundBytes, fraction: 1), force: true)
        let module = ModuleScanResult(category: .browserCache, groups: groups, inspectedCount: inspected,
                                      inaccessibleLocations: inaccessible, startedAt: started)
        return BrowserScanResult(module: module, browsers: statuses)
    }
}
