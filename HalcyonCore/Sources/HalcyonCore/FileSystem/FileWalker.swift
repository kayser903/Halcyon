import Foundation

/// File-package extensions. The walker treats these directories as opaque units
/// (like Finder does) and never descends into them unless asked to.
public enum PackageExtensions {
    public static let all: Set<String> = [
        "app", "bundle", "framework", "plugin", "kext", "appex", "xpc", "prefpane", "qlgenerator", "mdimporter", "saver",
        "photoslibrary", "photolibrary", "migratedphotolibrary", "aplibrary", "musiclibrary", "tvlibrary", "imovielibrary",
        "fcpbundle", "logicx", "band", "garageband",
        "xcarchive", "xcodeproj", "xcworkspace", "playground", "xcassets", "docc",
        "pvm", "vmwarevm", "utm", "vbox-extpack",
        "sparsebundle", "backupbundle",
        "rtfd", "pages", "numbers", "key", "scptd", "lproj-pack",
    ]

    public static func isPackage(name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        return !ext.isEmpty && all.contains(ext)
    }
}

public struct WalkOptions: Sendable {
    /// Skip files and folders whose name starts with ".".
    public var skipHiddenItems: Bool = false
    /// Descend into package directories (.app, .photoslibrary …).
    public var descendIntoPackages: Bool = false
    /// Do not cross onto a different volume than the root's.
    public var stayOnRootDevice: Bool = true
    /// Absolute paths that are never entered or reported.
    public var excludedPaths: [String] = []

    public init(skipHiddenItems: Bool = false, descendIntoPackages: Bool = false, stayOnRootDevice: Bool = true, excludedPaths: [String] = []) {
        self.skipHiddenItems = skipHiddenItems
        self.descendIntoPackages = descendIntoPackages
        self.stayOnRootDevice = stayOnRootDevice
        self.excludedPaths = excludedPaths.map(PathUtilities.normalize)
    }
}

public struct WalkEntry: Sendable {
    public let path: String
    public let name: String
    public let info: FileInfo
    /// 0 for direct children of the root.
    public let depth: Int
    public let isPackage: Bool
}

public enum WalkDecision: Sendable {
    case descend
    case skipChildren
}

public struct WalkStatistics: Sendable {
    public var visited: Int = 0
    /// Directories macOS refused to list (TCC, POSIX permissions…).
    public var inaccessibleDirectories: [String] = []
    public init() {}
}

/// A depth-first, read-only directory walker built on `lstat(2)`.
///
/// Guarantees:
/// * Symbolic links are reported as links and **never followed**.
/// * Packages are opaque unless `descendIntoPackages` is set.
/// * Other volumes mounted below the root are skipped when `stayOnRootDevice` is set.
/// * Unreadable directories are recorded and skipped, never fatal.
/// * Cancellation is checked regularly via `Task.checkCancellation()`.
public struct FileWalker: Sendable {
    public var options: WalkOptions

    public init(options: WalkOptions = WalkOptions()) {
        self.options = options
    }

    /// Walks `root`. The visitor is called for every entry below the root (not for the root itself).
    /// For directories, its return value decides whether the walker enters them.
    @discardableResult
    public func walk(root: String, visit: (WalkEntry) throws -> WalkDecision) throws -> WalkStatistics {
        var stats = WalkStatistics()
        let rootPath = PathUtilities.normalize(root)
        guard let rootInfo = FileInfo.readIfPresent(atPath: rootPath), rootInfo.isDirectory else {
            return stats
        }
        let rootDevice = rootInfo.identity.device
        var stack: [(path: String, depth: Int)] = [(rootPath, 0)]
        var visitedDirectories: Set<FileIdentity> = [rootInfo.identity]

        while let next = stack.popLast() {
            let directory = next.path
            let depth = next.depth
            let names: [String]
            do {
                names = try FileManager.default.contentsOfDirectory(atPath: directory)
            } catch {
                stats.inaccessibleDirectories.append(directory)
                continue
            }
            for name in names.sorted() {
                stats.visited += 1
                if stats.visited % 256 == 0 { try Task.checkCancellation() }
                if options.skipHiddenItems && name.hasPrefix(".") { continue }

                let path = directory == "/" ? "/" + name : directory + "/" + name
                if isExcluded(path) { continue }
                guard let info = FileInfo.readIfPresent(atPath: path) else { continue }

                let isPackage = info.isDirectory && PackageExtensions.isPackage(name: name)
                let entry = WalkEntry(path: path, name: name, info: info, depth: depth, isPackage: isPackage)
                let decision = try visit(entry)

                guard info.isDirectory, decision == .descend else { continue }
                if isPackage && !options.descendIntoPackages { continue }
                if options.stayOnRootDevice && info.identity.device != rootDevice { continue }
                // Protects against hard-linked directory loops (possible on HFS+ Time Machine volumes).
                guard visitedDirectories.insert(info.identity).inserted else { continue }
                stack.append((path, depth + 1))
            }
        }
        return stats
    }

    private func isExcluded(_ path: String) -> Bool {
        options.excludedPaths.contains { PathUtilities.isPath(path, inside: $0) }
    }
}

/// Totals for a directory tree.
public struct DirectorySize: Sendable, Hashable {
    public var logicalBytes: Int64 = 0
    public var allocatedBytes: Int64 = 0
    public var fileCount: Int = 0
    public var newestModification: Date?
    public var inaccessibleDirectories: Int = 0
    /// Names inside the tree that matched the caller's "forbidden" list.
    public var forbiddenMatches: [String] = []
    public init() {}
}

public enum DirectorySizer {
    /// Recursively measures `path` (a file or a directory), never following links,
    /// descending into packages so that their full size is counted.
    public static func measure(_ path: String, forbiddenNames: Set<String> = []) throws -> DirectorySize {
        var total = DirectorySize()
        guard let info = FileInfo.readIfPresent(atPath: path) else { return total }
        if !info.isDirectory {
            total.logicalBytes = info.size
            total.allocatedBytes = info.allocatedSize
            total.fileCount = info.isRegularFile ? 1 : 0
            total.newestModification = info.modificationDate
            return total
        }
        total.newestModification = info.modificationDate
        let walker = FileWalker(options: WalkOptions(descendIntoPackages: true, stayOnRootDevice: true))
        let stats = try walker.walk(root: path) { entry in
            if !forbiddenNames.isEmpty && forbiddenNames.contains(entry.name) {
                total.forbiddenMatches.append(entry.path)
            }
            if entry.info.isRegularFile {
                total.logicalBytes += entry.info.size
                total.allocatedBytes += entry.info.allocatedSize
                total.fileCount += 1
            }
            if let newest = total.newestModification {
                if entry.info.modificationDate > newest { total.newestModification = entry.info.modificationDate }
            } else {
                total.newestModification = entry.info.modificationDate
            }
            return .descend
        }
        total.inaccessibleDirectories = stats.inaccessibleDirectories.count
        return total
    }
}
