import Foundation

/// Who proposed a target. The same path can be fine for one workflow and off-limits for another:
/// a large video in ~/Movies may be trashed when the user picks it by hand, but no automatic rule
/// may ever propose it.
public enum ProtectionContext: String, Codable, Sendable {
    /// Proposed by an allowlisted junk / cache rule.
    case automaticRule
    /// Proposed by the browser-cache catalogue.
    case browserCache
    /// A file the user found and selected explicitly (large files, duplicates).
    case userChosenFile
    /// A target in the reviewed uninstall workflow.
    case uninstaller
    /// A suspected leftover of an uninstalled app.
    case leftover
}

public enum ProtectionVerdict: Equatable, Sendable {
    case allowed
    case allowedWithWarning(String)
    case blocked(String)

    public var isBlocked: Bool { if case .blocked = self { true } else { false } }
    public var message: String? {
        switch self {
        case .allowed: nil
        case .allowedWithWarning(let m), .blocked(let m): m
        }
    }
}

/// The single, auditable gatekeeper for every path the app might modify.
///
/// It is consulted twice: when a scanner builds a finding, and again by `CleanupService`
/// immediately before the item is moved to the Trash. The lists below are deliberately
/// explicit so they can be reviewed and unit-tested (see `ProtectedPathPolicyTests`).
public struct ProtectedPathPolicy: Sendable {
    public let locations: SystemLocations
    /// Extra user exclusions from Settings; treated exactly like the built-in denylist.
    public let userExclusions: [String]

    public init(locations: SystemLocations, userExclusions: [String] = []) {
        self.locations = locations
        self.userExclusions = userExclusions.map(PathUtilities.normalize)
    }

    // MARK: Denylists

    /// Never touched in any context.
    static let systemPrefixes: [String] = [
        "/System", "/usr", "/bin", "/sbin", "/etc", "/private/etc", "/var/db", "/private/var/db",
        "/Library/Apple", "/Library/Keychains", "/Library/Security", "/Library/SystemMigration",
        "/cores", "/dev", "/opt", "/Applications/Utilities",
    ]

    /// File extensions of password databases and keychains.
    static let secretExtensions: Set<String> = ["keychain", "keychain-db", "kdbx", "kdb", "opvault", "agilekeychain", "1pif", "1pux", "pem", "p12", "pfx", "key", "ovpn"]

    /// Packages / folders whose *contents* belong to another app's database or a backup.
    static let libraryExtensions: Set<String> = ["photoslibrary", "photolibrary", "migratedphotolibrary", "aplibrary", "musiclibrary", "tvlibrary", "imovielibrary", "backupbundle", "fcpbundle", "logicx"]

    static let virtualMachineExtensions: Set<String> = ["pvm", "vmwarevm", "utm", "vbox", "vdi", "vmdk", "vhd", "vhdx", "qcow2"]

    /// Names that identify personal browser / app data. Never inside an automatic cleanup target.
    public static let personalDataNames: Set<String> = [
        "Cookies", "Cookies-journal", "History", "History-journal", "Login Data", "Login Data-journal", "Web Data",
        "Bookmarks", "Bookmarks.bak", "Local Storage", "IndexedDB", "Session Storage", "Sessions", "Current Session",
        "Last Session", "Extensions", "Extension State", "Preferences", "Secure Preferences", "Favicons", "Top Sites",
        "places.sqlite", "cookies.sqlite", "logins.json", "key4.db", "key3.db", "formhistory.sqlite", "cert9.db",
        "permissions.sqlite", "sessionstore.jsonlz4", "sessionstore-backups", "storage", "Cookies.binarycookies",
        "LocalStorage", "Databases", "WebsiteData", "History.db", "History.db-wal", "History.db-shm",
    ]

    // MARK: Evaluation

    public func evaluate(_ rawPath: String, context: ProtectionContext) -> ProtectionVerdict {
        let path = PathUtilities.normalize(rawPath)
        let home = locations.home
        let components = PathUtilities.components(path)
        let lowerComponents = components.map { $0.lowercased() }
        let ext = PathUtilities.pathExtension(path)

        // 1. Structural locations: roots, the home folder and its standard folders themselves.
        let roots: [String] = ["/", "/Applications", "/Users", "/Users/Shared", "/Volumes", "/Library", "/private", "/var", "/tmp",
                               "/private/tmp", "/private/var", "/System/Volumes/Data", home, locations.temporaryDirectory]
        let homeFolders: [String] = ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Library", "Applications", "Public", ".Trash"]
            .map { home + "/" + $0 }
        let libraryFolders: [String] = ["Caches", "Logs", "Application Support", "Preferences", "Containers", "Group Containers",
                                        "LaunchAgents", "Saved Application State", "Developer", "Logs/DiagnosticReports"]
            .map { home + "/Library/" + $0 }
        var structural = Set<String>(roots)
        structural.formUnion(homeFolders)
        structural.formUnion(libraryFolders)
        if structural.contains(path) {
            return .blocked("This is a structural macOS folder and can never be removed.")
        }
        if components.count <= 1 {
            return .blocked("Top-level volume items are never modified.")
        }

        // 2. Operating system.
        for prefix in Self.systemPrefixes where PathUtilities.isPath(path, inside: prefix) {
            return .blocked("Protected operating-system location (\(prefix)).")
        }

        // 3. Halcyon's own data (history, quarantine) is managed only by dedicated services.
        if PathUtilities.isPath(path, inside: locations.appSupport) {
            return .blocked("Halcyon's own data is managed from its Quarantine and History screens.")
        }

        // 4. Other users.
        if PathUtilities.isPath(path, inside: "/Users") && !PathUtilities.isPath(path, inside: home) {
            return .blocked("This item belongs to another user account.")
        }

        // 5. Secrets and credentials.
        let secretFolders = [home + "/.ssh", home + "/.gnupg", home + "/.aws", home + "/.kube", home + "/.docker", home + "/Library/Keychains",
                             home + "/Library/Application Support/1Password", home + "/Library/Group Containers/2BUA8C4S2C.com.1password"]
        if secretFolders.contains(where: { PathUtilities.isPath(path, inside: $0) }) || Self.secretExtensions.contains(ext) {
            return .blocked("Keys, keychains and password databases are always protected.")
        }

        // 6. Repositories, libraries, backups.
        if lowerComponents.contains(".git") || lowerComponents.contains(".svn") || lowerComponents.contains(".hg") {
            return .blocked("Version-control data is always protected.")
        }
        if components.contains(where: { Self.libraryExtensions.contains(PathUtilities.pathExtension($0)) }) {
            return .blocked("Photo, music and media libraries are managed by their own apps.")
        }
        if components.contains("Backups.backupdb") || components.contains(".timemachine") || components.contains(".MobileBackups") ||
            PathUtilities.isPath(path, inside: home + "/Library/Application Support/MobileSync/Backup") {
            return .blocked("Backups are always protected.")
        }
        let personalMail = [home + "/Library/Mail", home + "/Library/Messages", home + "/Library/Calendars", home + "/Library/Safari",
                            home + "/Library/Accounts", home + "/Library/Cookies", home + "/Library/IdentityServices", home + "/Library/Suggestions",
                            home + "/Library/Mobile Documents/com~apple~CloudDocs/.Trash"]
        if personalMail.contains(where: { PathUtilities.isPath(path, inside: $0) }) && context != .browserCache && context != .uninstaller {
            return .blocked("Personal app data (Mail, Messages, Calendars, Safari) is never cleaned.")
        }

        // 7. User exclusions from Settings.
        if userExclusions.contains(where: { PathUtilities.isPath(path, inside: $0) }) {
            return .blocked("You excluded this location in Settings.")
        }

        // 8. Cloud-synchronised storage.
        let cloudRoots = [home + "/Library/Mobile Documents", home + "/Library/CloudStorage", home + "/Dropbox", home + "/OneDrive", home + "/Google Drive"]
        let isCloud = cloudRoots.contains { PathUtilities.isPath(path, inside: $0) }

        // 9. Context-specific rules.
        let isVirtualMachine = Self.virtualMachineExtensions.contains(ext) || components.contains("VirtualBox VMs") || components.contains("Parallels")
        let userContentFolders = ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public"].map { home + "/" + $0 }
        let inUserContent = userContentFolders.contains { PathUtilities.isPath(path, inside: $0) }

        switch context {
        case .automaticRule, .browserCache:
            if isCloud { return .blocked("Cloud-synchronised files are never cleaned automatically.") }
            if inUserContent { return .blocked("Automatic rules never touch your personal folders.") }
            if isVirtualMachine { return .blocked("Virtual machines are never cleaned automatically.") }
            if Self.personalDataNames.contains(PathUtilities.lastComponent(path)) {
                return .blocked("Personal browsing or app data is never part of cache cleanup.")
            }
            let containers = [home + "/Library/Containers", home + "/Library/Group Containers"]
            if containers.contains(where: { PathUtilities.isPath(path, inside: $0) }) {
                // Only the explicit Caches folder of a container may be proposed (e.g. Safari's).
                if context == .browserCache && components.contains("Caches") { return .allowed }
                return .blocked("App container data is never cleaned automatically.")
            }
            if PathUtilities.isPath(path, inside: home + "/Library/Application Support") {
                // Browser GPU/shader caches live in Application Support; nothing else there qualifies.
                let cacheNames: Set<String> = ["GPUCache", "GrShaderCache", "ShaderCache", "DawnCache", "DawnGraphiteCache", "DawnWebGPUCache", "Code Cache", "component_crx_cache", "startupCache"]
                if context == .browserCache && components.contains(where: { cacheNames.contains($0) }) { return .allowed }
                return .blocked("Application Support data is never cleaned automatically.")
            }
            return .allowed

        case .userChosenFile:
            if isCloud { return .allowedWithWarning("This file is synced with the cloud. Removing it may remove it from your other devices too.") }
            if isVirtualMachine { return .allowedWithWarning("This looks like a virtual machine. Make sure you no longer need it.") }
            if PathUtilities.isPath(path, inside: home + "/Library") {
                return .allowedWithWarning("This file is inside your Library folder and may be used by an app.")
            }
            return .allowed

        case .uninstaller, .leftover:
            if isCloud { return .blocked("Cloud-synchronised files are not removed by the uninstaller.") }
            if inUserContent { return .blocked("Files in your personal folders are not removed by the uninstaller.") }
            if PathUtilities.isPath(path, inside: home + "/Library/Group Containers") {
                return .allowedWithWarning("Group containers can be shared by several apps from the same developer.")
            }
            if PathUtilities.isPath(path, inside: home + "/Library/Containers") {
                return .allowedWithWarning("This container holds all data the app stored, including documents saved inside it.")
            }
            return .allowed
        }
    }
}
