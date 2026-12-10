import Foundation
import XCTest
@testable import HalcyonCore

/// A throw-away directory tree with a fake home folder. Every destructive test runs here —
/// never against real user files.
final class TestSandbox {
    let root: String
    let home: String
    let tmp: String
    let trashFolder: String
    let locations: SystemLocations

    init() throws {
        let base = PathUtilities.realPath(NSTemporaryDirectory()) ?? NSTemporaryDirectory()
        root = PathUtilities.join(base, "HalcyonTests-" + UUID().uuidString)
        home = PathUtilities.join(root, "home")
        tmp = PathUtilities.join(root, "tmp")
        trashFolder = PathUtilities.join(root, "Trash")
        for dir in [home, tmp, trashFolder] {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        }
        locations = SystemLocations(home: home, temporaryDirectory: tmp,
                                    appSupport: PathUtilities.join(home, "Library", "Application Support", "Halcyon"))
    }

    deinit {
        try? FileManager.default.removeItem(atPath: root)
    }

    var policy: ProtectedPathPolicy { ProtectedPathPolicy(locations: locations) }

    @discardableResult
    func file(_ relative: String, bytes: Int = 16, content: UInt8? = nil, ageDays: Double = 0, under base: String? = nil) throws -> String {
        let path = PathUtilities.join(base ?? home, relative)
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        var data = Data(count: bytes)
        if let content {
            data = Data(repeating: content, count: bytes)
        } else {
            for i in 0..<bytes { data[i] = UInt8(truncatingIfNeeded: i &* 31 &+ relative.count) }
        }
        try data.write(to: URL(fileURLWithPath: path))
        if ageDays > 0 { try age(path, days: ageDays) }
        return path
    }

    @discardableResult
    func folder(_ relative: String) throws -> String {
        let path = PathUtilities.join(home, relative)
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return path
    }

    func age(_ path: String, days: Double) throws {
        let date = Date().addingTimeInterval(-days * 86_400)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: path)
    }

    /// Snapshot of every path + identity + size + mtime under `root`, used to prove scans are read-only.
    func fingerprint() throws -> [String: String] {
        var map: [String: String] = [:]
        let walker = FileWalker(options: WalkOptions(descendIntoPackages: true, stayOnRootDevice: false))
        try walker.walk(root: root) { entry in
            map[entry.path] = "\(entry.info.identity.inode)|\(entry.info.size)|\(entry.info.modificationDate.timeIntervalSince1970)|\(entry.info.permissions)"
            return .descend
        }
        return map
    }

    func exists(_ path: String) -> Bool { FileInfo.readIfPresent(atPath: path) != nil }

    var trash: SandboxTrash { SandboxTrash(folder: trashFolder) }
}

/// Moves items into the sandbox "Trash" folder instead of the real one.
struct SandboxTrash: TrashProvider {
    let folder: String
    func moveToTrash(path: String) throws -> String? {
        let destination = PathUtilities.join(folder, UUID().uuidString + "-" + PathUtilities.lastComponent(path))
        try FileManager.default.moveItem(atPath: path, toPath: destination)
        return destination
    }
}

/// A trash that fails for chosen items, to test partial failures.
struct FailingTrash: TrashProvider {
    let inner: SandboxTrash
    let failingNames: Set<String>
    func moveToTrash(path: String) throws -> String? {
        if failingNames.contains(PathUtilities.lastComponent(path)) {
            throw CocoaError(.fileWriteNoPermission)
        }
        return try inner.moveToTrash(path: path)
    }
}

extension ScanItem {
    static func confirmation(for items: [ScanItem], category: ScanCategory) -> CleanupConfirmation {
        CleanupConfirmation(category: category, itemIDs: Set(items.map(\.id)))
    }
}
