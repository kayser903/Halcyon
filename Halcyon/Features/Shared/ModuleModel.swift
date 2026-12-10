import SwiftUI
import HalcyonCore

/// A cleanup the user is about to confirm: exactly the selected items of one category.
struct CleanupPlan: Identifiable {
    let id = UUID()
    let category: ScanCategory
    let items: [ScanItem]
    let duplicateKeepers: [String: [ScanItem]]
    /// Problems that prevent this cleanup (e.g. every duplicate copy selected).
    let blockingIssues: [String]

    var totalBytes: Int64 { items.reduce(0) { $0 + $1.size } }
    var cautionCount: Int { items.filter { $0.safety >= .caution }.count }
}

/// Shared state machine for every scan → review → select → confirm → clean module.
///
/// Selection is held here as a set of IDs. The only ways to change it are explicit user actions
/// (toggle, group, select-all, deselect-all) and the initial suggestion of `.safe` items after a scan.
@MainActor
@Observable
final class ModuleModel {
    enum Phase: Equatable {
        case idle, scanning, ready, cleaning, failed(String)
    }

    typealias Operation = @Sendable (@escaping ProgressHandler) async throws -> ModuleScanResult

    let category: ScanCategory
    var phase: Phase = .idle
    var progress = ScanProgress(phase: "")
    var result: ModuleScanResult?
    var selection: Set<UUID> = []
    var lastReport: CleanupReport?
    var lastScanDate: Date?
    var cleanupProgress: (done: Int, total: Int) = (0, 0)

    /// Builds the scan operation on the main actor (so it can snapshot running apps, settings …).
    @ObservationIgnored var makeOperation: (@MainActor () -> Operation)?
    /// Chooses the initial selection after a scan. Defaults to the scanner's `.safe` suggestions.
    @ObservationIgnored var initialSelection: (ModuleScanResult) -> Set<UUID> = { result in
        Set(result.allItems.filter(\.suggestedSelection).map(\.id))
    }
    @ObservationIgnored var onScanFinished: ((ModuleScanResult) -> Void)?
    @ObservationIgnored var onCleanupFinished: ((CleanupReport) -> Void)?
    @ObservationIgnored var makeCleanupService: (@MainActor () -> CleanupService)?
    @ObservationIgnored private var task: Task<Void, Never>?

    init(category: ScanCategory) {
        self.category = category
    }

    var isBusy: Bool { phase == .scanning || phase == .cleaning }
    var groups: [ScanGroup] { result?.groups ?? [] }
    var allItems: [ScanItem] { result?.allItems ?? [] }
    var selectedItems: [ScanItem] { allItems.filter { selection.contains($0.id) && $0.isSelectable } }
    var selectedBytes: Int64 { selectedItems.reduce(0) { $0 + $1.size } }
    var totalBytes: Int64 { result?.totalSize ?? 0 }

    // MARK: Scanning

    func scan() {
        guard !isBusy, let makeOperation else { return }
        let operation = makeOperation()
        phase = .scanning
        progress = ScanProgress(phase: "Preparing…")
        task = Task {
            do {
                let result = try await operation { progress in
                    Task { @MainActor in
                        guard self.phase == .scanning else { return }
                        self.progress = progress
                    }
                }
                self.apply(result)
            } catch is CancellationError {
                self.phase = self.result == nil ? .idle : .ready
            } catch {
                self.phase = .failed(FriendlyError.describe(error))
            }
        }
    }

    func cancel() {
        task?.cancel()
    }

    func apply(_ result: ModuleScanResult) {
        self.result = result
        selection = initialSelection(result)
        lastScanDate = result.finishedAt
        phase = .ready
        onScanFinished?(result)
    }

    func reset() {
        task?.cancel()
        result = nil
        selection = []
        phase = .idle
    }

    // MARK: Selection — only explicit user actions

    func isSelected(_ item: ScanItem) -> Bool { selection.contains(item.id) }

    func toggle(_ item: ScanItem) {
        guard item.isSelectable else { return }
        if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
    }

    func state(of group: ScanGroup) -> CheckState {
        let selectable = group.selectableItems
        let count = selectable.filter { selection.contains($0.id) }.count
        if count == 0 { return .none }
        return count == selectable.count ? .all : .some
    }

    func toggle(_ group: ScanGroup) {
        let ids = group.selectableItems.map(\.id)
        if state(of: group) == .all { selection.subtract(ids) } else { selection.formUnion(ids) }
    }

    func selectAll() {
        selection = Set(allItems.filter(\.isSelectable).map(\.id))
    }

    func deselectAll() {
        selection = []
    }

    var overallState: CheckState {
        let selectable = allItems.filter(\.isSelectable)
        let count = selectable.filter { selection.contains($0.id) }.count
        if count == 0 { return .none }
        return count == selectable.count ? .all : .some
    }

    // MARK: Cleanup

    /// Builds the plan shown in the confirmation dialog.
    func makePlan() -> CleanupPlan {
        let items = selectedItems
        var keepers: [String: [ScanItem]] = [:]
        var issues: [String] = []
        if category == .duplicates {
            for group in groups {
                let chosen = group.items.filter { selection.contains($0.id) }
                guard !chosen.isEmpty else { continue }
                let kept = group.items.filter { !selection.contains($0.id) }
                if kept.isEmpty {
                    issues.append("All copies of “\(group.title)” are selected. Keep at least one copy.")
                } else {
                    keepers[group.id] = kept
                }
            }
        }
        return CleanupPlan(category: category, items: items, duplicateKeepers: keepers, blockingIssues: issues)
    }

    /// Runs a plan the user has just confirmed.
    func perform(_ plan: CleanupPlan) async -> CleanupReport? {
        guard plan.blockingIssues.isEmpty, !plan.items.isEmpty, let makeCleanupService, !isBusy else { return nil }
        let service = makeCleanupService()
        let confirmation = CleanupConfirmation(category: plan.category, itemIDs: Set(plan.items.map(\.id)))
        let request = CleanupRequest(category: plan.category, items: plan.items, confirmation: confirmation, duplicateKeepers: plan.duplicateKeepers)
        phase = .cleaning
        cleanupProgress = (0, plan.items.count)
        do {
            let report = try await service.execute(request) { done, total in
                Task { @MainActor in self.cleanupProgress = (done, total) }
            }
            lastReport = report
            removeCleaned(report)
            phase = .ready
            onCleanupFinished?(report)
            return report
        } catch {
            phase = .failed(FriendlyError.describe(error))
            return nil
        }
    }

    /// After cleanup, items that were moved to the Trash disappear from the results.
    private func removeCleaned(_ report: CleanupReport) {
        guard let result else { return }
        let gone = Set(report.trashed.map(\.item.id))
        selection.subtract(report.results.map(\.item.id))
        let groups = result.groups.map { ScanGroup(id: $0.id, title: $0.title, subtitle: $0.subtitle, items: $0.items.filter { !gone.contains($0.id) }) }
        self.result = ModuleScanResult(category: result.category, groups: groups, inspectedCount: result.inspectedCount,
                                       inaccessibleLocations: result.inaccessibleLocations, warnings: result.warnings,
                                       startedAt: result.startedAt, finishedAt: result.finishedAt)
    }
}
