import Foundation

/// A privacy-preserving history entry: aggregate numbers only — never file names or paths.
public struct HistoryRecord: Identifiable, Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable {
        case smartScan, moduleScan, cleanup, malwareScan
    }

    public let id: UUID
    public let kind: Kind
    public let date: Date
    public let duration: TimeInterval
    public let categories: [ScanCategory]
    /// Items found by a scan.
    public let itemsIdentified: Int
    /// Bytes found by a scan ("identified space").
    public let identifiedBytes: Int64
    /// Bytes the user selected for cleanup.
    public let selectedBytes: Int64?
    /// Bytes actually moved to the Trash by Halcyon.
    public let trashedBytes: Int64?
    public let trashedCount: Int?
    public let skippedCount: Int?
    public let failedCount: Int?
    public let threatsFound: Int?
    public let filesScanned: Int?

    public init(kind: Kind, date: Date = Date(), duration: TimeInterval, categories: [ScanCategory], itemsIdentified: Int = 0,
                identifiedBytes: Int64 = 0, selectedBytes: Int64? = nil, trashedBytes: Int64? = nil, trashedCount: Int? = nil,
                skippedCount: Int? = nil, failedCount: Int? = nil, threatsFound: Int? = nil, filesScanned: Int? = nil) {
        self.id = UUID()
        self.kind = kind
        self.date = date
        self.duration = duration
        self.categories = categories
        self.itemsIdentified = itemsIdentified
        self.identifiedBytes = identifiedBytes
        self.selectedBytes = selectedBytes
        self.trashedBytes = trashedBytes
        self.trashedCount = trashedCount
        self.skippedCount = skippedCount
        self.failedCount = failedCount
        self.threatsFound = threatsFound
        self.filesScanned = filesScanned
    }

    public static func from(_ result: ModuleScanResult) -> HistoryRecord {
        HistoryRecord(kind: .moduleScan, date: result.finishedAt, duration: result.duration, categories: [result.category],
                      itemsIdentified: result.itemCount, identifiedBytes: result.totalSize)
    }

    public static func from(_ report: CleanupReport) -> HistoryRecord {
        HistoryRecord(kind: .cleanup, date: report.finishedAt, duration: report.finishedAt.timeIntervalSince(report.startedAt),
                      categories: [report.category], itemsIdentified: report.results.count, selectedBytes: report.selectedBytes,
                      trashedBytes: report.trashedBytes, trashedCount: report.trashed.count, skippedCount: report.skipped.count,
                      failedCount: report.failed.count)
    }
}

/// Stores history locally as JSON with a retention window.
public actor HistoryStore {
    public let fileURL: URL
    private var cache: [HistoryRecord]?
    public static let maximumEntries = 1_000

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func all() -> [HistoryRecord] {
        if let cache { return cache }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let loaded = (try? Data(contentsOf: fileURL)).flatMap { try? decoder.decode([HistoryRecord].self, from: $0) } ?? []
        cache = loaded.sorted { $0.date > $1.date }
        return cache ?? []
    }

    public func append(_ record: HistoryRecord, retentionDays: Int) throws {
        var records = all()
        records.insert(record, at: 0)
        if retentionDays > 0 {
            let cutoff = Date().addingTimeInterval(-Double(retentionDays) * 86_400)
            records.removeAll { $0.date < cutoff }
        }
        if records.count > Self.maximumEntries { records = Array(records.prefix(Self.maximumEntries)) }
        try save(records)
    }

    public func clear() throws {
        try save([])
    }

    private func save(_ records: [HistoryRecord]) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(records).write(to: fileURL, options: .atomic)
        cache = records
    }
}
