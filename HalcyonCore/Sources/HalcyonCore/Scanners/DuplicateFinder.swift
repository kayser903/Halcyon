import Foundation

public struct DuplicateSet: Identifiable, Sendable, Hashable {
    /// Full SHA-256 of the shared content.
    public let id: String
    public let fileSize: Int64
    public let items: [ScanItem]

    /// Space that removing every copy but one would free.
    public var reclaimableBytes: Int64 { fileSize * Int64(max(items.count - 1, 0)) }
}

public struct DuplicateScanResult: Sendable {
    public let sets: [DuplicateSet]
    public let inspectedCount: Int
    public let hashedCount: Int
    public let inaccessibleLocations: [String]
    public let startedAt: Date
    public let finishedAt: Date

    public var moduleResult: ModuleScanResult {
        ModuleScanResult(category: .duplicates,
                         groups: sets.map { ScanGroup(id: $0.id, title: $0.items.first?.name ?? "Duplicate", subtitle: "\($0.items.count) copies", items: $0.items) },
                         inspectedCount: inspectedCount, inaccessibleLocations: inaccessibleLocations, startedAt: startedAt, finishedAt: finishedAt)
    }

    public var totalReclaimable: Int64 { sets.reduce(0) { $0 + $1.reclaimableBytes } }
}

/// Finds files with identical content using staged comparison:
/// 1. equal size → 2. equal edge signature (first/last 64 KiB) → 3. equal SHA-256 → 4. optional byte-by-byte check.
///
/// It never decides which copy to keep, skips hard links to the same inode (they are one file),
/// never follows symlinks, and does not look inside libraries, containers or other protected locations.
public struct DuplicateFinder: Sendable {
    public let roots: [String]
    public let minimumSize: Int64
    public let includeHiddenItems: Bool
    public let confirmByteByByte: Bool
    public let policy: ProtectedPathPolicy

    public init(roots: [String], minimumSize: Int64 = 1_048_576, includeHiddenItems: Bool = false, confirmByteByByte: Bool = true, policy: ProtectedPathPolicy) {
        self.roots = roots
        self.minimumSize = max(minimumSize, 1)
        self.includeHiddenItems = includeHiddenItems
        self.confirmByteByByte = confirmByteByByte
        self.policy = policy
    }

    private struct Candidate {
        let path: String
        let info: FileInfo
    }

    public func scan(progress: ProgressHandler? = nil) async throws -> DuplicateScanResult {
        let started = Date()
        let throttle = progress.map { ProgressThrottle(handler: $0) }
        var bySize: [Int64: [Candidate]] = [:]
        var seenIdentities: Set<FileIdentity> = []
        var inspected = 0
        var inaccessible: [String] = []

        // Stage 0 — enumerate.
        for rawRoot in roots {
            guard let root = PathUtilities.realPath(rawRoot) else { continue }
            let walker = FileWalker(options: WalkOptions(skipHiddenItems: !includeHiddenItems, descendIntoPackages: false,
                                                         stayOnRootDevice: true, excludedPaths: policy.userExclusions))
            let stats = try walker.walk(root: root) { entry in
                inspected += 1
                throttle?.report(ScanProgress(phase: "Listing files", inspected: inspected, currentLocation: entry.path))
                if entry.info.isDirectory {
                    if entry.isPackage { return .skipChildren }
                    if policy.evaluate(entry.path, context: .userChosenFile).isBlocked { return .skipChildren }
                    return .descend
                }
                guard entry.info.isRegularFile, entry.info.size >= minimumSize else { return .skipChildren }
                // The same inode reached twice (overlapping roots or hard links) is one file, not a duplicate.
                guard seenIdentities.insert(entry.info.identity).inserted else { return .skipChildren }
                guard !policy.evaluate(entry.path, context: .userChosenFile).isBlocked else { return .skipChildren }
                bySize[entry.info.size, default: []].append(Candidate(path: entry.path, info: entry.info))
                return .skipChildren
            }
            inaccessible.append(contentsOf: stats.inaccessibleDirectories)
        }

        // Stage 1 — size.
        let sizeGroups = bySize.values.filter { $0.count > 1 }
        let totalToHash = sizeGroups.reduce(0) { $0 + $1.count }
        var hashed = 0
        var sets: [DuplicateSet] = []

        for group in sizeGroups {
            try Task.checkCancellation()
            let size = group[0].info.size

            // Stage 2 — edge signature.
            var byEdge: [String: [Candidate]] = [:]
            for candidate in group {
                guard let signature = try? FileHasher.edgeSignature(ofFileAt: candidate.path, size: size) else { continue }
                byEdge[signature, default: []].append(candidate)
            }

            // Stage 3 — full SHA-256 (only where the edges agree).
            for edgeGroup in byEdge.values where edgeGroup.count > 1 {
                var byHash: [String: [Candidate]] = [:]
                for candidate in edgeGroup {
                    try Task.checkCancellation()
                    hashed += 1
                    throttle?.report(ScanProgress(phase: "Comparing contents", inspected: hashed, found: sets.count,
                                                  currentLocation: candidate.path,
                                                  fraction: totalToHash > 0 ? Double(hashed) / Double(totalToHash) : nil))
                    guard let digest = try? FileHasher.sha256(ofFileAt: candidate.path) else { continue }
                    byHash[digest, default: []].append(candidate)
                }

                for (digest, members) in byHash where members.count > 1 {
                    // Stage 4 — optional byte comparison against the first member.
                    var confirmed: [Candidate] = [members[0]]
                    for other in members.dropFirst() {
                        if !confirmByteByByte || (try? FileHasher.contentsEqual(members[0].path, other.path)) == true {
                            confirmed.append(other)
                        }
                    }
                    guard confirmed.count > 1 else { continue }
                    let items = confirmed.map { candidate -> ScanItem in
                        let verdict = policy.evaluate(candidate.path, context: .userChosenFile)
                        return ScanItem(path: candidate.path, info: candidate.info, category: .duplicates, group: digest,
                                        reason: "Identical content (SHA-256\(confirmByteByByte ? " and byte-by-byte" : "") match) to \(confirmed.count - 1) other file\(confirmed.count == 2 ? "" : "s").",
                                        safety: .caution, protectionContext: .userChosenFile,
                                        notes: verdict.message.map { [$0] } ?? [], suggestedSelection: false,
                                        duplicateGroupKey: digest)
                    }
                    sets.append(DuplicateSet(id: digest, fileSize: size, items: items.sorted { $0.path < $1.path }))
                }
            }
        }

        throttle?.report(ScanProgress(phase: "Finished", inspected: inspected, found: sets.count,
                                      foundBytes: sets.reduce(0) { $0 + $1.reclaimableBytes }, fraction: 1), force: true)
        return DuplicateScanResult(sets: sets.sorted { $0.reclaimableBytes > $1.reclaimableBytes }, inspectedCount: inspected,
                                   hashedCount: hashed, inaccessibleLocations: inaccessible, startedAt: started, finishedAt: Date())
    }

    /// Returns the IDs of duplicate sets in which every copy is selected. Cleaning is refused for those.
    public static func setsWithNoSurvivor(sets: [DuplicateSet], selected: Set<UUID>) -> [String] {
        sets.filter { set in set.items.allSatisfy { selected.contains($0.id) } }.map(\.id)
    }
}
