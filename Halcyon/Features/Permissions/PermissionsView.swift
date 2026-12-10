import SwiftUI
import HalcyonCore

struct PermissionsView: View {
    @Environment(AppState.self) private var app
    @State private var fullDiskAccess = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            PageHeader(title: "Permissions", subtitle: "What each feature can see, why, and what Halcyon does with it. Every feature works with whatever access you choose to give.",
                       symbol: "hand.raised", tint: Theme.slate)

            Card {
                HStack(alignment: .top, spacing: Theme.Spacing.l) {
                    IconBadge(symbol: fullDiskAccess ? "checkmark.shield" : "shield", tint: fullDiskAccess ? Theme.leaf : Theme.amber, size: 44)
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        Text("Full Disk Access").font(.headline)
                        Text(fullDiskAccess
                             ? "Appears to be granted (detected by a test read). You can revoke it at any time."
                             : "Not granted. That’s fine — Halcyon works without it. It is only needed to measure Safari’s cache and a few other protected folders.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Text("To change it: System Settings → Privacy & Security → Full Disk Access, then turn Halcyon on or off. You may need to quit and reopen Halcyon afterwards.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button("Open Full Disk Access Settings") { Workspace.openSettings(.fullDiskAccess) }.buttonStyle(SecondaryButtonStyle())
                            Button("Files & Folders Settings") { Workspace.openSettings(.filesAndFolders) }.buttonStyle(SecondaryButtonStyle())
                            Button("Check Again") { refresh() }.buttonStyle(.link)
                        }
                    }
                }
            }

            ForEach(PermissionCatalog.all) { requirement in
                Card(padding: Theme.Spacing.m + 4) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        Label(requirement.feature, systemImage: requirement.symbol).font(.headline).foregroundStyle(Theme.accent)
                        Grid(alignment: .topLeading, horizontalSpacing: Theme.Spacing.l, verticalSpacing: 4) {
                            row("Needs", requirement.needs)
                            row("Why", requirement.why)
                            row("Inspects", requirement.inspects)
                            row("Access", requirement.access)
                            row("Your data", requirement.usage)
                        }
                        .font(.callout)
                    }
                }
            }

            InfoBanner(kind: .info, text: "Halcyon never bypasses App Sandbox, System Integrity Protection, privacy consent (TCC) or file permissions, and never asks for an administrator password for cleaning.")
        }
        .pageContainer()
        .onAppear { refresh() }
    }

    private func row(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary).frame(width: 80, alignment: .leading)
            Text(value).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func refresh() {
        fullDiskAccess = PermissionProbe.fullDiskAccessLikelyGranted(home: app.locations.home)
    }
}
