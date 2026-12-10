import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public enum PathUtilities {
    /// Lexically removes duplicate slashes, trailing slashes and `.`/`..` components without
    /// touching the disk. (Deliberately not `NSString.standardizingPath`, which consults the file
    /// system and silently strips `/private` on macOS.)
    public static func normalize(_ path: String) -> String {
        guard !path.isEmpty else { return path }
        let isAbsolute = path.hasPrefix("/")
        var parts: [Substring] = []
        for component in path.split(separator: "/", omittingEmptySubsequences: true) {
            if component == "." { continue }
            if component == ".." {
                if let last = parts.last, last != ".." { parts.removeLast() } else if !isAbsolute { parts.append(component) }
                continue
            }
            parts.append(component)
        }
        let joined = parts.joined(separator: "/")
        if isAbsolute { return "/" + joined }
        return joined.isEmpty ? "." : joined
    }

    /// `realpath(3)` — resolves every symbolic link in the path. Returns nil if any part is missing.
    public static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// Canonical form of a path whose *final* component must not be resolved
    /// (because it may itself be a symbolic link we must not follow).
    /// The parent directory is fully resolved; the last component is appended verbatim.
    public static func canonicalLocation(of path: String) -> String? {
        let normalized = normalize(path)
        let parent = (normalized as NSString).deletingLastPathComponent
        let name = (normalized as NSString).lastPathComponent
        guard !name.isEmpty, let resolvedParent = realPath(parent.isEmpty ? "/" : parent) else { return nil }
        return resolvedParent == "/" ? "/" + name : resolvedParent + "/" + name
    }

    /// True when `path` equals `ancestor` or lives somewhere beneath it.
    public static func isPath(_ path: String, inside ancestor: String) -> Bool {
        let p = normalize(path)
        let a = normalize(ancestor)
        if a == "/" { return true }
        return p == a || p.hasPrefix(a + "/")
    }

    public static func join(_ base: String, _ components: String...) -> String {
        components.reduce(base) { ($0 as NSString).appendingPathComponent($1) }
    }

    public static func lastComponent(_ path: String) -> String {
        (path as NSString).lastPathComponent
    }

    public static func pathExtension(_ path: String) -> String {
        (path as NSString).pathExtension.lowercased()
    }

    /// Splits a path into its components, ignoring the leading "/".
    public static func components(_ path: String) -> [String] {
        normalize(path).split(separator: "/", omittingEmptySubsequences: true).map(String.init)
    }

    /// Paths beginning with the user's home are shown with "~" to keep lists readable.
    public static func abbreviatingHome(_ path: String, home: String) -> String {
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }
}

/// Well-known locations, injectable so tests can point everything at a temporary sandbox.
public struct SystemLocations: Sendable, Hashable {
    public var home: String
    public var temporaryDirectory: String
    /// Folder where Halcyon keeps its own data (history, quarantine). Always protected from cleanup rules.
    public var appSupport: String

    public init(home: String, temporaryDirectory: String, appSupport: String) {
        self.home = PathUtilities.normalize(home)
        self.temporaryDirectory = PathUtilities.normalize(temporaryDirectory)
        self.appSupport = PathUtilities.normalize(appSupport)
    }

    /// The real locations for the current user. Paths are canonicalised (`/var` → `/private/var` on macOS).
    public static var current: SystemLocations {
        let home = PathUtilities.realPath(NSHomeDirectory()) ?? NSHomeDirectory()
        let tmp = PathUtilities.realPath(NSTemporaryDirectory()) ?? NSTemporaryDirectory()
        let support = PathUtilities.join(home, "Library", "Application Support", "Halcyon")
        return SystemLocations(home: home, temporaryDirectory: tmp, appSupport: support)
    }

    public func library(_ components: String...) -> String {
        components.reduce(PathUtilities.join(home, "Library")) { ($0 as NSString).appendingPathComponent($1) }
    }

    public func inHome(_ components: String...) -> String {
        components.reduce(home) { ($0 as NSString).appendingPathComponent($1) }
    }

    public var quarantineDirectory: String { PathUtilities.join(appSupport, "Quarantine") }

    /// Halcyon's own ClamAV signature folder.
    public var signatureDirectory: String { PathUtilities.join(appSupport, "ClamAV", "database") }
}
