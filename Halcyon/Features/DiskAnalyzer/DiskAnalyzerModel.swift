import SwiftUI
import HalcyonCore

@MainActor
@Observable
final class DiskAnalyzerModel {
    @ObservationIgnored weak var app: AppState?
    var rootPath: String = SystemLocations.current.home
    var analysis: DiskAnalysis?
    /// Navigation stack inside the tree (node ids from the root down).
    var path: [DiskNode] = []
    var isScanning = false
    var progress = ScanProgress(phase: "")
    var errorMessage: String?
    var searchText = ""
    @ObservationIgnored private var task: Task<Void, Never>?

    var currentNode: DiskNode? { path.last ?? analysis?.root }

    var visibleChildren: [DiskNode] {
        guard let node = currentNode else { return [] }
        guard !searchText.isEmpty else { return node.children }
        return Self.search(node, text: searchText, limit: 200)
    }

    func analyze() {
        guard !isScanning else { return }
        isScanning = true
        errorMessage = nil
        progress = ScanProgress(phase: "Measuring")
        let analyzer = DiskAnalyzer(root: rootPath)
        task = Task {
            do {
                let result = try await analyzer.analyze { progress in
                    Task { @MainActor in self.progress = progress }
                }
                self.analysis = result
                self.path = []
            } catch is CancellationError {
            } catch {
                self.errorMessage = FriendlyError.describe(error)
            }
            self.isScanning = false
        }
    }

    func cancel() { task?.cancel() }

    func chooseRoot() {
        guard let chosen = Workspace.chooseFolders(message: "Choose a folder or disk to analyse.", allowsMultiple: false)?.first else { return }
        rootPath = chosen
        analysis = nil
        path = []
        analyze()
    }

    func open(_ node: DiskNode) {
        guard node.isExpandable else { return }
        path.append(node)
        searchText = ""
    }

    func goUp(to index: Int?) {
        if let index { path = Array(path.prefix(index + 1)) } else { path = [] }
    }

    static func search(_ node: DiskNode, text: String, limit: Int) -> [DiskNode] {
        var found: [DiskNode] = []
        var stack = [node]
        while let next = stack.popLast(), found.count < limit {
            for child in next.children {
                if child.kind != .aggregate && child.name.localizedCaseInsensitiveContains(text) { found.append(child) }
                stack.append(child)
            }
        }
        return found.sorted { $0.size > $1.size }
    }
}
