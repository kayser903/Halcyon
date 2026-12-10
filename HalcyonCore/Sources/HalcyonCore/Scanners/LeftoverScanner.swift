import Foundation

/// Finds support files whose bundle identifier no longer matches an installed application.
///
/// Conservative by design: only reverse-DNS names in documented support locations are considered,
/// Apple identifiers are ignored, names that are a prefix/extension of an installed app's identifier
/// (helpers, extensions, vendor-wide preferences) are ignored, and nothing is pre-selected.
public struct LeftoverScanner: Sendable {
    public let locations: SystemLocations
    public let policy: ProtectedPathPolicy
    public let installedBundleIDs: Set<String>
    /// Extra check (LaunchServices on macOS) for identifiers that are installed elsewhere.
    public let isKnownToSystem: @Sendable (String) -> Bool
    public let runningBundleIDs: Set<String>

    public init(locations: SystemLocations, policy: ProtectedPathPolicy, installedBundleIDs: Set<String>,
                runningBundleIDs: Set<String> = [], isKnownToSystem: @escaping @Sendable (String) -> Bool = { _ in false }) {
        self.locations = locations
        self.policy = policy
        self.installedBundleIDs = Set(installedBundleIDs.map { $0.lowercased() })
        self.runningBundleIDs = Set(runningBundleIDs.map { $0.lowercased() })
        self.isKnownToSystem = isKnownToSystem
    }

    static let scannedLocations: [(relative: String, strip: [String], describe: String)] = [
        ("Library/Application Support", [], "App data folder"),
        ("Library/Caches", [], "Cache folder"),
        ("Library/Preferences", [".plist"], "Preferences file"),
        ("Library/Saved Application State", [".savedState"], "Saved window state"),
        ("Library/Containers", [], "Sandbox container"),
        ("Library/Logs", [], "Log folder"),
        ("Library/HTTPStorages", [".binarycookies"], "Network storage"),
        ("Library/WebKit", [], "Web content data"),
        ("Library/Application Scripts", [], "App scripts folder"),
        ("Library/LaunchAgents", [".plist"], "Launch agent"),
    ]

    public func scan(progress: ProgressHandler? = nil) async throws -> ModuleScanResult {
        let started = Date()
        let throttle = progress.map { ProgressThrottle(handler: $0) }
        var byApp: [String: [ScanItem]] = [:]
        var inspected = 0
        var found = 0
        var foundBytes: Int64 = 0
        var inaccessible: [String] = []

        for location in Self.scannedLocations {
            try Task.checkCancellation()
            let folder = PathUtilities.join(locations.home, location.relative)
            let names: [String]
            do { names = try FileManager.default.contentsOfDirectory(atPath: folder) } catch {
                if FileInfo.readIfPresent(atPath: folder) != nil { inaccessible.append(folder) }
                continue
            }
            for name in names.sorted() {
                inspected += 1
                var identifier = name
                for suffix in location.strip where identifier.hasSuffix(suffix) { identifier = String(identifier.dropLast(suffix.count)) }
                guard let owner = orphanedIdentifier(identifier) else { continue }

                let path = PathUtilities.join(folder, name)
                guard let info = FileInfo.readIfPresent(atPath: path), !info.isSymlink else { continue }
                let verdict = policy.evaluate(path, context: .leftover)
                guard !verdict.isBlocked else { continue }
                throttle?.report(ScanProgress(phase: "Checking \(location.relative)", inspected: inspected, found: found, foundBytes: foundBytes, currentLocation: path))
                let size = try DirectorySizer.measure(path)
                // Containers and preference domains are also created by plug-ins, agents and command-line
                // tools that are not .app bundles, so they get medium confidence.
                let mediumLocations = ["Library/Containers", "Library/Preferences", "Library/LaunchAgents"]
                let confidence: OwnershipConfidence = mediumLocations.contains(location.relative) ? .medium : .high
                var notes = verdict.message.map { [$0] } ?? []
                if location.relative.hasSuffix("LaunchAgents") {
                    notes.append("A launch agent may still be loaded until you log out or restart.")
                }
                let item = ScanItem(path: path, info: info, size: size.logicalBytes, allocatedSize: size.allocatedBytes, fileCount: size.fileCount,
                                    modified: size.newestModification, category: .leftovers, group: owner, relatedApp: owner,
                                    reason: "\(location.describe) named after “\(owner)”, which does not match any installed application.",
                                    safety: location.relative.hasSuffix("Caches") || location.relative.hasSuffix("Saved Application State") ? .review : .caution,
                                    confidence: confidence, protectionContext: .leftover, notes: notes, suggestedSelection: false)
                byApp[owner, default: []].append(item)
                found += 1
                foundBytes += item.size
            }
        }
        throttle?.report(ScanProgress(phase: "Finished", inspected: inspected, found: found, foundBytes: foundBytes, fraction: 1), force: true)
        let groups = byApp.map { owner, items in ScanGroup(id: owner, title: owner, subtitle: "Suspected leftovers", items: items) }
        return ModuleScanResult(category: .leftovers, groups: groups, inspectedCount: inspected, inaccessibleLocations: inaccessible, startedAt: started)
    }

    /// Returns the identifier if it looks like an app's bundle id that no installed app owns.
    func orphanedIdentifier(_ identifier: String) -> String? {
        guard JunkRuleCatalog.looksLikeBundleIdentifier(identifier) else { return nil }
        let lower = identifier.lowercased()
        if lower.hasPrefix("com.apple.") || lower.hasPrefix("group.com.apple.") || lower.hasPrefix("app.halcyon") { return nil }
        if installedBundleIDs.contains(lower) || runningBundleIDs.contains(lower) { return nil }
        // Helpers / extensions (installed "com.a.app" owns "com.a.app.helper") and
        // vendor-wide domains (installed "com.a.app.pro" uses "com.a.app").
        for installed in installedBundleIDs where lower.hasPrefix(installed + ".") || installed.hasPrefix(lower + ".") {
            return nil
        }
        if isKnownToSystem(identifier) { return nil }
        return identifier
    }
}
