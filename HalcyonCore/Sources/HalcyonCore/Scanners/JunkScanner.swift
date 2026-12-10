import Foundation

/// Scans the allowlisted junk and cache rules. Strictly read-only.
public struct JunkScanner: Sendable {
    public let category: ScanCategory
    public let rules: [JunkRule]
    public let policy: ProtectedPathPolicy
    /// Bundle identifiers of apps running right now (their caches are not pre-selected).
    public let runningBundleIDs: Set<String>
    public let now: Date

    public init(category: ScanCategory, locations: SystemLocations, policy: ProtectedPathPolicy,
                runningBundleIDs: Set<String> = [], rules: [JunkRule]? = nil, now: Date = Date()) {
        self.category = category
        self.rules = (rules ?? JunkRuleCatalog.rules(for: locations)).filter { $0.category == category }
        self.policy = policy
        self.runningBundleIDs = runningBundleIDs
        self.now = now
    }

    public func scan(progress: ProgressHandler? = nil) async throws -> ModuleScanResult {
        let started = Date()
        let throttle = progress.map { ProgressThrottle(handler: $0) }
        var itemsByGroup: [String: (title: String, subtitle: String?, items: [ScanItem])] = [:]
        var inspected = 0
        var found = 0
        var foundBytes: Int64 = 0
        var inaccessible: [String] = []
        var warnings: [String] = []

        func add(_ item: ScanItem, groupID: String, title: String, subtitle: String?) {
            itemsByGroup[groupID, default: (title: title, subtitle: subtitle, items: [])].items.append(item)
            found += 1
            foundBytes += item.size
        }

        for rule in rules {
            try Task.checkCancellation()
            let root = PathUtilities.realPath(rule.root) ?? rule.root
            guard let rootInfo = FileInfo.readIfPresent(atPath: root) else { continue }
            throttle?.report(ScanProgress(phase: rule.groupTitle, inspected: inspected, found: found, foundBytes: foundBytes, currentLocation: root), force: true)

            switch rule.mode {
            case .rootAsItem:
                guard rootInfo.isDirectory else { continue }
                let size = try DirectorySizer.measure(root)
                inspected += size.fileCount
                guard size.logicalBytes > 0, let item = makeItem(path: root, info: rootInfo, size: size, rule: rule, appName: nil) else { continue }
                add(item, groupID: rule.groupTitle, title: rule.groupTitle, subtitle: nil)

            case .eachChild:
                guard rootInfo.isDirectory else { continue }
                let children: [String]
                do {
                    children = try FileManager.default.contentsOfDirectory(atPath: root)
                } catch {
                    inaccessible.append(root)
                    continue
                }
                for name in children.sorted() where !rule.excludedNames.contains(name) && !name.hasPrefix(".") {
                    try Task.checkCancellation()
                    let path = root + "/" + name
                    guard let info = FileInfo.readIfPresent(atPath: path), !info.isSymlink else { continue }
                    if rule.classifiesAppCaches && name.hasPrefix("com.apple.") { continue }
                    let size = try DirectorySizer.measure(path)
                    inspected += max(size.fileCount, 1)
                    throttle?.report(ScanProgress(phase: rule.groupTitle, inspected: inspected, found: found, foundBytes: foundBytes, currentLocation: path))
                    guard size.logicalBytes > 0 else { continue }
                    if size.inaccessibleDirectories > 0 { warnings.append("Part of \(name) could not be measured.") }
                    if rule.classifiesAppCaches {
                        guard let item = makeAppCacheItem(path: path, name: name, info: info, size: size, rule: rule) else { continue }
                        add(item, groupID: rule.id + ":" + name, title: displayName(forCacheFolder: name), subtitle: name)
                    } else {
                        guard let item = makeItem(path: path, info: info, size: size, rule: rule, appName: nil) else { continue }
                        add(item, groupID: rule.groupTitle, title: rule.groupTitle, subtitle: nil)
                    }
                }

            case .filesRecursive(let extensions):
                let cutoff = now.addingTimeInterval(-Double(rule.minimumAgeDays) * 86_400)
                let walker = FileWalker(options: WalkOptions(skipHiddenItems: true, descendIntoPackages: false, stayOnRootDevice: true))
                let stats = try walker.walk(root: root) { entry in
                    inspected += 1
                    if entry.depth == 0 && rule.excludedNames.contains(entry.name) { return .skipChildren }
                    if entry.info.isDirectory { return entry.isPackage ? .skipChildren : .descend }
                    guard entry.info.isRegularFile else { return .skipChildren }
                    if let extensions, !extensions.contains(PathUtilities.pathExtension(entry.name)) { return .skipChildren }
                    guard entry.info.modificationDate < cutoff, entry.info.ownerUID == currentUserID else { return .skipChildren }
                    if let item = makeItem(path: entry.path, info: entry.info, size: nil, rule: rule, appName: nil) {
                        add(item, groupID: rule.groupTitle, title: rule.groupTitle, subtitle: nil)
                    }
                    throttle?.report(ScanProgress(phase: rule.groupTitle, inspected: inspected, found: found, foundBytes: foundBytes, currentLocation: entry.path))
                    return .skipChildren
                }
                inaccessible.append(contentsOf: stats.inaccessibleDirectories)
            }
        }

        throttle?.report(ScanProgress(phase: "Finished", inspected: inspected, found: found, foundBytes: foundBytes, fraction: 1), force: true)
        let groups = itemsByGroup.map { key, value in ScanGroup(id: key, title: value.title, subtitle: value.subtitle, items: value.items) }
        return ModuleScanResult(category: category, groups: groups, inspectedCount: inspected,
                                inaccessibleLocations: inaccessible, warnings: warnings, startedAt: started)
    }

    // MARK: Item construction

    private func makeItem(path: String, info: FileInfo, size: DirectorySize?, rule: JunkRule, appName: String?) -> ScanItem? {
        let verdict = policy.evaluate(path, context: .automaticRule)
        guard !verdict.isBlocked else { return nil }
        return ScanItem(path: path, info: info,
                        size: size?.logicalBytes, allocatedSize: size?.allocatedBytes, fileCount: size?.fileCount ?? 1,
                        modified: size?.newestModification,
                        category: rule.category, group: rule.groupTitle, relatedApp: appName,
                        reason: rule.reason, safety: rule.safety, protectionContext: .automaticRule,
                        notes: verdict.message.map { [$0] } ?? [])
    }

    private func makeAppCacheItem(path: String, name: String, info: FileInfo, size: DirectorySize, rule: JunkRule) -> ScanItem? {
        let verdict = policy.evaluate(path, context: .automaticRule)
        guard !verdict.isBlocked else { return nil }
        let isBundleID = JunkRuleCatalog.looksLikeBundleIdentifier(name)
        var notes: [String] = []
        var safety = rule.safety
        var confidence = OwnershipConfidence.high
        var reason = rule.reason
        if !isBundleID {
            // Named caches (e.g. "Homebrew", "pip") are fine by contract but we can't tie them to an app.
            safety = .review
            confidence = .medium
            reason += " The owning app could not be identified from the folder name."
        }
        if isBundleID && runningBundleIDs.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            safety = .review
            notes.append("The app is running. Quit it before cleaning, or it may recreate or still be using this cache.")
        }
        return ScanItem(path: path, info: info, size: size.logicalBytes, allocatedSize: size.allocatedBytes, fileCount: size.fileCount,
                        modified: size.newestModification, category: rule.category, group: name,
                        relatedApp: isBundleID ? name : nil, reason: reason, safety: safety, confidence: confidence,
                        protectionContext: .automaticRule, notes: notes)
    }

    /// "com.spotify.client" → "spotify client"-ish label; the UI replaces it with the real app name when it can.
    private func displayName(forCacheFolder name: String) -> String {
        guard JunkRuleCatalog.looksLikeBundleIdentifier(name) else { return name }
        let parts = name.split(separator: ".").map(String.init)
        return parts.dropFirst().joined(separator: " ").capitalized
    }
}
