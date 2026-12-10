import SwiftUI
import HalcyonCore

struct SecurityOverviewView: View {
    @Environment(AppState.self) private var app
    @State private var checks: [SecurityCheck] = []
    @State private var loading = true
    @State private var fullDiskAccess = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            PageHeader(title: "Security Overview", subtitle: "A read-only look at the protections built into macOS. Halcyon changes none of these settings.",
                       symbol: "lock.shield", tint: Theme.leaf) {
                Button("Refresh") { Task { await load() } }.buttonStyle(SecondaryButtonStyle()).disabled(loading)
            }
            if loading {
                HStack { ProgressView().controlSize(.small); Text("Checking…").foregroundStyle(.secondary) }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: Theme.Spacing.m)], spacing: Theme.Spacing.m) {
                ForEach(checks) { check in
                    Card(padding: Theme.Spacing.m) {
                        HStack(alignment: .top, spacing: Theme.Spacing.m) {
                            IconBadge(symbol: check.symbol, tint: tint(check.status), size: 36)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(check.title).font(.headline)
                                    Spacer()
                                    Image(systemName: icon(check.status)).foregroundStyle(tint(check.status))
                                        .accessibilityLabel(label(check.status))
                                }
                                Text(check.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            Card {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    SectionTitle(title: "Halcyon’s own access")
                    Label(fullDiskAccess ? "Full Disk Access appears to be granted (detected by a test read)." :
                            "Full Disk Access is not granted. Most features work without it; Safari’s cache and some protected folders are skipped.",
                          systemImage: fullDiskAccess ? "checkmark.circle" : "info.circle")
                        .font(.callout)
                    HStack {
                        Button("Open Privacy & Security") { Workspace.openSettings(.privacySecurity) }.buttonStyle(SecondaryButtonStyle())
                        Button("Software Update") { Workspace.openSettings(.softwareUpdate) }.buttonStyle(SecondaryButtonStyle())
                    }
                    Text("Halcyon can’t list available system updates through a supported API, so it links to Software Update instead.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Card {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    SectionTitle(title: "Malware scanning")
                    Text(malwareSummary).font(.callout).foregroundStyle(.secondary)
                    Button("Open Malware Scanner") { app.navigation = .malware }.buttonStyle(.link)
                }
            }
        }
        .pageContainer()
        .task { await load() }
    }

    private var malwareSummary: String {
        if let summary = app.malware.lastSummary {
            return "Last scan \(Format.relative(summary.finishedAt)): \(Format.count(summary.scannedFiles)) files checked, \(summary.threats.count) detection\(summary.threats.count == 1 ? "" : "s")."
        }
        return "No malware scan has been performed in this session."
    }

    private func load() async {
        loading = true
        checks = await SecurityPosture.evaluate()
        fullDiskAccess = PermissionProbe.fullDiskAccessLikelyGranted(home: app.locations.home)
        loading = false
    }

    private func tint(_ status: SecurityCheck.Status) -> Color {
        switch status { case .good: Theme.leaf; case .attention: Theme.amber; case .unknown: Theme.slate }
    }

    private func icon(_ status: SecurityCheck.Status) -> String {
        switch status { case .good: "checkmark.circle.fill"; case .attention: "exclamationmark.circle.fill"; case .unknown: "questionmark.circle" }
    }

    private func label(_ status: SecurityCheck.Status) -> String {
        switch status { case .good: "Good"; case .attention: "Needs attention"; case .unknown: "Unknown" }
    }
}
