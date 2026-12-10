import Foundation
#if canImport(OSLog)
import OSLog
#endif

/// Thin logging facade over OSLog.
///
/// Messages that may contain file paths are logged with `.private` privacy, so they are
/// redacted in collected logs. File *contents* are never logged.
public struct HalcyonLog: Sendable {
    public static let subsystem = "app.halcyon.mac"

    public static let scan = HalcyonLog(category: "scan")
    public static let cleanup = HalcyonLog(category: "cleanup")
    public static let security = HalcyonLog(category: "security")
    public static let app = HalcyonLog(category: "app")

    #if canImport(OSLog)
    private let logger: Logger
    public init(category: String) { logger = Logger(subsystem: Self.subsystem, category: category) }

    public func info(_ message: String) { logger.info("\(message, privacy: .public)") }
    public func sensitive(_ message: String) { logger.info("\(message, privacy: .private)") }
    public func error(_ message: String) { logger.error("\(message, privacy: .private)") }
    #else
    public init(category: String) {}
    public func info(_ message: String) {}
    public func sensitive(_ message: String) {}
    public func error(_ message: String) {}
    #endif
}

/// Turns any error into wording that a person can act on.
public enum FriendlyError {
    public static func describe(_ error: any Error) -> String {
        if let fs = error as? FileSystemError, let text = fs.errorDescription { return text }
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain {
            switch nsError.code {
            case NSFileNoSuchFileError, NSFileReadNoSuchFileError: return "The item no longer exists."
            case NSFileWriteNoPermissionError, NSFileReadNoPermissionError:
                return "macOS denied permission. The item may be owned by another user or protected by Privacy & Security settings."
            case NSFileWriteVolumeReadOnlyError: return "The disk is read-only."
            case NSFileWriteOutOfSpaceError: return "There is not enough free space to complete the operation."
            case NSFileLockingError: return "The item is locked or in use."
            case NSFeatureUnsupportedError: return "This volume does not support the Trash. Remove the item in Finder instead."
            default: break
            }
            if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError, underlying.domain == NSPOSIXErrorDomain {
                return FileSystemError.posix(code: Int32(underlying.code), path: "").errorDescription ?? nsError.localizedDescription
            }
        }
        if nsError.domain == NSPOSIXErrorDomain {
            return FileSystemError.posix(code: Int32(nsError.code), path: "").errorDescription ?? nsError.localizedDescription
        }
        return nsError.localizedDescription
    }
}
