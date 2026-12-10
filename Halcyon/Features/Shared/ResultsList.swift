import SwiftUI
import AppKit
import HalcyonCore

/// Expandable groups of findings with per-item and per-group selection.
struct ResultsList: View {
    let model: ModuleModel
    var displayName: (ScanGroup) -> String = { $0.title }
    @State private var expanded: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LazyVStack(spacing: Theme.Spacing.s) {
            ForEach(model.groups) { group in
                GroupCard(group: group, title: displayName(group), model: model,
                          isExpanded: expanded.contains(group.id)) {
                    withAnimation(Motion.standard(reduceMotion)) {
                        if expanded.contains(group.id) { expanded.remove(group.id) } else { expanded.insert(group.id) }
                    }
                }
            }
        }
    }
}

private struct GroupCard: View {
    let group: ScanGroup
    let title: String
    let model: ModuleModel
    let isExpanded: Bool
    let toggleExpanded: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Spacing.m) {
                CheckBox(state: model.state(of: group), isEnabled: !group.selectableItems.isEmpty && !model.isBusy,
                         label: "Select all in \(title)") { model.toggle(group) }
                Button(action: toggleExpanded) {
                    HStack(spacing: Theme.Spacing.m) {
                        GroupIcon(group: group, category: model.category)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title).font(.body.weight(.semibold)).lineLimit(1)
                            Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text(Format.bytes(group.totalSize)).font(.body.monospacedDigit().weight(.medium))
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title), \(Format.bytes(group.totalSize)), \(group.items.count) items")
                .accessibilityHint(isExpanded ? "Collapse" : "Expand to review items")
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, 10)

            if isExpanded {
                Divider().padding(.leading, 48)
                VStack(spacing: 0) {
                    ForEach(group.items) { item in
                        ItemRow(item: item, model: model)
                        if item.id != group.items.last?.id { Divider().padding(.leading, 48) }
                    }
                }
                .transition(.opacity)
            }
        }
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.Radius.control + 2, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control + 2, style: .continuous).strokeBorder(Theme.cardStroke))
    }

    private var subtitle: String {
        let selected = group.items.filter { model.isSelected($0) }
        var parts = ["\(group.items.count) item\(group.items.count == 1 ? "" : "s")"]
        if !selected.isEmpty { parts.append("\(Format.bytes(selected.reduce(0) { $0 + $1.size })) selected") }
        if let sub = group.subtitle, sub != title { parts.append(sub) }
        return parts.joined(separator: " · ")
    }
}

private struct GroupIcon: View {
    let group: ScanGroup
    let category: ScanCategory

    var body: some View {
        if let app = group.items.first?.relatedApp, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
        } else {
            IconBadge(symbol: category.symbol, tint: category.tint, size: 28)
        }
    }
}

/// One finding with full disclosure: location, size, date, reason, safety and notes.
struct ItemRow: View {
    let item: ScanItem
    let model: ModuleModel
    @State private var showDetails = false

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            CheckBox(state: model.isSelected(item) ? .all : .none, isEnabled: item.isSelectable && !model.isBusy,
                     label: "Select \(item.name)") { model.toggle(item) }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.name).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
                    SafetyBadge(level: item.safety)
                    if item.confidence < .high { Pill(text: item.confidence.title, tint: Theme.amber) }
                }
                Text(Format.path(item.parentPath))
                    .font(.caption.monospaced()).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                    .textSelection(.enabled)
                if showDetails {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.reason).font(.caption).fixedSize(horizontal: false, vertical: true)
                        ForEach(item.notes, id: \.self) { note in
                            Label(note, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(Theme.amber)
                        }
                        HStack(spacing: Theme.Spacing.m) {
                            if item.kind != .file { Text("\(Format.count(item.fileCount)) files").font(.caption2) }
                            if let app = item.relatedApp { Text(app).font(.caption2.monospaced()) }
                        }
                        .foregroundStyle(.secondary)
                    }
                    .padding(.top, 2)
                } else if let note = item.notes.first {
                    Label(note, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(Theme.amber).lineLimit(1)
                }
            }
            Spacer(minLength: Theme.Spacing.m)
            VStack(alignment: .trailing, spacing: 4) {
                Text(Format.bytes(item.size)).font(.callout.monospacedDigit())
                Text(item.modified.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "—")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Menu {
                Button("Show in Finder") { Workspace.reveal(item.path) }
                Button(showDetails ? "Hide Details" : "Show Details") { showDetails.toggle() }
                Button("Copy Path") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.path, forType: .string)
                }
            } label: {
                Image(systemName: "ellipsis.circle").foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("More actions for \(item.name)")
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { showDetails.toggle() }
        .contextMenu {
            Button("Show in Finder") { Workspace.reveal(item.path) }
            Button(model.isSelected(item) ? "Deselect" : "Select") { model.toggle(item) }.disabled(!item.isSelectable)
        }
        .help(item.reason)
    }
}
