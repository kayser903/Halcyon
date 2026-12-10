import SwiftUI
import HalcyonCore

/// Runs several independent module scans in sequence. Smart Scan never deletes anything:
/// its results live in each module, and cleaning requires the user to explicitly include
/// each category and then confirm.
@MainActor
@Observable
final class SmartScanModel {
    @ObservationIgnored weak var app: AppState?
    var isRunning = false
    var currentCategory: ScanCategory?
    var completed: [ScanCategory] = []
    var startedAt: Date?
    var finishedAt: Date?
    /// Categories the user explicitly included in "Clean Selected". Always empty after a scan.
    var includedInCleanup: Set<ScanCategory> = []
    var isCleaning = false
    var reports: [CleanupReport] = []
    @ObservationIgnored private var task: Task<Void, Never>?

    static let supported: [ScanCategory] = [.systemJunk, .appCache, .browserCache, .leftovers, .largeFiles, .duplicates]

    func run() {
        guard !isRunning, let app else { return }
        let categories = Self.supported.filter { app.settings.smartScanCategories.contains($0) }
        guard !categories.isEmpty else { return }
        isRunning = true
        completed = []
        includedInCleanup = []
        reports = []
        startedAt = Date()
        finishedAt = nil
        task = Task { [weak self] in
            for category in categories {
                guard let self, !Task.isCancelled, let module = app.model(for: category) else { break }
                self.currentCategory = category
                module.scan()
                // Wait for this module to finish before starting the next (keeps disk I/O sequential).
                while module.phase == .scanning {
                    try? await Task.sleep(for: .milliseconds(150))
                    if Task.isCancelled { module.cancel() }
                }
                self.completed.append(category)
            }
            guard let self else { return }
            self.currentCategory = nil
            self.isRunning = false
            self.finishedAt = Date()
            app.lastSmartScan = self.finishedAt
            let modules = categories.compactMap { app.model(for: $0) }
            app.record(HistoryRecord(kind: .smartScan, duration: self.finishedAt!.timeIntervalSince(self.startedAt ?? Date()),
                                     categories: categories,
                                     itemsIdentified: modules.reduce(0) { $0 + ($1.result?.itemCount ?? 0) },
                                     identifiedBytes: modules.reduce(0) { $0 + $1.totalBytes }))
        }
    }

    func cancel() {
        task?.cancel()
        if let category = currentCategory { app?.model(for: category)?.cancel() }
    }

    /// Plans for every category the user explicitly included, each containing only that category's selection.
    func plans() -> [CleanupPlan] {
        guard let app else { return [] }
        return Self.supported
            .filter { includedInCleanup.contains($0) }
            .compactMap { app.model(for: $0)?.makePlan() }
            .filter { !$0.items.isEmpty }
    }

    /// Executes the confirmed plans one category at a time. Each category is its own cleanup request.
    func perform(_ plans: [CleanupPlan]) async {
        guard let app, !isCleaning else { return }
        isCleaning = true
        reports = []
        for plan in plans {
            guard let module = app.model(for: plan.category) else { continue }
            if let report = await module.perform(plan) { reports.append(report) }
        }
        includedInCleanup = []
        isCleaning = false
    }
}
