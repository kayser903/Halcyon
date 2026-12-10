import SwiftUI
import AppKit
import HalcyonCore

struct DuplicatesView: View {
    let model: ModuleModel
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        ModuleScaffold(model: model, item: .duplicates,
                       subtitle: "Find files with identical content. You decide which copy to keep — Halcyon never chooses for you.",
                       emptyMessage: "No duplicate files were found in the selected locations.") {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                ScanIntroCard(symbol: "square.on.square", tint: Theme.indigo, title: "Find identical files",
                              points: ["Files are compared by size, then SHA-256, then byte by byte",
                                       "Files with the same name but different content are never matched",
                                       "Photo libraries, app containers, repositories and system folders are skipped",
                                       "At least one copy of every file is always kept"]) { model.scan() }
                LocationsEditor(title: "Locations", paths: $settings.duplicateRoots)
                Toggle("Confirm matches byte by byte (slower, extra certainty)", isOn: $settings.duplicateByteComparison)
                    .toggleStyle(.checkbox)
            }
        } results: {
            LazyVStack(spacing: Theme.Spacing.m) {
                ForEach(model.groups) { group in DuplicateGroupCard(group: group, model: model) }
            }
        }
    }
}

private struct DuplicateGroupCard: View {
    let group: ScanGroup
    let model: ModuleModel

    private var allSelected: Bool { group.items.allSatisfy { model.isSelected($0) } }
    private var fileSize: Int64 { group.items.first?.size ?? 0 }

    var body: some View {
        Card(padding: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                HStack(spacing: Theme.Spacing.m) {
                    if let first = group.items.first {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: first.path)).resizable().frame(width: 32, height: 32)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.title).font(.headline).lineLimit(1)
                        Text("\(group.items.count) identical copies · \(Format.bytes(fileSize)) each · \(Format.bytes(fileSize * Int64(group.items.count - 1))) reclaimable")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                if allSelected {
                    InfoBanner(kind: .error, text: "Every copy is selected. Deselect at least one copy to keep.")
                }
                ForEach(group.items) { item in
                    HStack(spacing: Theme.Spacing.m) {
                        CheckBox(state: model.isSelected(item) ? .all : .none, isEnabled: item.isSelectable && !model.isBusy,
                                 label: "Select copy at \(item.parentPath)") { model.toggle(item) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Format.path(item.path)).font(.callout.monospaced()).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                            Text("Modified \(Format.date(item.modified))").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !model.isSelected(item) { Pill(text: "Keeping", tint: Theme.leaf) }
                        Button("Keep Only This") { keepOnly(item) }
                            .buttonStyle(.link).font(.caption)
                            .disabled(model.isBusy)
                            .help("Selects every other copy in this group for cleaning")
                        Button { Workspace.reveal(item.path) } label: { Image(systemName: "magnifyingglass.circle") }
                            .buttonStyle(.plain).foregroundStyle(.secondary)
                            .accessibilityLabel("Show in Finder")
                    }
                    .padding(.vertical, 3)
                }
            }
        }
    }

    /// Explicit user action: keep this copy, select the others.
    private func keepOnly(_ keeper: ScanItem) {
        for item in group.items where item.isSelectable {
            let shouldSelect = item.id != keeper.id
            if model.isSelected(item) != shouldSelect { model.toggle(item) }
        }
    }
}
