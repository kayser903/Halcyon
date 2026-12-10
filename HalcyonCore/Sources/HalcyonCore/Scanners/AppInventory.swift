import Foundation

public struct InstalledApp: Identifiable, Sendable, Hashable {
    public var id: String { path }
    public let path: String
    public let name: String
    public let bundleIdentifier: String?
    public let version: String?
    public let build: String?
    public let executableName: String?
    public let size: Int64
    public let isFromAppStore: Bool
    public let isAppleApp: Bool
    public let lastModified: Date?

    /// Apps that are part of macOS or signed by Apple are never offered for uninstall.
    public var canUninstall: Bool { !isAppleApp && bundleIdentifier != nil }
}

/// Lists installed application bundles by reading their Info.plist. Read-only.
public struct AppInventory: Sendable {
    public let searchRoots: [String]
    public let measureSizes: Bool

    public init(searchRoots: [String], measureSizes: Bool = true) {
        self.searchRoots = searchRoots
        self.measureSizes = measureSizes
    }

    public static func defaultRoots(locations: SystemLocations) -> [String] {
        ["/Applications", PathUtilities.join(locations.home, "Applications")]
    }

    public func scan(progress: ProgressHandler? = nil) async throws -> [InstalledApp] {
        let throttle = progress.map { ProgressThrottle(handler: $0) }
        var bundlePaths: [String] = []
        for root in searchRoots {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: root) else { continue }
            for name in names where !name.hasPrefix(".") {
                let path = PathUtilities.join(root, name)
                guard let info = FileInfo.readIfPresent(atPath: path), info.isDirectory else { continue }
                if PathUtilities.pathExtension(name) == "app" {
                    bundlePaths.append(path)
                } else if let nested = try? FileManager.default.contentsOfDirectory(atPath: path) {
                    // One level of vendor folders, e.g. /Applications/Adobe Photoshop 2025/.
                    for child in nested where PathUtilities.pathExtension(child) == "app" {
                        bundlePaths.append(PathUtilities.join(path, child))
                    }
                }
            }
        }

        var apps: [InstalledApp] = []
        for (index, path) in bundlePaths.enumerated() {
            try Task.checkCancellation()
            throttle?.report(ScanProgress(phase: "Reading applications", inspected: index + 1, found: apps.count, currentLocation: path,
                                          fraction: Double(index + 1) / Double(max(bundlePaths.count, 1))))
            if let app = try Self.readApp(at: path, measure: measureSizes) { apps.append(app) }
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public static func readApp(at path: String, measure: Bool) throws -> InstalledApp? {
        let plistPath = PathUtilities.join(path, "Contents", "Info.plist")
        let plist = (try? Data(contentsOf: URL(fileURLWithPath: plistPath)))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] } ?? [:]
        let bundleID = plist["CFBundleIdentifier"] as? String
        let fileName = (PathUtilities.lastComponent(path) as NSString).deletingPathExtension
        let name = (plist["CFBundleDisplayName"] as? String) ?? (plist["CFBundleName"] as? String) ?? fileName
        var size: Int64 = 0
        if measure { size = try DirectorySizer.measure(path).logicalBytes }
        let receipt = FileInfo.readIfPresent(atPath: PathUtilities.join(path, "Contents", "_MASReceipt", "receipt")) != nil
        return InstalledApp(
            path: path,
            name: name.isEmpty ? fileName : name,
            bundleIdentifier: bundleID,
            version: plist["CFBundleShortVersionString"] as? String,
            build: plist["CFBundleVersion"] as? String,
            executableName: plist["CFBundleExecutable"] as? String,
            size: size,
            isFromAppStore: receipt,
            isAppleApp: (bundleID?.hasPrefix("com.apple.") ?? false) || path.hasPrefix("/System/"),
            lastModified: FileInfo.readIfPresent(atPath: path)?.modificationDate
        )
    }
}
