import Foundation

/// Finds files (and opaque packages such as VM bundles) above a size threshold.
/// A large file is *never* classified as junk: every finding is `.caution` and never pre-selected.
public struct LargeFileScanner: Sendable {
    public let roots: [String]
    public let minimumSize: Int64
    public let includeHiddenItems: Bool
    public let policy: ProtectedPathPolicy

    public init(roots: [String], minimumSize: Int64, includeHiddenItems: Bool = false, policy: ProtectedPathPolicy) {
        self.roots = roots
        self.minimumSize = max(minimumSize, 1)
        self.includeHiddenItems = includeHiddenItems
        self.policy = policy
    }

    public func scan(progress: ProgressHandler? = nil) async throws -> ModuleScanResult {
        let started = Date()
        let throttle = progress.map { ProgressThrottle(handler: $0) }
        var byKind: [FileKind: [ScanItem]] = [:]
        var inspected = 0
        var found = 0
        var foundBytes: Int64 = 0
        var inaccessible: [String] = []
        var warnings: [String] = []
        var seen: Set<FileIdentity> = []

        for rawRoot in roots {
            try Task.checkCancellation()
            guard let root = PathUtilities.realPath(rawRoot) else {
                warnings.append("\(PathUtilities.lastComponent(rawRoot)) is not available.")
                continue
            }
            let walker = FileWalker(options: WalkOptions(skipHiddenItems: !includeHiddenItems, descendIntoPackages: false,
                                                         stayOnRootDevice: true, excludedPaths: policy.userExclusions))
            let stats = try walker.walk(root: root) { entry in
                inspected += 1
                throttle?.report(ScanProgress(phase: "Searching \(PathUtilities.lastComponent(root))", inspected: inspected,
                                              found: found, foundBytes: foundBytes, currentLocation: entry.path))
                if entry.info.isSymlink { return .skipChildren }
                if entry.name == ".Trash" || entry.name == ".git" { return .skipChildren }

                var size = entry.info.size
                var allocated = entry.info.allocatedSize
                var fileCount = 1
                var modified = entry.info.modificationDate
                if entry.info.isDirectory {
                    guard entry.isPackage else { return .descend }
                    let measured = try DirectorySizer.measure(entry.path)
                    size = measured.logicalBytes
                    allocated = measured.allocatedBytes
                    fileCount = measured.fileCount
                    modified = measured.newestModification ?? modified
                } else if !entry.info.isRegularFile {
                    return .skipChildren
                }
                guard size >= minimumSize, seen.insert(entry.info.identity).inserted else { return .skipChildren }

                let verdict = policy.evaluate(entry.path, context: .userChosenFile)
                let kind = entry.isPackage && PathUtilities.pathExtension(entry.path) == "app" ? FileKind.application : FileKind.classify(path: entry.path)
                var notes: [String] = []
                if let message = verdict.message { notes.append(message) }
                if kind == .application { notes.append("Use the Uninstaller to remove apps together with their support files.") }
                if entry.info.linkCount > 1 && entry.info.isRegularFile {
                    notes.append("This file has other hard links; moving it to the Trash may not free space.")
                }
                let item = ScanItem(path: entry.path, info: entry.info, size: size, allocatedSize: allocated, fileCount: fileCount,
                                    modified: modified, category: .largeFiles, group: kind.rawValue, relatedApp: nil,
                                    reason: "Larger than \(ByteFormatter.string(minimumSize)).",
                                    safety: verdict.isBlocked ? .protected : .caution,
                                    protectionContext: .userChosenFile, notes: notes,
                                    isSelectable: !verdict.isBlocked && kind != .application, suggestedSelection: false)
                byKind[kind, default: []].append(item)
                found += 1
                foundBytes += size
                return .skipChildren
            }
            inaccessible.append(contentsOf: stats.inaccessibleDirectories)
        }
        throttle?.report(ScanProgress(phase: "Finished", inspected: inspected, found: found, foundBytes: foundBytes, fraction: 1), force: true)
        let groups = byKind.map { kind, items in ScanGroup(id: kind.rawValue, title: kind.title, items: items) }
        return ModuleScanResult(category: .largeFiles, groups: groups, inspectedCount: inspected,
                                inaccessibleLocations: inaccessible, warnings: warnings, startedAt: started)
    }
}
