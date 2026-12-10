import SwiftUI
import HalcyonCore

struct HistoryView: View {
    @Environment(AppState.self) private var app
    @State private var confirmClear = false
    @State private var selected: HistoryRecord?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            PageHeader(title: "Scan History", subtitle: "Summaries of past scans and cleanups, stored only on this Mac. File names are never recorded.",
                       symbol: "clock.arrow.circlepath", tint: Theme.slate) {
                Button("Clear History…") { confirmClear = true }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(app.historyRecords.isEmpty)
            }
            InfoBanner(kind: .info, text: "“Identified” is what a scan found. “Selected” is what you chose. “Moved to Trash” is what Halcyon actually moved. Space is freed only when you empty the Trash, which Halcyon never does for you.")
            if app.historyRecords.isEmpty {
                Card { EmptyStateView(symbol: "clock", title: "No history yet", message: "Your scans and cleanups will appear here.") }
            } else {
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(app.historyRecords) { record in
                            Button { selected = record } label: { HistoryRow(record: record) }
                                .buttonStyle(.plain)
                            Divider()
                        }
                    }
                }
            }
        }
        .pageContainer()
        .confirmationDialog("Clear all history?", isPresented: $confirmClear) {
            Button("Clear History", role: .destructive) { Task { await app.clearHistory() } }
        } message: {
            Text("This removes Halcyon’s scan summaries. It does not affect any files.")
        }
        .sheet(item: $selected) { record in HistoryDetailSheet(record: record) }
    }
}

private struct HistoryRow: View {
    let record: HistoryRecord

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            IconBadge(symbol: symbol, tint: tint, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.medium))
                Text(record.categories.map(\.title).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(primaryFigure).font(.callout.monospacedDigit())
            Text(Format.date(record.date)).font(.caption).foregroundStyle(.secondary).frame(width: 150, alignment: .trailing)
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private var title: String {
        switch record.kind {
        case .smartScan: "Smart Scan"
        case .moduleScan: "Scan"
        case .cleanup: "Cleanup"
        case .malwareScan: "Malware Scan"
        }
    }
    private var symbol: String {
        switch record.kind {
        case .smartScan: "sparkles"
        case .moduleScan: "magnifyingglass"
        case .cleanup: "trash"
        case .malwareScan: "shield.lefthalf.filled"
        }
    }
    private var tint: Color {
        switch record.kind {
        case .smartScan: Theme.teal
        case .moduleScan: Theme.sky
        case .cleanup: Theme.coral
        case .malwareScan: Theme.leaf
        }
    }
    private var primaryFigure: String {
        switch record.kind {
        case .cleanup: "\(Format.bytes(record.trashedBytes ?? 0)) moved"
        case .malwareScan: "\(record.threatsFound ?? 0) detections"
        default: "\(Format.bytes(record.identifiedBytes)) identified"
        }
    }
}

private struct HistoryDetailSheet: View {
    let record: HistoryRecord
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            Text("Report").font(.title2.weight(.bold))
            Grid(alignment: .leading, horizontalSpacing: Theme.Spacing.l, verticalSpacing: 6) {
                row("Date", Format.date(record.date))
                row("Duration", Format.duration(record.duration))
                row("Categories", record.categories.map(\.title).joined(separator: ", "))
                if record.kind != .cleanup {
                    row("Items identified", Format.count(record.itemsIdentified))
                    row("Identified space", Format.bytes(record.identifiedBytes))
                }
                if let selected = record.selectedBytes { row("Selected space", Format.bytes(selected)) }
                if let trashed = record.trashedBytes { row("Moved to Trash", Format.bytes(trashed) + " (\(record.trashedCount ?? 0) items)") }
                if let skipped = record.skippedCount { row("Skipped", Format.count(skipped)) }
                if let failed = record.failedCount { row("Failed", Format.count(failed)) }
                if let files = record.filesScanned { row("Files scanned", Format.count(files)) }
                if let threats = record.threatsFound { row("Detections", Format.count(threats)) }
            }
            .font(.callout)
            Text("Items removed outside Halcyon (for example by emptying the Trash) are not tracked.")
                .font(.caption).foregroundStyle(.secondary)
            HStack { Spacer(); Button("Done") { dismiss() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction) }
        }
        .padding(28)
        .frame(width: 440)
    }

    private func row(_ title: String, _ value: String) -> some View {
        GridRow { Text(title).foregroundStyle(.secondary); Text(value) }
    }
}
