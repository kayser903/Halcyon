import SwiftUI
import HalcyonCore

struct DashboardView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            hero
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: Theme.Spacing.m)], spacing: Theme.Spacing.m) {
                StatTile(title: "Potential junk", value: junkValue, caption: junkCaption, symbol: "trash.circle", tint: Theme.teal)
                StatTile(title: "Large files", value: app.largeFiles.result.map { Format.count($0.itemCount) } ?? "—",
                         caption: app.largeFiles.result.map { "\(Format.bytes($0.totalSize)) over \(app.settings.largeFileThresholdMB) MB" } ?? "Not scanned yet",
                         symbol: "doc.text.magnifyingglass", tint: Theme.violet)
                StatTile(title: "Duplicate groups", value: app.duplicates.result.map { Format.count($0.groups.count) } ?? "—",
                         caption: app.duplicates.result.map { _ in "\(Format.bytes(duplicateReclaimable)) reclaimable" } ?? "Not scanned yet",
                         symbol: "square.on.square", tint: Theme.indigo)
                StatTile(title: "Security scan", value: securityValue, caption: securityCaption, symbol: "shield.lefthalf.filled", tint: Theme.leaf)
            }
            HStack(alignment: .top, spacing: Theme.Spacing.m) {
                macCard
                activityCard
            }
            recentCard
        }
        .pageContainer()
        .onAppear { app.refreshSystem() }
    }

    // MARK: Hero

    private var hero: some View {
        let system = app.system
        let fraction = system.totalCapacity.flatMap { total in system.usedCapacity.map { Double($0) / Double(max(total, 1)) } } ?? 0
        return HStack(spacing: Theme.Spacing.xl) {
            ZStack {
                RingGauge(fraction: fraction, lineWidth: 16)
                VStack(spacing: 2) {
                    Text(system.usedCapacity.map(Format.bytes) ?? "—").font(.system(size: 23, weight: .semibold, design: .rounded))
                    Text("used of \(system.totalCapacity.map(Format.bytes) ?? "—")").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(width: 164, height: 164)

            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                HStack(spacing: Theme.Spacing.s) {
                    if app.account.isSignedIn { AvatarView(account: app.account, size: 26) }
                    Text(app.account.greeting ?? "Welcome")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Text("Your Mac at a glance.").font(.system(size: 30, weight: .semibold))
                Text(storageSentence).font(.title3).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Theme.Spacing.m) {
                    Button {
                        app.navigation = .smartScan
                        app.smartScan.run()
                    } label: {
                        Label(app.smartScan.isRunning ? "Smart Scan running…" : "Run Smart Scan", systemImage: "sparkles")
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 8).padding(.vertical, 2)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(app.smartScan.isRunning)
                    .keyboardShortcut(.defaultAction)
                    Text("Last scan: \(Format.relative(app.lastSmartScan ?? app.historyRecords.first(where: { $0.kind == .smartScan })?.date))")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Label("Scanning only reads. Nothing is cleaned until you review and confirm.", systemImage: "lock.shield")
                    .font(.caption).foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }
        .padding(Theme.Spacing.xl)
        .background {
            ZStack {
                Rectangle().fill(Theme.cardBackground)
                Theme.softWash.opacity(0.55)
                HeroGlow().opacity(0.8)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.5), lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            Image(systemName: "sparkles").font(.system(size: 72, weight: .ultraLight)).foregroundStyle(Theme.accent.opacity(0.22)).padding(24)
                .accessibilityHidden(true)
        }
        .shadow(color: Theme.accent.opacity(0.12), radius: 24, y: 10)
    }

    private var storageSentence: String {
        let system = app.system
        guard let total = system.totalCapacity, let used = system.usedCapacity else {
            return "Storage information is unavailable."
        }
        var sentence = "\(Format.bytes(max(total - used, 0))) available of \(Format.bytes(total)) on \(system.volumeName ?? "your startup disk")."
        if let purgeable = system.purgeableEstimate, purgeable > 0 {
            sentence += " This includes about \(Format.bytes(purgeable)) macOS can free on its own."
        }
        return sentence
    }

    // MARK: Tiles

    private var junkModules: [ModuleModel] { [app.systemJunk, app.appCache, app.browser, app.leftovers] }

    private var junkValue: String {
        let scanned = junkModules.filter { $0.result != nil }
        guard !scanned.isEmpty else { return "—" }
        return Format.bytes(scanned.reduce(0) { $0 + $1.totalBytes })
    }

    private var junkCaption: String? {
        let scanned = junkModules.filter { $0.result != nil }.count
        guard scanned > 0 else { return "Not scanned yet — run Smart Scan" }
        return scanned < junkModules.count ? "From \(scanned) of \(junkModules.count) categories" : "Junk, caches, browsers and leftovers"
    }

    private var duplicateReclaimable: Int64 {
        app.duplicates.groups.reduce(0) { total, group in
            total + (group.items.first?.size ?? 0) * Int64(max(group.items.count - 1, 0))
        }
    }

    private var securityValue: String {
        if let summary = app.malware.lastSummary { return summary.threats.isEmpty ? "No detections" : "\(summary.threats.count) to review" }
        switch app.malware.engineState {
        case .unavailable: return "Unavailable"
        default: return "—"
        }
    }

    private var securityCaption: String? {
        if let summary = app.malware.lastSummary { return "\(Format.count(summary.scannedFiles)) files · \(Format.relative(summary.finishedAt))" }
        if case .unavailable = app.malware.engineState { return "ClamAV is not installed" }
        return "Not scanned yet"
    }

    // MARK: Cards

    private var macCard: some View {
        let system = app.system
        return Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                SectionTitle(title: "This Mac")
                Grid(alignment: .leading, horizontalSpacing: Theme.Spacing.l, verticalSpacing: 6) {
                    infoRow("Model", system.modelName ?? system.modelIdentifier ?? "Unavailable")
                    infoRow("macOS", system.macOSVersion)
                    infoRow("Processor", system.processor ?? "Unavailable")
                    infoRow("Architecture", "\(system.architecture), \(system.coreCount) cores")
                    infoRow("Memory", Format.bytes(Int64(system.memoryBytes)))
                    infoRow("Storage", system.totalCapacity.map { "\(Format.bytes($0)) total · \(Format.bytes(system.usedCapacity ?? 0)) used" } ?? "Unavailable")
                    if let battery = system.battery {
                        infoRow("Battery", [battery.percentage.map { "\($0)%" }, battery.isCharging ? "charging" : battery.powerSource, battery.condition]
                            .compactMap { $0 }.joined(separator: " · "))
                    }
                }
                .font(.callout)
            }
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(value).textSelection(.enabled).lineLimit(2)
        }
    }

    private var activityCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                SectionTitle(title: "Categories")
                ForEach([ScanCategory.systemJunk, .appCache, .browserCache, .leftovers, .largeFiles, .duplicates], id: \.self) { category in
                    let model = app.model(for: category)
                    Button {
                        app.navigation = Self.sidebarItem(for: category)
                    } label: {
                        HStack {
                            Image(systemName: category.symbol).foregroundStyle(category.tint).frame(width: 20)
                            Text(category.title)
                            Spacer()
                            if model?.phase == .scanning {
                                ProgressView().controlSize(.small)
                            } else if let result = model?.result {
                                Text(Format.bytes(result.totalSize)).monospacedDigit().foregroundStyle(.secondary)
                            } else {
                                Text("Not scanned").foregroundStyle(.tertiary)
                            }
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .font(.callout)
                }
            }
        }
    }

    static func sidebarItem(for category: ScanCategory) -> SidebarItem {
        switch category {
        case .systemJunk: .systemJunk
        case .appCache: .appCache
        case .largeFiles: .largeFiles
        case .duplicates: .duplicates
        case .browserCache: .browser
        case .uninstaller: .uninstaller
        case .leftovers: .leftovers
        case .malware: .malware
        }
    }

    @ViewBuilder private var recentCard: some View {
        let cleanups = app.historyRecords.filter { $0.kind == .cleanup }.prefix(3)
        if !cleanups.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    SectionTitle(title: "Recent cleanups")
                    ForEach(Array(cleanups)) { record in
                        HStack {
                            Text(record.categories.map(\.title).joined(separator: ", "))
                            Spacer()
                            Text("\(Format.bytes(record.trashedBytes ?? 0)) moved to Trash").foregroundStyle(.secondary)
                            Text(Format.relative(record.date)).foregroundStyle(.tertiary)
                        }
                        .font(.callout)
                    }
                }
            }
        }
    }
}
