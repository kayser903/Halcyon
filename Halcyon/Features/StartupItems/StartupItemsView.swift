import SwiftUI
import AppKit
import HalcyonCore

struct StartupItemsView: View {
    @Environment(AppState.self) private var app
    @State private var items: [StartupItem] = []
    @State private var developers: [String: String] = [:]
    @State private var loginItemEnabled = false
    @State private var loginItemError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            PageHeader(title: "Startup Items", subtitle: "Background items that start automatically. Halcyon shows them transparently; you manage them in System Settings.",
                       symbol: "power.circle", tint: Theme.amber) {
                Button("Open Login Items Settings") { Workspace.openSettings(.loginItems) }.buttonStyle(PrimaryButtonStyle())
            }
            InfoBanner(kind: .info, text: "The status shown comes from each item’s configuration file. macOS can override it in Login Items & Extensions, which is where you can turn items on or off. Halcyon never removes or disables startup items.")

            ForEach(StartupItem.Scope.allCasesOrdered, id: \.self) { scope in
                let scoped = items.filter { $0.scope == scope }
                if !scoped.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        SectionTitle(title: scope.rawValue + "s", detail: "\(scoped.count)")
                        Card(padding: 0) {
                            VStack(spacing: 0) {
                                ForEach(scoped) { item in
                                    row(item)
                                    Divider()
                                }
                            }
                        }
                    }
                }
            }
            if items.isEmpty {
                Card { EmptyStateView(symbol: "power.circle", title: "No launch agents found", message: "No third-party launch agents or daemons were found in the standard locations.") }
            }
            Card {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    SectionTitle(title: "Halcyon itself")
                    Text("Halcyon installs no background services or launch agents. It runs only while it is open. \(LoginItem.statusDescription == "Off" ? "It does not open at login." : "Open at login: \(LoginItem.statusDescription).")")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .pageContainer()
        .task { load() }
    }

    private func row(_ item: StartupItem) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            if let appPath = item.associatedAppPath {
                Image(nsImage: NSWorkspace.shared.icon(forFile: appPath)).resizable().frame(width: 28, height: 28)
            } else {
                IconBadge(symbol: "gearshape.2", tint: Theme.slate, size: 28)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.label).font(.callout.weight(.medium)).lineLimit(1)
                Text([item.associatedAppPath.map { PathUtilities.lastComponent($0) }, developers[item.id], item.program.map(Format.path)]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if item.disabledInPlist {
                Pill(text: "Disabled", tint: Theme.slate)
            } else if item.runAtLoad || item.keepAlive {
                Pill(text: item.keepAlive ? "Runs continuously" : "Runs at login", tint: Theme.amber)
            } else {
                Pill(text: "On demand", tint: Theme.leaf)
            }
            Button { Workspace.reveal(item.plistPath) } label: { Image(systemName: "magnifyingglass.circle") }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .accessibilityLabel("Show \(item.label) in Finder")
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, 8)
    }

    private func load() {
        items = StartupItemsScanner(locations: app.locations).scan()
        for item in items {
            let target = item.associatedAppPath ?? item.program
            if let target, let details = CodeSignature.details(forBundleAt: target), let developer = details.developer {
                developers[item.id] = developer
            }
        }
    }
}

extension StartupItem.Scope {
    static let allCasesOrdered: [StartupItem.Scope] = [.userAgent, .systemAgent, .systemDaemon]
}
