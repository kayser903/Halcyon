import SwiftUI
import HalcyonCore

struct AppRow: Identifiable, Hashable {
    let app: InstalledApp
    var developer: String?
    var id: String { app.id }
}

@MainActor
@Observable
final class UninstallerModel {
    @ObservationIgnored weak var app: AppState?
    var apps: [AppRow] = []
    var isLoading = false
    var loadProgress = ScanProgress(phase: "")
    var selectedAppID: String?
    var searchText = ""
    var errorMessage: String?
    /// Review/clean state for the currently selected application's removal plan.
    let module = ModuleModel(category: .uninstaller)
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init() {
        module.initialSelection = { result in
            // The app bundle itself (the user chose to uninstall it) plus high-confidence, regenerable files.
            var ids = Set(result.allItems.filter(\.suggestedSelection).map(\.id))
            if let bundle = result.groups.first(where: { $0.id == "bundle" })?.items.first, bundle.isSelectable { ids.insert(bundle.id) }
            return ids
        }
    }

    var selectedApp: AppRow? { apps.first { $0.id == selectedAppID } }

    var filteredApps: [AppRow] {
        guard !searchText.isEmpty else { return apps }
        return apps.filter { $0.app.name.localizedCaseInsensitiveContains(searchText) || ($0.app.bundleIdentifier ?? "").localizedCaseInsensitiveContains(searchText) }
    }

    func loadApps() {
        guard !isLoading, let state = app else { return }
        isLoading = true
        errorMessage = nil
        let roots = AppInventory.defaultRoots(locations: state.locations)
        loadTask = Task {
            do {
                let inventory = try await AppInventory(searchRoots: roots).scan { progress in
                    Task { @MainActor in self.loadProgress = progress }
                }
                let rows = await Task.detached(priority: .utility) {
                    inventory.map { AppRow(app: $0, developer: CodeSignature.details(forBundleAt: $0.path)?.developer) }
                }.value
                self.apps = rows
            } catch is CancellationError {
            } catch {
                self.errorMessage = FriendlyError.describe(error)
            }
            self.isLoading = false
        }
    }

    func select(_ row: AppRow) {
        guard let state = app, !module.isBusy else { return }
        selectedAppID = row.id
        module.reset()
        guard row.app.canUninstall else { return }
        let installed = apps.map(\.app)
        let policy = state.policy
        let locations = state.locations
        let target = row.app
        module.makeOperation = {
            let planner = UninstallPlanner(locations: locations, policy: policy, installedApps: installed)
            return { _ in
                let started = Date()
                let groups = try planner.plan(for: target)
                return ModuleScanResult(category: .uninstaller, groups: groups, inspectedCount: groups.reduce(0) { $0 + $1.items.count }, startedAt: started)
            }
        }
        module.makeCleanupService = { [weak state] in
            state?.cleanupService(for: .uninstaller) ?? CleanupService(policy: policy, trash: SystemTrash())
        }
        module.onCleanupFinished = { [weak self, weak state] report in
            state?.recordCleanup(report)
            // If the bundle itself went to the Trash, drop the app from the list.
            if report.trashed.contains(where: { $0.item.path == target.path }) {
                self?.apps.removeAll { $0.app.path == target.path }
                self?.selectedAppID = nil
            }
        }
        module.scan()
    }
}
