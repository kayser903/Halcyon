import SwiftUI
import AppKit
import HalcyonCore

struct LargeFilesView: View {
    let model: ModuleModel
    @EnvironmentObject private var settings: AppSettings

    enum Layout: String, CaseIterable { case list, grid }
    enum Sort: String, CaseIterable { case size = "Size", date = "Date", name = "Name" }

    @State private var layout: Layout = .list
    @State private var sort: Sort = .size
    @State private var kindFilter: FileKind?
    @State private var search = ""

    private let thresholds: [(String, Int)] = [("100 MB", 100), ("500 MB", 500), ("1 GB", 1024), ("5 GB", 5120)]

    var body: some View {
        ModuleScaffold(model: model, item: .largeFiles,
                       subtitle: "Find the files using the most space. Large doesn’t mean unneeded — nothing here is selected for you.") {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                ScanIntroCard(symbol: "doc.text.magnifyingglass", tint: Theme.violet, title: "Search for large files",
                              points: ["Only the folders listed below are searched",
                                       "macOS may ask once for permission to access each personal folder",
                                       "Photo libraries, repositories and backups are shown but protected",
                                       "You select every file yourself before anything happens"]) { model.scan() }
                LocationsEditor(title: "Locations", paths: $settings.largeFileRoots)
            }
        } accessory: {
            Picker("Minimum size", selection: $settings.largeFileThresholdMB) {
                ForEach(thresholds, id: \.1) { Text("Over \($0.0)").tag($0.1) }
                if !thresholds.map(\.1).contains(settings.largeFileThresholdMB) {
                    Text("Over \(settings.largeFileThresholdMB) MB").tag(settings.largeFileThresholdMB)
                }
            }
            .pickerStyle(.menu)
            .fixedSize()
            .disabled(model.isBusy)
        } results: {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                toolbar
                if layout == .list {
                    VStack(spacing: 0) {
                        ForEach(filteredItems) { item in
                            ItemRow(item: item, model: model)
                            Divider().padding(.leading, 48)
                        }
                    }
                    .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.cardStroke))
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: Theme.Spacing.m)], spacing: Theme.Spacing.m) {
                        ForEach(filteredItems) { item in LargeFileTile(item: item, model: model) }
                    }
                }
                if filteredItems.isEmpty {
                    Text("No files match the current filter.").foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: Theme.Spacing.m) {
            TextField("Search files", text: $search)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 240)
            Picker("Type", selection: $kindFilter) {
                Text("All Types").tag(FileKind?.none)
                ForEach(availableKinds, id: \.self) { kind in
                    Label(kind.title, systemImage: kind.symbol).tag(FileKind?.some(kind))
                }
            }
            .fixedSize()
            Picker("Sort", selection: $sort) {
                ForEach(Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .fixedSize()
            Spacer()
            Picker("Layout", selection: $layout) {
                Image(systemName: "list.bullet").tag(Layout.list).accessibilityLabel("List")
                Image(systemName: "square.grid.2x2").tag(Layout.grid).accessibilityLabel("Grid")
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .labelsHidden()
        }
    }

    private var availableKinds: [FileKind] {
        FileKind.allCases.filter { kind in model.allItems.contains { $0.group == kind.rawValue } }
    }

    private var filteredItems: [ScanItem] {
        var items = model.allItems
        if let kindFilter { items = items.filter { $0.group == kindFilter.rawValue } }
        if !search.isEmpty { items = items.filter { $0.name.localizedCaseInsensitiveContains(search) || $0.path.localizedCaseInsensitiveContains(search) } }
        switch sort {
        case .size: items.sort { $0.size > $1.size }
        case .date: items.sort { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        case .name: items.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        return items
    }
}

private struct LargeFileTile: View {
    let item: ScanItem
    let model: ModuleModel

    var body: some View {
        let kind = FileKind(rawValue: item.group) ?? .other
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack {
                Image(nsImage: NSWorkspace.shared.icon(forFile: item.path)).resizable().frame(width: 40, height: 40)
                Spacer()
                CheckBox(state: model.isSelected(item) ? .all : .none, isEnabled: item.isSelectable && !model.isBusy,
                         label: "Select \(item.name)") { model.toggle(item) }
            }
            Text(item.name).font(.callout.weight(.medium)).lineLimit(2).truncationMode(.middle)
            Text(Format.bytes(item.size)).font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
            HStack {
                Label(kind.title, systemImage: kind.symbol).font(.caption).foregroundStyle(kind.tint)
                Spacer()
                Button { Workspace.reveal(item.path) } label: { Image(systemName: "magnifyingglass.circle") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Show in Finder")
                    .accessibilityLabel("Show \(item.name) in Finder")
            }
            if !item.isSelectable { SafetyBadge(level: .protected) }
        }
        .padding(Theme.Spacing.m)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
            .strokeBorder(model.isSelected(item) ? Theme.accent : Theme.cardStroke, lineWidth: model.isSelected(item) ? 2 : 1))
        .help(item.notes.first ?? item.reason)
    }
}

/// Editable list of folders (used for Large Files, Duplicates and Settings).
struct LocationsEditor: View {
    let title: String
    @Binding var paths: [String]

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    Button {
                        if let chosen = Workspace.chooseFolders(message: "Choose folders or drives to include.") {
                            paths = Array(Set(paths + chosen)).sorted()
                        }
                    } label: { Label("Add…", systemImage: "plus") }
                    .buttonStyle(SecondaryButtonStyle())
                }
                if paths.isEmpty {
                    Text("No locations selected.").font(.callout).foregroundStyle(.secondary)
                }
                ForEach(paths, id: \.self) { path in
                    HStack {
                        Image(systemName: "folder").foregroundStyle(Theme.accent)
                        Text(Format.path(path)).font(.callout).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button { paths.removeAll { $0 == path } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain).foregroundStyle(.secondary)
                            .accessibilityLabel("Remove \(PathUtilities.lastComponent(path))")
                    }
                }
            }
        }
    }
}
