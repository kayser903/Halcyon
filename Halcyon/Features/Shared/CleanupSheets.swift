import SwiftUI
import HalcyonCore

/// The final confirmation before anything is moved. It lists exactly what will happen.
/// There is deliberately no "don't ask again" option.
struct CleanupConfirmationSheet: View {
    let plans: [CleanupPlan]
    let onConfirm: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showItems = false

    private var items: [ScanItem] { plans.flatMap(\.items) }
    private var total: Int64 { plans.reduce(0) { $0 + $1.totalBytes } }
    private var issues: [String] { plans.flatMap(\.blockingIssues) }
    private var cautionCount: Int { plans.reduce(0) { $0 + $1.cautionCount } }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            HStack(spacing: Theme.Spacing.m) {
                IconBadge(symbol: "trash", tint: Theme.coral, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Review before cleaning").font(.title2.weight(.bold))
                    Text("You’re about to move \(Format.count(items.count)) item\(items.count == 1 ? "" : "s") to the Trash, recovering approximately \(Format.bytes(total)) once the Trash is emptied.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                ForEach(plans) { plan in
                    HStack {
                        Image(systemName: plan.category.symbol).foregroundStyle(plan.category.tint).frame(width: 20)
                        Text(plan.category.title)
                        Spacer()
                        Text("\(plan.items.count) items").foregroundStyle(.secondary)
                        Text(Format.bytes(plan.totalBytes)).monospacedDigit().frame(minWidth: 80, alignment: .trailing)
                    }
                    .font(.callout)
                }
            }
            .padding(Theme.Spacing.m)
            .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))

            if cautionCount > 0 {
                InfoBanner(kind: .warning, text: "\(cautionCount) selected item\(cautionCount == 1 ? " is" : "s are") marked “Use caution” and may contain your data. Make sure you no longer need \(cautionCount == 1 ? "it" : "them").")
            }
            ForEach(issues, id: \.self) { InfoBanner(kind: .error, text: $0) }
            InfoBanner(kind: .info, text: "Each item is checked again just before it is moved. Anything that changed since the scan is skipped. You can restore items with “Put Back” in the Trash.")

            DisclosureGroup("Show all \(items.count) items", isExpanded: $showItems) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(items) { item in
                            HStack {
                                Text(Format.path(item.path)).font(.caption.monospaced()).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(Format.bytes(item.size)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .frame(maxHeight: 180)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(SecondaryButtonStyle())
                Button("Move to Trash") {
                    onConfirm()
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle(tint: Theme.coral))
                .disabled(!issues.isEmpty || items.isEmpty)
                .accessibilityHint("Moves the listed items to the Trash")
            }
        }
        .padding(28)
        .frame(width: 560)
    }
}

/// Honest completion report: what moved, what was skipped, what failed, and why.
struct CleanupReportSheet: View {
    let reports: [CleanupReport]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    private var trashed: [CleanupItemResult] { reports.flatMap(\.trashed) }
    private var skipped: [CleanupItemResult] { reports.flatMap(\.skipped) }
    private var failed: [CleanupItemResult] { reports.flatMap(\.failed) }
    private var trashedBytes: Int64 { reports.reduce(0) { $0 + $1.trashedBytes } }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            HStack(spacing: Theme.Spacing.m) {
                Image(systemName: failed.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(failed.isEmpty ? Theme.leaf : Theme.amber)
                    .scaleEffect(appeared || reduceMotion ? 1 : 0.6)
                    .opacity(appeared || reduceMotion ? 1 : 0)
                VStack(alignment: .leading, spacing: 2) {
                    Text(trashed.isEmpty ? "Nothing was moved" : "Cleanup complete").font(.title2.weight(.bold))
                    Text("\(Format.bytes(trashedBytes)) moved to the Trash. Empty the Trash in Finder to free the space.")
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: Theme.Spacing.m) {
                summary("Moved to Trash", trashed.count, Theme.leaf)
                summary("Skipped", skipped.count, Theme.amber)
                summary("Failed", failed.count, Theme.coral)
            }
            if !skipped.isEmpty || !failed.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(failed + skipped) { result in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(result.item.name).font(.callout.weight(.medium))
                                Text(reason(result)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxHeight: 220)
            }
            HStack {
                Button("Open Trash") { Workspace.openTrash() }.buttonStyle(SecondaryButtonStyle())
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(width: 520)
        .onAppear { withAnimation(.spring(duration: 0.5, bounce: 0.35)) { appeared = true } }
    }

    private func summary(_ title: String, _ count: Int, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(count)").font(.system(.title, design: .rounded).weight(.semibold)).foregroundStyle(count == 0 ? AnyShapeStyle(.secondary) : AnyShapeStyle(tint))
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.m)
        .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
    }

    private func reason(_ result: CleanupItemResult) -> String {
        switch result.outcome {
        case .movedToTrash: "Moved to the Trash."
        case .skipped(let reason): "Skipped: \(reason)"
        case .failed(let reason): "Failed: \(reason)"
        }
    }
}
