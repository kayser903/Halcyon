import SwiftUI
import AppKit
import HalcyonCore

struct UninstallerView: View {
    @Bindable var model: UninstallerModel

    var body: some View {
        HSplitView {
            appList
                .frame(minWidth: 280, idealWidth: 320, maxWidth: 420)
            detail
                .frame(minWidth: 420, maxWidth: .infinity)
        }
        .task { if model.apps.isEmpty { model.loadApps() } }
    }

    private var appList: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("Applications").font(.title3.weight(.bold))
                TextField("Search apps", text: $model.searchText).textFieldStyle(.roundedBorder)
            }
            .padding(Theme.Spacing.m)
            if model.isLoading && model.apps.isEmpty {
                VStack(spacing: Theme.Spacing.s) {
                    ProgressView()
                    Text("Reading applications… \(model.loadProgress.inspected)").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.filteredApps, selection: Binding(get: { model.selectedAppID }, set: { id in
                    if let id, let row = model.apps.first(where: { $0.id == id }) { model.select(row) }
                })) { row in
                    AppListRow(row: row).tag(row.id)
                }
                .listStyle(.inset)
            }
            if let error = model.errorMessage {
                InfoBanner(kind: .error, text: error).padding(Theme.Spacing.s)
            }
        }
    }

    @ViewBuilder private var detail: some View {
        if let row = model.selectedApp, !row.app.canUninstall {
            EmptyStateView(symbol: "lock.shield", title: "\(row.app.name) can’t be removed",
                           message: "This app is part of macOS or made by Apple, so Halcyon does not offer to remove it.")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let row = model.selectedApp {
            ModuleScaffold(model: model.module, item: .uninstaller,
                           subtitle: "Review everything that belongs to \(row.app.name). Select what to remove, then confirm.",
                           scanTitle: "Find Files") {
                EmptyView()
            } accessory: {
                Button("Show in Finder") { Workspace.reveal(row.app.path) }.buttonStyle(SecondaryButtonStyle())
            } results: {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    AppHeaderCard(row: row)
                    if Workspace.isRunning(bundleID: row.app.bundleIdentifier ?? "") {
                        InfoBanner(kind: .warning, text: "\(row.app.name) is running. Quit it before uninstalling — Halcyon will not close it for you.")
                    }
                    ResultsList(model: model.module)
                }
            }
        } else {
            EmptyStateView(symbol: "xmark.app", title: "Choose an application",
                           message: "Select an app on the left to see its bundle and the support files that belong to it. Apps that are part of macOS can’t be removed.")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct AppListRow: View {
    let row: AppRow

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: row.app.path)).resizable().frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.app.name).lineLimit(1)
                Text([row.app.version.map { "v\($0)" }, row.developer].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if row.app.canUninstall {
                Text(Format.bytes(row.app.size)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            } else {
                Image(systemName: "lock.fill").foregroundStyle(.tertiary).help("Part of macOS or made by Apple")
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

private struct AppHeaderCard: View {
    let row: AppRow

    var body: some View {
        Card {
            HStack(spacing: Theme.Spacing.l) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: row.app.path)).resizable().frame(width: 64, height: 64)
                Grid(alignment: .leading, horizontalSpacing: Theme.Spacing.l, verticalSpacing: 4) {
                    GridRow { Text("Version").foregroundStyle(.secondary); Text(row.app.version ?? "Unknown") }
                    GridRow { Text("Developer").foregroundStyle(.secondary); Text(row.developer ?? "Unknown (unsigned or unreadable)") }
                    GridRow { Text("Bundle ID").foregroundStyle(.secondary); Text(row.app.bundleIdentifier ?? "—").textSelection(.enabled) }
                    GridRow { Text("Location").foregroundStyle(.secondary); Text(Format.path(row.app.path)).lineLimit(1).truncationMode(.middle) }
                    GridRow { Text("Size").foregroundStyle(.secondary); Text(Format.bytes(row.app.size)) }
                    if row.app.isFromAppStore {
                        GridRow { Text("Source").foregroundStyle(.secondary); Text("Mac App Store") }
                    }
                }
                .font(.callout)
            }
        }
    }
}
