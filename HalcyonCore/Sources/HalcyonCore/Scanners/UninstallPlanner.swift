import Foundation

/// Builds the reviewable list of removal targets for one application.
///
/// Support files are matched by **exact bundle identifier** in documented macOS locations
/// (high confidence). Folders matched only by the app's *name* are shown with medium confidence
/// and never pre-selected. Group containers are flagged as possibly shared. Nothing belonging to
/// another installed app is proposed.
public struct UninstallPlanner: Sendable {
    public let locations: SystemLocations
    public let policy: ProtectedPathPolicy
    /// All installed apps, used to avoid proposing files that another app also uses.
    public let installedApps: [InstalledApp]

    public init(locations: SystemLocations, policy: ProtectedPathPolicy, installedApps: [InstalledApp]) {
        self.locations = locations
        self.policy = policy
        self.installedApps = installedApps
    }

    struct Location {
        let relative: String
        let describe: String
        let safety: SafetyLevel
        let suffixes: [String]   // "" = folder named exactly the bundle id
    }

    static let bundleIDLocations: [Location] = [
        Location(relative: "Library/Application Support", describe: "App data and settings stored by the app.", safety: .caution, suffixes: [""]),
        Location(relative: "Library/Caches", describe: "Cached data the app can recreate.", safety: .safe, suffixes: [""]),
        Location(relative: "Library/Preferences", describe: "The app's preferences.", safety: .review, suffixes: [".plist"]),
        Location(relative: "Library/Saved Application State", describe: "Window positions restored at launch.", safety: .safe, suffixes: [".savedState"]),
        Location(relative: "Library/Containers", describe: "Sandbox container with everything the app stored, including documents saved inside it.", safety: .caution, suffixes: [""]),
        Location(relative: "Library/Application Scripts", describe: "Scripts the app is allowed to run.", safety: .review, suffixes: [""]),
        Location(relative: "Library/HTTPStorages", describe: "Network cookies and cache of the app.", safety: .review, suffixes: ["", ".binarycookies"]),
        Location(relative: "Library/WebKit", describe: "Web content data of the app.", safety: .review, suffixes: [""]),
        Location(relative: "Library/Logs", describe: "Log files written by the app.", safety: .safe, suffixes: [""]),
        Location(relative: "Library/Cookies", describe: "Cookies stored by the app.", safety: .review, suffixes: [".binarycookies"]),
    ]

    public func plan(for app: InstalledApp) throws -> [ScanGroup] {
        guard app.canUninstall, let bundleID = app.bundleIdentifier, let appInfo = FileInfo.readIfPresent(atPath: app.path) else { return [] }
        var bundleItems: [ScanItem] = []
        var support: [ScanItem] = []
        var possible: [ScanItem] = []

        // 1. The bundle itself.
        let bundleVerdict = policy.evaluate(app.path, context: .uninstaller)
        var bundleNotes = bundleVerdict.message.map { [$0] } ?? []
        if appInfo.ownerUID != currentUserID {
            bundleNotes.append("The app is owned by another account (often an installer). macOS may require an administrator to remove it; if so, drag it to the Trash in Finder.")
        }
        bundleItems.append(ScanItem(path: app.path, info: appInfo, size: app.size, fileCount: 1, kind: .package,
                                    category: .uninstaller, group: "Application", relatedApp: bundleID,
                                    reason: "The application itself.", safety: .review, protectionContext: .uninstaller,
                                    notes: bundleNotes, isSelectable: !bundleVerdict.isBlocked, suggestedSelection: false))

        // 2. Exact bundle-identifier matches.
        let otherIDs = Set(installedApps.compactMap(\.bundleIdentifier).filter { $0 != bundleID })
        for location in Self.bundleIDLocations {
            let folder = PathUtilities.join(locations.home, location.relative)
            for suffix in location.suffixes {
                let path = PathUtilities.join(folder, bundleID + suffix)
                if let item = try makeItem(path: path, bundleID: bundleID, reason: location.describe, safety: location.safety, confidence: .high, group: "Support Files") {
                    support.append(item)
                }
            }
        }
        // ByHost preferences and launch agents use "<bundleID>.<something>.plist".
        for relative in ["Library/Preferences/ByHost", "Library/LaunchAgents"] {
            let folder = PathUtilities.join(locations.home, relative)
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { continue }
            for name in names where name.hasPrefix(bundleID + ".") && name.hasSuffix(".plist") {
                let owner = String(name.dropLast(6))
                if otherIDs.contains(owner) { continue }
                let reason = relative.hasSuffix("LaunchAgents") ? "Launch agent that starts a background component of the app." : "Per-computer preferences of the app."
                if let item = try makeItem(path: PathUtilities.join(folder, name), bundleID: bundleID, reason: reason, safety: .review, confidence: .high, group: "Support Files") {
                    support.append(item)
                }
            }
        }
        // Group containers named "<TEAMID>.<bundleID>" or "group.<bundleID>".
        let groupFolder = PathUtilities.join(locations.home, "Library", "Group Containers")
        if let names = try? FileManager.default.contentsOfDirectory(atPath: groupFolder) {
            for name in names where name == "group." + bundleID || name.hasSuffix("." + bundleID) {
                if let item = try makeItem(path: PathUtilities.join(groupFolder, name), bundleID: bundleID,
                                           reason: "Shared container used by this app and possibly other apps from the same developer.",
                                           safety: .caution, confidence: .medium, group: "Possibly Shared") {
                    possible.append(item)
                }
            }
        }

        // 3. Name-only matches (medium confidence, never pre-selected).
        let appName = (PathUtilities.lastComponent(app.path) as NSString).deletingPathExtension
        let otherNames = Set(installedApps.filter { $0.path != app.path }.map { ($0.name) })
        if appName.count >= 3 && !otherNames.contains(appName) {
            for relative in ["Library/Application Support", "Library/Caches", "Library/Logs"] {
                let path = PathUtilities.join(locations.home, relative, appName)
                if let item = try makeItem(path: path, bundleID: bundleID,
                                           reason: "Folder with the same name as the app. Matched by name only, so check its contents first.",
                                           safety: .caution, confidence: .medium, group: "Possibly Related") {
                    possible.append(item)
                }
            }
        }

        return [
            ScanGroup(id: "bundle", title: "Application", items: bundleItems),
            ScanGroup(id: "support", title: "Support Files", subtitle: "Matched by bundle identifier", items: support),
            ScanGroup(id: "possible", title: "Possibly Related", subtitle: "Review before selecting", items: possible),
        ].filter { !$0.items.isEmpty }
    }

    private func makeItem(path: String, bundleID: String, reason: String, safety: SafetyLevel, confidence: OwnershipConfidence, group: String) throws -> ScanItem? {
        guard let info = FileInfo.readIfPresent(atPath: path), !info.isSymlink else { return nil }
        let verdict = policy.evaluate(path, context: .uninstaller)
        guard !verdict.isBlocked else { return nil }
        let size = try DirectorySizer.measure(path)
        return ScanItem(path: path, info: info, size: size.logicalBytes, allocatedSize: size.allocatedBytes, fileCount: size.fileCount,
                        modified: size.newestModification, category: .uninstaller, group: group, relatedApp: bundleID,
                        reason: reason, safety: safety, confidence: confidence, protectionContext: .uninstaller,
                        notes: verdict.message.map { [$0] } ?? [], suggestedSelection: confidence == .high && safety == .safe)
    }
}
