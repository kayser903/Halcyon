import SwiftUI
import HalcyonCore

enum SidebarItem: String, Hashable, CaseIterable, Identifiable {
    case dashboard, smartScan
    case systemJunk, appCache, largeFiles, duplicates, browser, uninstaller, leftovers
    case malware, security
    case disk, startup, activity
    case account, history, permissions, settings, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: "Dashboard"
        case .smartScan: "Smart Scan"
        case .systemJunk: "System Junk"
        case .appCache: "Application Cache"
        case .largeFiles: "Large Files"
        case .duplicates: "Duplicate Finder"
        case .browser: "Browser Cleanup"
        case .uninstaller: "Uninstaller"
        case .leftovers: "Leftover Files"
        case .malware: "Malware Scanner"
        case .security: "Security Overview"
        case .disk: "Disk Analyzer"
        case .startup: "Startup Items"
        case .activity: "Activity Overview"
        case .account: "Account"
        case .history: "Scan History"
        case .permissions: "Permissions"
        case .settings: "Settings"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .dashboard: "gauge.with.dots.needle.67percent"
        case .smartScan: "sparkles"
        case .systemJunk: "trash.circle"
        case .appCache: "shippingbox"
        case .largeFiles: "doc.text.magnifyingglass"
        case .duplicates: "square.on.square"
        case .browser: "globe"
        case .uninstaller: "xmark.app"
        case .leftovers: "puzzlepiece.extension"
        case .malware: "shield.lefthalf.filled"
        case .security: "lock.shield"
        case .disk: "chart.pie"
        case .startup: "power.circle"
        case .activity: "waveform.path.ecg"
        case .account: "person.crop.circle"
        case .history: "clock.arrow.circlepath"
        case .permissions: "hand.raised"
        case .settings: "gearshape"
        case .about: "info.circle"
        }
    }

    var tint: Color {
        switch self {
        case .dashboard: Theme.indigo
        case .smartScan: Theme.pink
        case .systemJunk: ScanCategory.systemJunk.tint
        case .appCache: ScanCategory.appCache.tint
        case .largeFiles: ScanCategory.largeFiles.tint
        case .duplicates: ScanCategory.duplicates.tint
        case .browser: ScanCategory.browserCache.tint
        case .uninstaller: ScanCategory.uninstaller.tint
        case .leftovers: ScanCategory.leftovers.tint
        case .malware: Theme.leaf
        case .security: Theme.teal
        case .disk: Theme.violet
        case .startup: Theme.amber
        case .activity: Theme.coral
        case .account: Theme.pink
        case .history: Theme.sky
        case .permissions: Theme.indigo
        case .settings: Theme.slate
        case .about: Theme.violet
        }
    }

    static let sections: [(title: String, items: [SidebarItem])] = [
        ("General", [.dashboard, .smartScan]),
        ("Cleaning", [.systemJunk, .appCache, .largeFiles, .duplicates, .browser, .uninstaller, .leftovers]),
        ("Security", [.malware, .security]),
        ("Management", [.disk, .startup, .activity]),
        ("Application", [.account, .history, .permissions, .settings, .about]),
    ]
}

struct RootView: View {
    @Environment(AppState.self) private var app
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let selection = Binding<SidebarItem?>(
            get: { app.navigation },
            set: { if let value = $0 { app.navigation = value } }
        )
        return NavigationSplitView {
            List(selection: selection) {
                ForEach(SidebarItem.sections, id: \.title) { section in
                    Section(section.title) {
                        ForEach(section.items) { item in
                            SidebarRow(item: item, badge: badge(for: item))
                                .tag(item)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 290)
            .safeAreaInset(edge: .top, spacing: 0) {
                AccountChip()
                    .padding(.bottom, 8)
                    .background(.regularMaterial)
                    .overlay(alignment: .bottom) { Divider().opacity(0.5) }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                SidebarFooter()
                    .background(.regularMaterial)
                    .overlay(alignment: .top) { Divider().opacity(0.5) }
            }
        } detail: {
            detail(for: app.navigation)
                .id(app.navigation)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .identity))
                .frame(minWidth: 640, minHeight: 520)
                .background(AuroraBackground())
        }
        .id(settings.themePalette)
        .tint(Theme.accent)
        .overlay {
            if app.showSplash {
                SplashView {
                    withAnimation(.easeInOut(duration: 0.5)) { app.showSplash = false }
                }
                .transition(.opacity.combined(with: .scale(scale: 1.04)))
                .zIndex(10)
            }
        }
        .animation(Motion.standard(reduceMotion), value: app.navigation)
        .preferredColorScheme(settings.appearance.colorScheme)
        .sheet(isPresented: Binding(get: { !settings.hasCompletedOnboarding && !app.showSplash }, set: { _ in })) {
            OnboardingSheet()
        }
    }

    private func badge(for item: SidebarItem) -> String? {
        let model: ModuleModel?
        switch item {
        case .systemJunk: model = app.systemJunk
        case .appCache: model = app.appCache
        case .largeFiles: model = app.largeFiles
        case .duplicates: model = app.duplicates
        case .browser: model = app.browser
        case .leftovers: model = app.leftovers
        case .malware:
            return app.malware.detections.isEmpty ? nil : "\(app.malware.detections.count)"
        default: model = nil
        }
        guard let model, model.result != nil, model.totalBytes > 0 else { return nil }
        return Format.bytes(model.totalBytes)
    }

    @ViewBuilder
    private func detail(for item: SidebarItem) -> some View {
        switch item {
        case .dashboard: DashboardView()
        case .smartScan: SmartScanView()
        case .systemJunk: JunkModuleView(model: app.systemJunk, item: .systemJunk,
                                         subtitle: "Old logs, crash reports, temporary files and developer build products, found with documented rules.")
        case .appCache: JunkModuleView(model: app.appCache, item: .appCache,
                                       subtitle: "Data apps keep in ~/Library/Caches so they can work faster. Apps recreate it when needed.")
        case .largeFiles: LargeFilesView(model: app.largeFiles)
        case .duplicates: DuplicatesView(model: app.duplicates)
        case .browser: BrowserCleanupView(model: app.browser)
        case .uninstaller: UninstallerView(model: app.uninstaller)
        case .leftovers: JunkModuleView(model: app.leftovers, item: .leftovers,
                                        subtitle: "Support files named after apps that are no longer installed. Review each one — nothing is selected for you.")
        case .malware: MalwareView(model: app.malware)
        case .security: SecurityOverviewView()
        case .disk: DiskAnalyzerView(model: app.disk)
        case .startup: StartupItemsView()
        case .activity: ActivityView()
        case .account: AccountView()
        case .history: HistoryView()
        case .permissions: PermissionsView()
        case .settings: SettingsView().padding(Theme.Spacing.page).frame(maxWidth: 820)
        case .about: AboutView()
        }
    }
}

private struct SidebarRow: View {
    let item: SidebarItem
    let badge: String?

    var body: some View {
        Label {
            HStack {
                Text(item.title)
                Spacer(minLength: 4)
                if let badge {
                    Text(badge)
                        .font(.caption2.monospacedDigit().weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
        } icon: {
            IconBadge(symbol: item.symbol, tint: item.tint, size: 22)
        }
        .accessibilityLabel(badge.map { "\(item.title), \($0)" } ?? item.title)
    }
}

/// Avatar and name at the top of the sidebar; opens the Account page.
private struct AccountChip: View {
    @Environment(AppState.self) private var app

    var body: some View {
        Button {
            app.navigation = .account
        } label: {
            HStack(spacing: 10) {
                AvatarView(account: app.account, size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.account.profile?.displayName ?? "Sign In")
                        .font(.callout.weight(.semibold)).lineLimit(1)
                    Text(app.account.profile?.email ?? "Personalise Halcyon")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(10)
            .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .padding(.top, 4)
        .accessibilityLabel(app.account.profile.map { "Account: \($0.displayName)" } ?? "Sign in to Halcyon")
    }
}

private struct SidebarFooter: View {
    @Environment(AppState.self) private var app

    var body: some View {
        if let total = app.system.totalCapacity, let used = app.system.usedCapacity {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: "internaldrive").foregroundStyle(.secondary)
                    Text(app.system.volumeName ?? "Startup Disk").font(.caption.weight(.medium))
                    Spacer()
                }
                GeometryReader { geo in
                    Capsule().fill(Theme.subtleFill)
                        .overlay(alignment: .leading) {
                            Capsule().fill(Theme.accentGradient)
                                .frame(width: geo.size.width * CGFloat(Double(used) / Double(max(total, 1))))
                        }
                }
                .frame(height: 6)
                Text("\(Format.bytes(total - used)) available of \(Format.bytes(total))")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .padding(12)
            .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
            .padding(10)
            .accessibilityElement(children: .combine)
        }
    }
}
