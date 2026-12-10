import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// One node of the storage map.
public struct DiskNode: Identifiable, Sendable, Hashable {
    public enum Kind: String, Sendable, Hashable { case directory, package, file, aggregate, inaccessible }

    public let id: String
    public let name: String
    public let path: String
    public let kind: Kind
    public let size: Int64
    public let fileCount: Int
    public let fileKind: FileKind
    public let children: [DiskNode]

    public var isExpandable: Bool { kind == .directory && !children.isEmpty }
}

public struct DiskAnalysis: Sendable {
    public let root: DiskNode
    /// Bytes by file family across the whole tree.
    public let byKind: [FileKind: Int64]
    public let inaccessibleCount: Int
    public let startedAt: Date
    public let finishedAt: Date
}

/// Builds a size tree of an authorised folder. Read-only.
///
/// Only *directories* and files above `leafThreshold` keep their own node; smaller files are
/// rolled into one "Smaller files" node per folder, keeping memory bounded on huge trees.
/// Packages are measured as a whole. Other volumes, APFS snapshots and purgeable space are
/// not visible to directory scanning — the UI states this explicitly.
public struct DiskAnalyzer: Sendable {
    public let root: String
    public let leafThreshold: Int64
    public let maxDetailDepth: Int
    public let maxChildrenPerFolder: Int

    public init(root: String, leafThreshold: Int64 = 10 * 1_048_576, maxDetailDepth: Int = 12, maxChildrenPerFolder: Int = 300) {
        self.root = root
        self.leafThreshold = leafThreshold
        self.maxDetailDepth = maxDetailDepth
        self.maxChildrenPerFolder = maxChildrenPerFolder
    }

    private final class Accumulator {
        var byKind: [FileKind: Int64] = [:]
        var visited = 0
        var inaccessible = 0
        let throttle: ProgressThrottle?
        let rootDevice: UInt64
        init(throttle: ProgressThrottle?, rootDevice: UInt64) {
            self.throttle = throttle
            self.rootDevice = rootDevice
        }
    }

    public func analyze(progress: ProgressHandler? = nil) async throws -> DiskAnalysis {
        let started = Date()
        let canonical = PathUtilities.realPath(root) ?? root
        guard let info = FileInfo.readIfPresent(atPath: canonical), info.isDirectory else {
            throw FileSystemError.posix(code: ENOENT, path: root)
        }
        let acc = Accumulator(throttle: progress.map { ProgressThrottle(handler: $0) }, rootDevice: info.identity.device)
        let node = try build(path: canonical, name: PathUtilities.lastComponent(canonical), depth: 0, acc: acc)
        acc.throttle?.report(ScanProgress(phase: "Finished", inspected: acc.visited, foundBytes: node.size, fraction: 1), force: true)
        return DiskAnalysis(root: node, byKind: acc.byKind, inaccessibleCount: acc.inaccessible, startedAt: started, finishedAt: Date())
    }

    private func build(path: String, name: String, depth: Int, acc: Accumulator) throws -> DiskNode {
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: path)
        } catch {
            acc.inaccessible += 1
            return DiskNode(id: path, name: name, path: path, kind: .inaccessible, size: 0, fileCount: 0, fileKind: .other, children: [])
        }
        var children: [DiskNode] = []
        var smallBytes: Int64 = 0
        var smallCount = 0
        var total: Int64 = 0
        var count = 0

        for child in names {
            acc.visited += 1
            if acc.visited % 256 == 0 {
                try Task.checkCancellation()
                acc.throttle?.report(ScanProgress(phase: "Measuring", inspected: acc.visited, currentLocation: path))
            }
            let childPath = path == "/" ? "/" + child : path + "/" + child
            guard let info = FileInfo.readIfPresent(atPath: childPath) else { continue }
            switch info.type {
            case .symlink, .other:
                continue
            case .regular:
                let kind = FileKind.classify(path: child)
                acc.byKind[kind, default: 0] += info.size
                total += info.size
                count += 1
                if info.size >= leafThreshold && depth < maxDetailDepth {
                    children.append(DiskNode(id: childPath, name: child, path: childPath, kind: .file, size: info.size, fileCount: 1, fileKind: kind, children: []))
                } else {
                    smallBytes += info.size
                    smallCount += 1
                }
            case .directory:
                if info.identity.device != acc.rootDevice { continue }
                if PackageExtensions.isPackage(name: child) {
                    let measured = try DirectorySizer.measure(childPath)
                    let kind: FileKind = PathUtilities.pathExtension(child) == "app" ? .application : FileKind.classify(path: child)
                    acc.byKind[kind, default: 0] += measured.logicalBytes
                    total += measured.logicalBytes
                    count += measured.fileCount
                    children.append(DiskNode(id: childPath, name: child, path: childPath, kind: .package, size: measured.logicalBytes,
                                             fileCount: measured.fileCount, fileKind: kind, children: []))
                } else {
                    let sub = try build(path: childPath, name: child, depth: depth + 1, acc: acc)
                    total += sub.size
                    count += sub.fileCount
                    if depth < maxDetailDepth {
                        children.append(sub)
                    } else {
                        smallBytes += sub.size
                        smallCount += sub.fileCount
                    }
                }
            }
        }

        children.sort { $0.size > $1.size }
        if children.count > maxChildrenPerFolder {
            let overflow = children[maxChildrenPerFolder...]
            smallBytes += overflow.reduce(0) { $0 + $1.size }
            smallCount += overflow.reduce(0) { $0 + $1.fileCount }
            children = Array(children.prefix(maxChildrenPerFolder))
        }
        if smallBytes > 0 {
            children.append(DiskNode(id: path + "/\u{0}smaller", name: "Smaller items", path: path, kind: .aggregate,
                                     size: smallBytes, fileCount: smallCount, fileKind: .other, children: []))
        }
        return DiskNode(id: path, name: name, path: path, kind: .directory, size: total, fileCount: count, fileKind: .other, children: children)
    }
}
