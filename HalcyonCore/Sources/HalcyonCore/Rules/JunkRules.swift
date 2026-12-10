import Foundation

/// An allowlisted cleanup rule. Junk is only ever found through these rules —
/// nothing is treated as disposable merely because its folder is named "Cache" or "Temp".
///
/// The full catalogue is documented in Documentation/CleanupRules.md and unit-tested.
public struct JunkRule: Sendable, Identifiable, Hashable {
    public enum Mode: Sendable, Hashable {
        /// Every immediate child of `root` is one finding (e.g. ~/Library/Caches/<app>).
        case eachChild
        /// The root folder itself is one finding (e.g. ~/.npm/_cacache).
        case rootAsItem
        /// Regular files anywhere below root, optionally limited to some extensions.
        case filesRecursive(extensions: Set<String>?)
    }

    public let id: String
    public let category: ScanCategory
    public let groupTitle: String
    public let root: String
    public let mode: Mode
    public let minimumAgeDays: Int
    public let safety: SafetyLevel
    public let reason: String
    /// Child names (for .eachChild) or sub-folders (for .filesRecursive) that are skipped.
    public let excludedNames: Set<String>
    /// When true, children are classified as app caches (bundle-id naming, Apple exclusions, running apps).
    public let classifiesAppCaches: Bool

    public init(id: String, category: ScanCategory, groupTitle: String, root: String, mode: Mode, minimumAgeDays: Int = 0,
                safety: SafetyLevel, reason: String, excludedNames: Set<String> = [], classifiesAppCaches: Bool = false) {
        self.id = id
        self.category = category
        self.groupTitle = groupTitle
        self.root = root
        self.mode = mode
        self.minimumAgeDays = minimumAgeDays
        self.safety = safety
        self.reason = reason
        self.excludedNames = excludedNames
        self.classifiesAppCaches = classifiesAppCaches
    }
}

public enum JunkRuleCatalog {
    /// Caches that belong to browsers are handled by the Browser Cleanup module, never twice.
    public static let browserCacheFolderNames: Set<String> = [
        "Google", "com.google.Chrome", "Firefox", "Mozilla", "org.mozilla.firefox", "Microsoft Edge", "com.microsoft.edgemac",
        "BraveSoftware", "com.brave.Browser", "Vivaldi", "com.vivaldi.Vivaldi", "com.apple.Safari", "com.operasoftware.Opera",
        "company.thebrowser.Browser", "Arc",
    ]

    /// Apple caches not prefixed with com.apple that are managed by the system.
    public static let appleManagedCacheNames: Set<String> = [
        "CloudKit", "GeoServices", "FamilyCircle", "familycircled", "PassKit", "Metadata", "SiriTTS", "TemporaryItems", "Halcyon",
        "app.halcyon.mac",
    ]

    public static func rules(for locations: SystemLocations) -> [JunkRule] {
        let lib = { (parts: String) in PathUtilities.join(locations.home, "Library", parts) }
        return [
            JunkRule(
                id: "user-app-caches", category: .appCache, groupTitle: "Application Cache",
                root: lib("Caches"), mode: .eachChild, safety: .safe,
                reason: "Stored in ~/Library/Caches, which apps use only for data they can download or recreate.",
                excludedNames: browserCacheFolderNames.union(appleManagedCacheNames), classifiesAppCaches: true),

            JunkRule(
                id: "user-logs", category: .systemJunk, groupTitle: "User Logs",
                root: lib("Logs"), mode: .filesRecursive(extensions: nil), minimumAgeDays: 7, safety: .safe,
                reason: "Application log file not modified for more than 7 days. Apps create new logs as needed.",
                excludedNames: ["DiagnosticReports", "CoreSimulator", "Halcyon"]),

            JunkRule(
                id: "crash-reports", category: .systemJunk, groupTitle: "Crash & Diagnostic Reports",
                root: lib("Logs/DiagnosticReports"),
                mode: .filesRecursive(extensions: ["ips", "crash", "diag", "spin", "hang", "panic", "cpu_resource", "wakeups_resource", "diskwrites_resource"]),
                minimumAgeDays: 3, safety: .safe,
                reason: "Crash or diagnostic report older than 3 days. Only useful when reporting a specific problem."),

            JunkRule(
                id: "temporary-files", category: .systemJunk, groupTitle: "Old Temporary Files",
                root: locations.temporaryDirectory, mode: .filesRecursive(extensions: nil), minimumAgeDays: 7, safety: .review,
                reason: "Temporary file not modified for more than 7 days. Apps usually remove these themselves.",
                excludedNames: ["TemporaryItems", "app.halcyon.mac"]),

            JunkRule(
                id: "xcode-derived-data", category: .systemJunk, groupTitle: "Xcode Build Products",
                root: lib("Developer/Xcode/DerivedData"), mode: .eachChild, safety: .review,
                reason: "Intermediate build products. Xcode recreates them, but the next build will take longer."),

            JunkRule(
                id: "xcode-device-support", category: .systemJunk, groupTitle: "Xcode Device Support",
                root: lib("Developer/Xcode/iOS DeviceSupport"), mode: .eachChild, safety: .review,
                reason: "Debug symbols for one iOS version. Xcode downloads them again when a device with that version is connected."),

            JunkRule(
                id: "simulator-caches", category: .systemJunk, groupTitle: "Simulator Caches",
                root: lib("Developer/CoreSimulator/Caches"), mode: .eachChild, safety: .safe,
                reason: "Simulator cache data that is rebuilt automatically."),

            JunkRule(
                id: "npm-cache", category: .systemJunk, groupTitle: "Developer Package Caches",
                root: PathUtilities.join(locations.home, ".npm", "_cacache"), mode: .rootAsItem, safety: .review,
                reason: "npm download cache. Packages are downloaded again when needed."),

            JunkRule(
                id: "gradle-cache", category: .systemJunk, groupTitle: "Developer Package Caches",
                root: PathUtilities.join(locations.home, ".gradle", "caches"), mode: .rootAsItem, safety: .review,
                reason: "Gradle dependency and build cache. Gradle downloads dependencies again on the next build."),
        ]
    }

    /// Reverse-DNS names such as com.example.App.
    public static func looksLikeBundleIdentifier(_ name: String) -> Bool {
        let parts = name.split(separator: ".")
        guard parts.count >= 3 else { return false }
        return parts.allSatisfy { part in
            !part.isEmpty && part.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        }
    }
}
