import Foundation

public struct QuarantineRecord: Identifiable, Codable, Sendable, Hashable {
    public let id: UUID
    public let originalPath: String
    public let quarantinedAt: Date
    public let signature: String
    public let classification: ThreatClassification
    public let size: Int64
    public let sha256: String
    public let originalPermissions: UInt16
    public let originalModified: Date
}

public enum QuarantineError: Error, LocalizedError, Sendable {
    case notARegularFile
    case changedSinceDetection
    case recordMissing
    case payloadMissing

    public var errorDescription: String? {
        switch self {
        case .notARegularFile: "Only individual files can be quarantined."
        case .changedSinceDetection: "The file changed or moved since it was detected. Scan it again before quarantining."
        case .recordMissing: "This quarantine record no longer exists."
        case .payloadMissing: "The quarantined file is missing from the quarantine folder."
        }
    }
}

/// App-managed quarantine. Quarantining *moves* a detected file into
/// ~/Library/Application Support/Halcyon/Quarantine/<uuid>/, strips its execute permission
/// and records everything needed to put it back. Nothing is deleted unless the user
/// explicitly chooses "Delete Permanently" for a specific record.
public actor QuarantineStore {
    public let directory: String
    private let fm = FileManager.default

    public init(directory: String) {
        self.directory = directory
    }

    private func recordFolder(_ id: UUID) -> String { PathUtilities.join(directory, id.uuidString) }
    private func manifestPath(_ id: UUID) -> String { PathUtilities.join(recordFolder(id), "record.json") }
    private func payloadPath(_ id: UUID) -> String { PathUtilities.join(recordFolder(id), "payload") }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    public func records() -> [QuarantineRecord] {
        guard let names = try? fm.contentsOfDirectory(atPath: directory) else { return [] }
        return names.compactMap { name -> QuarantineRecord? in
            guard let id = UUID(uuidString: name),
                  let data = try? Data(contentsOf: URL(fileURLWithPath: manifestPath(id))) else { return nil }
            return try? Self.decoder.decode(QuarantineRecord.self, from: data)
        }.sorted { $0.quarantinedAt > $1.quarantinedAt }
    }

    /// Moves the detected file into quarantine after confirming it is still the file that was scanned.
    public func quarantine(_ detection: ThreatDetection, expectedSHA256: String? = nil) throws -> QuarantineRecord {
        let path = detection.path
        guard let info = FileInfo.readIfPresent(atPath: path) else { throw FileSystemError.posix(code: 2, path: path) }
        guard info.isRegularFile else { throw QuarantineError.notARegularFile }
        let digest = try FileHasher.sha256(ofFileAt: path)
        if let expectedSHA256, expectedSHA256 != digest { throw QuarantineError.changedSinceDetection }

        let id = UUID()
        try fm.createDirectory(atPath: recordFolder(id), withIntermediateDirectories: true,
                               attributes: [.posixPermissions: NSNumber(value: Int16(0o700))])
        let record = QuarantineRecord(id: id, originalPath: path, quarantinedAt: Date(), signature: detection.signature,
                                      classification: detection.classification, size: info.size, sha256: digest,
                                      originalPermissions: info.permissions, originalModified: info.modificationDate)
        // Write the manifest first so a crash mid-move never loses the original location.
        try Self.encoder.encode(record).write(to: URL(fileURLWithPath: manifestPath(id)), options: .atomic)
        do {
            try fm.moveItem(atPath: path, toPath: payloadPath(id))
        } catch {
            try? fm.removeItem(atPath: recordFolder(id))
            throw error
        }
        // Read-only for the owner, not executable by anyone.
        try? fm.setAttributes([.posixPermissions: NSNumber(value: Int16(0o400))], ofItemAtPath: payloadPath(id))
        HalcyonLog.security.sensitive("Quarantined \(path) as \(id)")
        return record
    }

    /// Restores a file to its original location. If something now occupies that path, the file is
    /// restored next to it with " (restored)" appended — existing files are never overwritten.
    @discardableResult
    public func restore(_ id: UUID) throws -> String {
        guard let record = records().first(where: { $0.id == id }) else { throw QuarantineError.recordMissing }
        let payload = payloadPath(id)
        guard fm.fileExists(atPath: payload) else { throw QuarantineError.payloadMissing }
        var destination = record.originalPath
        let parent = (destination as NSString).deletingLastPathComponent
        try fm.createDirectory(atPath: parent, withIntermediateDirectories: true)
        if FileInfo.readIfPresent(atPath: destination) != nil {
            let ext = (destination as NSString).pathExtension
            let base = (destination as NSString).deletingPathExtension
            var attempt = 1
            repeat {
                let suffix = attempt == 1 ? " (restored)" : " (restored \(attempt))"
                destination = ext.isEmpty ? base + suffix : base + suffix + "." + ext
                attempt += 1
            } while FileInfo.readIfPresent(atPath: destination) != nil
        }
        try fm.setAttributes([.posixPermissions: NSNumber(value: Int16(record.originalPermissions & 0o777 | 0o600))], ofItemAtPath: payload)
        try fm.moveItem(atPath: payload, toPath: destination)
        try? fm.setAttributes([.posixPermissions: NSNumber(value: Int16(record.originalPermissions & 0o7777))], ofItemAtPath: destination)
        try? fm.removeItem(atPath: recordFolder(id))
        HalcyonLog.security.sensitive("Restored quarantine record \(id) to \(destination)")
        return destination
    }

    /// Permanently deletes one quarantined file. Only ever called after an explicit, per-record confirmation.
    public func deletePermanently(_ id: UUID) throws {
        guard fm.fileExists(atPath: recordFolder(id)) else { throw QuarantineError.recordMissing }
        try? fm.setAttributes([.posixPermissions: NSNumber(value: Int16(0o600))], ofItemAtPath: payloadPath(id))
        try fm.removeItem(atPath: recordFolder(id))
        HalcyonLog.security.info("Deleted quarantine record \(id)")
    }
}
