import Foundation

public enum ScanItemKind: String, Codable, Sendable {
    case file, directory, package
}

/// One scan finding. Immutable: selection state lives in the UI layer, so a finding
/// can never become "selected" by anything other than an explicit user action.
public struct ScanItem: Identifiable, Hashable, Sendable {
    public let id: UUID
    /// Canonical absolute path at scan time.
    public let path: String
    public let kind: ScanItemKind
    /// Logical size in bytes (directories: sum of contained files).
    public let size: Int64
    public let allocatedSize: Int64
    public let fileCount: Int
    public let modified: Date?
    public let created: Date?
    public let category: ScanCategory
    /// Display group, e.g. "Crash Reports" or an app's bundle identifier.
    public let group: String
    public let relatedApp: String?
    /// Human-readable explanation of why the item was identified.
    public let reason: String
    public let safety: SafetyLevel
    public let confidence: OwnershipConfidence
    /// Context in which the protected-path policy evaluates this item at cleanup time.
    public let protectionContext: ProtectionContext
    public let notes: [String]
    public let isSelectable: Bool
    /// Whether the UI may pre-tick this item. Only `.safe`, selectable items ever qualify.
    public let suggestedSelection: Bool
    /// Duplicate set key (SHA-256) for duplicate findings.
    public let duplicateGroupKey: String?

    // Snapshot used to revalidate the target immediately before cleanup.
    public let identity: FileIdentity
    public let snapshotType: FileNodeType
    public let snapshotLogicalSize: Int64
    public let snapshotModified: Date

    public init(
        path: String,
        info: FileInfo,
        size: Int64? = nil,
        allocatedSize: Int64? = nil,
        fileCount: Int = 1,
        kind: ScanItemKind? = nil,
        modified: Date? = nil,
        category: ScanCategory,
        group: String,
        relatedApp: String? = nil,
        reason: String,
        safety: SafetyLevel,
        confidence: OwnershipConfidence = .high,
        protectionContext: ProtectionContext,
        notes: [String] = [],
        isSelectable: Bool = true,
        suggestedSelection: Bool? = nil,
        duplicateGroupKey: String? = nil
    ) {
        self.id = UUID()
        self.path = path
        self.kind = kind ?? (info.isDirectory ? (PackageExtensions.isPackage(name: PathUtilities.lastComponent(path)) ? .package : .directory) : .file)
        self.size = size ?? info.size
        self.allocatedSize = allocatedSize ?? info.allocatedSize
        self.fileCount = fileCount
        self.modified = modified ?? info.modificationDate
        self.created = info.creationDate
        self.category = category
        self.group = group
        self.relatedApp = relatedApp
        self.reason = reason
        let selectable = isSelectable && safety != .protected
        self.safety = selectable ? safety : .protected
        self.confidence = confidence
        self.protectionContext = protectionContext
        self.notes = notes
        self.isSelectable = selectable
        // Hard rule: only safe, selectable, high-confidence items may ever be suggested.
        let wanted = suggestedSelection ?? (safety == .safe)
        self.suggestedSelection = wanted && selectable && safety == .safe && confidence == .high
        self.duplicateGroupKey = duplicateGroupKey
        self.identity = info.identity
        self.snapshotType = info.type
        self.snapshotLogicalSize = info.size
        self.snapshotModified = info.modificationDate
    }

    public var name: String { PathUtilities.lastComponent(path) }
    public var fileExtension: String { PathUtilities.pathExtension(path) }
    public var parentPath: String { (path as NSString).deletingLastPathComponent }
}

/// A titled set of findings, e.g. all caches belonging to one app.
public struct ScanGroup: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let items: [ScanItem]

    public init(id: String, title: String, subtitle: String? = nil, items: [ScanItem]) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.items = items.sorted { $0.size > $1.size }
    }

    public var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }
    public var selectableItems: [ScanItem] { items.filter(\.isSelectable) }
}

/// Result of scanning one module.
public struct ModuleScanResult: Sendable {
    public let category: ScanCategory
    public let groups: [ScanGroup]
    public let inspectedCount: Int
    public let inaccessibleLocations: [String]
    public let warnings: [String]
    public let startedAt: Date
    public let finishedAt: Date
    public let wasCancelled: Bool

    public init(category: ScanCategory, groups: [ScanGroup], inspectedCount: Int, inaccessibleLocations: [String] = [], warnings: [String] = [], startedAt: Date, finishedAt: Date = Date(), wasCancelled: Bool = false) {
        self.category = category
        self.groups = groups.filter { !$0.items.isEmpty }.sorted { $0.totalSize > $1.totalSize }
        self.inspectedCount = inspectedCount
        self.inaccessibleLocations = inaccessibleLocations
        self.warnings = warnings
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.wasCancelled = wasCancelled
    }

    public var allItems: [ScanItem] { groups.flatMap(\.items) }
    public var totalSize: Int64 { groups.reduce(0) { $0 + $1.totalSize } }
    public var itemCount: Int { groups.reduce(0) { $0 + $1.items.count } }
    public var duration: TimeInterval { finishedAt.timeIntervalSince(startedAt) }
}

/// Live progress for any scan.
public struct ScanProgress: Sendable, Equatable {
    public var phase: String
    public var inspected: Int
    public var found: Int
    public var foundBytes: Int64
    public var currentLocation: String?
    /// 0…1 when the total amount of work is known.
    public var fraction: Double?

    public init(phase: String, inspected: Int = 0, found: Int = 0, foundBytes: Int64 = 0, currentLocation: String? = nil, fraction: Double? = nil) {
        self.phase = phase
        self.inspected = inspected
        self.found = found
        self.foundBytes = foundBytes
        self.currentLocation = currentLocation
        self.fraction = fraction
    }
}

public typealias ProgressHandler = @Sendable (ScanProgress) -> Void

/// Rate-limits progress callbacks so scanning never floods the UI.
public final class ProgressThrottle: @unchecked Sendable {
    private let handler: ProgressHandler
    private let interval: TimeInterval
    private let lock = NSLock()
    private var lastEmit = Date.distantPast

    public init(interval: TimeInterval = 0.1, handler: @escaping ProgressHandler) {
        self.interval = interval
        self.handler = handler
    }

    public func report(_ progress: ScanProgress, force: Bool = false) {
        lock.lock()
        let now = Date()
        let shouldEmit = force || now.timeIntervalSince(lastEmit) >= interval
        if shouldEmit { lastEmit = now }
        lock.unlock()
        if shouldEmit { handler(progress) }
    }
}
