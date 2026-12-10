import SwiftUI
import AppKit
import HalcyonCore

struct BrowserCleanupView: View {
    let model: ModuleModel
    @Environment(AppState.self) private var app

    var body: some View {
        ModuleScaffold(model: model, item: .browser,
                       subtitle: "Clear the cache of installed browsers. Cookies, history, passwords, autofill, sessions, bookmarks and extensions are never included.") {
            ScanIntroCard(symbol: "globe", tint: Theme.amber, title: "Measure browser caches",
                          points: ["Only browsers installed on this Mac are checked",
                                   "Only cache folders are measured — never personal browsing data",
                                   "If a browser is open, Halcyon asks you to quit it and never closes it for you",
                                   "Safari’s cache is visible only with Full Disk Access"]) { model.scan() }
        } results: {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                if !app.browserStatuses.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: Theme.Spacing.m)], spacing: Theme.Spacing.m) {
                        ForEach(app.browserStatuses) { status in
                            BrowserStatusCard(status: status, bytes: bytes(for: status.browser.id))
                        }
                    }
                }
                ResultsList(model: model)
            }
        }
    }

    private func bytes(for id: String) -> Int64 {
        model.groups.first { $0.id == id }?.totalSize ?? 0
    }
}

private struct BrowserStatusCard: View {
    let status: BrowserStatus
    let bytes: Int64

    var body: some View {
        Card(padding: Theme.Spacing.m) {
            HStack(spacing: Theme.Spacing.m) {
                if let id = status.browser.bundleIdentifiers.first, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 36, height: 36)
                } else {
                    IconBadge(symbol: "globe", tint: Theme.amber, size: 36)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.browser.name).font(.headline)
                    Text(Format.bytes(bytes) + " cache").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    if status.isRunning {
                        Label("Running — quit before cleaning", systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(Theme.amber)
                    } else if !status.deniedLocations.isEmpty {
                        Button("Needs Full Disk Access") { Workspace.openSettings(.fullDiskAccess) }
                            .buttonStyle(.link).font(.caption)
                    } else {
                        Label("Ready", systemImage: "checkmark.circle").font(.caption).foregroundStyle(Theme.leaf)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
