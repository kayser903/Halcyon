import Foundation

/// Moves an item to the Trash. Abstracted so tests can use a sandboxed fake.
public protocol TrashProvider: Sendable {
    /// Returns the item's new location in the Trash, if known.
    func moveToTrash(path: String) throws -> String?
}

#if os(macOS)
/// The real Trash, via `FileManager.trashItem` — the same mechanism Finder uses,
/// so every operation can be undone with "Put Back".
public struct SystemTrash: TrashProvider {
    public init() {}
    public func moveToTrash(path: String) throws -> String? {
        var resulting: NSURL?
        try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &resulting)
        return resulting?.path
    }
}
#endif

/// Proof that the user reviewed and confirmed a specific selection in a specific category.
/// Created only by the confirmation dialog in the UI.
public struct CleanupConfirmation: Sendable, Hashable {
    public let category: ScanCategory
    public let itemIDs: Set<UUID>
    public let confirmedAt: Date

    public init(category: ScanCategory, itemIDs: Set<UUID>, confirmedAt: Date = Date()) {
        self.category = category
        self.itemIDs = itemIDs
        self.confirmedAt = confirmedAt
    }
}

public struct CleanupRequest: Sendable {
    public let category: ScanCategory
    /// Exactly the items the user selected. Nothing else can be cleaned.
    public let items: [ScanItem]
    public let confirmation: CleanupConfirmation
    /// For duplicates: unselected copies per set, which must still exist before any copy is removed.
    public let duplicateKeepers: [String: [ScanItem]]

    public init(category: ScanCategory, items: [ScanItem], confirmation: CleanupConfirmation, duplicateKeepers: [String: [ScanItem]] = [:]) {
        self.category = category
        self.items = items
        self.confirmation = confirmation
        self.duplicateKeepers = duplicateKeepers
    }
}

public enum CleanupOutcome: Sendable, Hashable {
    case movedToTrash(trashPath: String?)
    case skipped(reason: String)
    case failed(reason: String)
}

public struct CleanupItemResult: Identifiable, Sendable, Hashable {
    public var id: UUID { item.id }
    public let item: ScanItem
    public let outcome: CleanupOutcome
}

public struct CleanupReport: Sendable {
    public let category: ScanCategory
    public let results: [CleanupItemResult]
    public let startedAt: Date
    public let finishedAt: Date
    public let wasCancelled: Bool

    public var trashed: [CleanupItemResult] { results.filter { if case .movedToTrash = $0.outcome { true } else { false } } }
    public var skipped: [CleanupItemResult] { results.filter { if case .skipped = $0.outcome { true } else { false } } }
    public var failed: [CleanupItemResult] { results.filter { if case .failed = $0.outcome { true } else { false } } }
    public var selectedBytes: Int64 { results.reduce(0) { $0 + $1.item.size } }
    /// Bytes moved to the Trash. Space is released when the Trash is emptied.
    public var trashedBytes: Int64 { trashed.reduce(0) { $0 + $1.item.size } }
}

public enum CleanupError: Error, LocalizedError, Sendable {
    case confirmationMismatch
    case mixedCategories

    public var errorDescription: String? {
        switch self {
        case .confirmationMismatch: "The selection changed after you confirmed it. Nothing was cleaned; please review and confirm again."
        case .mixedCategories: "A cleanup request may only contain items from one category. Nothing was cleaned."
        }
    }
}

/// Executes a confirmed cleanup. Every target is **revalidated immediately before** it is moved:
///
/// 1. It belongs to the confirmed category and selection.
/// 2. The protected-path policy still allows it.
/// 3. It still exists at the same canonical location (no symlink was swapped into its path).
/// 4. It is still the same file system object (device + inode) and still the same type.
/// 5. Files are unchanged (size and modification date). Directories keep their identity.
/// 6. Optional caller checks pass (e.g. the owning app or browser is not running).
/// 7. For duplicates, at least one unselected copy still exists unchanged.
///
/// Items are moved to the Trash one by one; failures never stop the others, and every
/// outcome is reported honestly. Nothing is ever deleted permanently.
public struct CleanupService: Sendable {
    public let policy: ProtectedPathPolicy
    public let trash: any TrashProvider
    /// Returns a skip reason when an item must not be cleaned right now.
    public let preflight: @Sendable (ScanItem) -> String?

    public init(policy: ProtectedPathPolicy, trash: any TrashProvider, preflight: @escaping @Sendable (ScanItem) -> String? = { _ in nil }) {
        self.policy = policy
        self.trash = trash
        self.preflight = preflight
    }

    public func execute(_ request: CleanupRequest, progress: (@Sendable (Int, Int) -> Void)? = nil) async throws -> CleanupReport {
        let started = Date()
        guard request.confirmation.category == request.category,
              Set(request.items.map(\.id)) == request.confirmation.itemIDs else {
            throw CleanupError.confirmationMismatch
        }
        guard request.items.allSatisfy({ $0.category == request.category }) else {
            throw CleanupError.mixedCategories
        }

        // Children of a selected folder would be trashed with it; process parents only.
        let sorted = request.items.sorted { $0.path.count < $1.path.count }
        var results: [CleanupItemResult] = []
        var trashedPaths: [String] = []
        var cancelled = false

        for (index, item) in sorted.enumerated() {
            if Task.isCancelled {
                cancelled = true
                results.append(CleanupItemResult(item: item, outcome: .skipped(reason: "Cleanup was stopped before this item.")))
                continue
            }
            progress?(index, sorted.count)
            if trashedPaths.contains(where: { PathUtilities.isPath(item.path, inside: $0) }) {
                results.append(CleanupItemResult(item: item, outcome: .skipped(reason: "Already moved to the Trash together with its enclosing folder.")))
                continue
            }
            if let reason = revalidate(item, request: request) {
                HalcyonLog.cleanup.sensitive("Skipped \(item.path): \(reason)")
                results.append(CleanupItemResult(item: item, outcome: .skipped(reason: reason)))
                continue
            }
            do {
                let destination = try trash.moveToTrash(path: item.path)
                trashedPaths.append(item.path)
                HalcyonLog.cleanup.sensitive("Moved to Trash: \(item.path)")
                results.append(CleanupItemResult(item: item, outcome: .movedToTrash(trashPath: destination)))
            } catch {
                HalcyonLog.cleanup.error("Failed to trash \(item.path): \(error)")
                results.append(CleanupItemResult(item: item, outcome: .failed(reason: FriendlyError.describe(error))))
            }
        }
        progress?(sorted.count, sorted.count)
        return CleanupReport(category: request.category, results: results, startedAt: started, finishedAt: Date(), wasCancelled: cancelled)
    }

    /// Returns nil when the item may be trashed, otherwise the reason it must be skipped.
    public func revalidate(_ item: ScanItem, request: CleanupRequest) -> String? {
        guard request.confirmation.itemIDs.contains(item.id), item.category == request.category else {
            return "This item was not part of the confirmed selection."
        }
        guard item.isSelectable, item.safety != .protected else {
            return "This item is protected and cannot be cleaned."
        }
        if case .blocked(let reason) = policy.evaluate(item.path, context: item.protectionContext) {
            return reason
        }
        guard let canonical = PathUtilities.canonicalLocation(of: item.path) else {
            return "The item no longer exists."
        }
        guard canonical == item.path else {
            return "The item's location changed since the scan (a folder in its path was replaced or linked elsewhere)."
        }
        guard let info = FileInfo.readIfPresent(atPath: item.path) else {
            return "The item no longer exists."
        }
        guard info.identity == item.identity else {
            return "The item was replaced by a different file since the scan."
        }
        guard info.type == item.snapshotType, info.type == .regular || info.type == .directory else {
            return "The item changed type since the scan."
        }
        if info.type == .regular && (info.size != item.snapshotLogicalSize || abs(info.modificationDate.timeIntervalSince(item.snapshotModified)) > 0.001) {
            return "The file was modified since the scan. Scan again to review its current version."
        }
        if item.category == .duplicates {
            guard let key = item.duplicateGroupKey, let keepers = request.duplicateKeepers[key], !keepers.isEmpty else {
                return "Every copy of this file was selected. At least one copy must be kept."
            }
            let survivorExists = keepers.contains { keeper in
                guard let k = FileInfo.readIfPresent(atPath: keeper.path) else { return false }
                return k.identity == keeper.identity && k.size == keeper.snapshotLogicalSize && k.identity != item.identity
            }
            if !survivorExists {
                return "The copy you chose to keep is missing or changed, so this copy was kept too."
            }
        }
        return preflight(item)
    }
}
