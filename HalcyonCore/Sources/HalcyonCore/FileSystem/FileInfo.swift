import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Device + inode: identifies a file independently of its path.
/// Used to detect that a path was replaced between scanning and cleaning.
public struct FileIdentity: Hashable, Codable, Sendable {
    public let device: UInt64
    public let inode: UInt64

    public init(device: UInt64, inode: UInt64) {
        self.device = device
        self.inode = inode
    }
}

public enum FileNodeType: String, Codable, Sendable {
    case regular, directory, symlink, other
}

/// A snapshot of `lstat(2)` for one path. `lstat` never follows symbolic links,
/// which is exactly what a cleaner needs: a link is reported as a link.
public struct FileInfo: Hashable, Sendable {
    public let identity: FileIdentity
    public let type: FileNodeType
    /// Logical size in bytes (what Finder shows).
    public let size: Int64
    /// Bytes actually allocated on disk (st_blocks * 512). Sparse files and clones can differ.
    public let allocatedSize: Int64
    public let modificationDate: Date
    public let creationDate: Date?
    public let permissions: UInt16
    public let linkCount: UInt64
    public let ownerUID: UInt32

    public static func read(atPath path: String) throws -> FileInfo {
        var st = stat()
        guard lstat(path, &st) == 0 else {
            throw FileSystemError.posix(code: errno, path: path)
        }
        return FileInfo(stat: st)
    }

    /// Returns nil when the path does not exist or cannot be inspected.
    public static func readIfPresent(atPath path: String) -> FileInfo? {
        try? read(atPath: path)
    }

    init(stat st: stat) {
        let format = UInt32(st.st_mode) & UInt32(S_IFMT)
        switch format {
        case UInt32(S_IFREG): type = .regular
        case UInt32(S_IFDIR): type = .directory
        case UInt32(S_IFLNK): type = .symlink
        default: type = .other
        }
        #if canImport(Darwin)
        let device = UInt64(UInt32(bitPattern: st.st_dev))
        let mtime = Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec) + TimeInterval(st.st_mtimespec.tv_nsec) / 1_000_000_000)
        let btime = Date(timeIntervalSince1970: TimeInterval(st.st_birthtimespec.tv_sec) + TimeInterval(st.st_birthtimespec.tv_nsec) / 1_000_000_000)
        creationDate = btime
        #else
        let device = UInt64(st.st_dev)
        let mtime = Date(timeIntervalSince1970: TimeInterval(st.st_mtim.tv_sec) + TimeInterval(st.st_mtim.tv_nsec) / 1_000_000_000)
        creationDate = nil
        #endif
        identity = FileIdentity(device: device, inode: UInt64(st.st_ino))
        size = Int64(st.st_size)
        allocatedSize = Int64(st.st_blocks) * 512
        modificationDate = mtime
        permissions = UInt16(truncatingIfNeeded: st.st_mode) & 0o7777
        linkCount = UInt64(st.st_nlink)
        ownerUID = UInt32(st.st_uid)
    }

    public var isDirectory: Bool { type == .directory }
    public var isRegularFile: Bool { type == .regular }
    public var isSymlink: Bool { type == .symlink }
}

public enum FileSystemError: Error, LocalizedError, Sendable, Equatable {
    case posix(code: Int32, path: String)

    public var code: Int32 {
        switch self { case .posix(let code, _): code }
    }

    public var errorDescription: String? {
        switch self {
        case .posix(let code, _):
            switch code {
            case ENOENT: return "The item no longer exists."
            case EACCES, EPERM: return "macOS denied access to this location."
            case EBUSY: return "The item is in use."
            default: return String(cString: strerror(code))
            }
        }
    }
}

/// Current user's numeric id.
public var currentUserID: UInt32 { UInt32(getuid()) }
