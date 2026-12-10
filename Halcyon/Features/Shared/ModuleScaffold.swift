import SwiftUI
import HalcyonCore

/// Common layout for every Scan → Review → Select → Clean module.
struct ModuleScaffold<Results: View, Accessory: View, Intro: View>: View {
    let model: ModuleModel
    let item: SidebarItem
    let subtitle: String
    let scanTitle: String
    let emptyMessage: String
    let intro: Intro
    let accessory: Accessory
    let results: Results

    @State private var plan: CleanupPlan?
    @State private var reports: [CleanupReport] = []
    @State private var showReport = false

    init(model: ModuleModel, item: SidebarItem, subtitle: String, scanTitle: String = "Scan",
         emptyMessage: String = "Nothing to clean here. That’s good news.",
         @ViewBuilder intro: () -> Intro, @ViewBuilder accessory: () -> Accessory, @ViewBuilder results: () -> Results) {
        self.model = model
        self.item = item
        self.subtitle = subtitle
        self.scanTitle = scanTitle
        self.emptyMessage = emptyMessage
        self.intro = intro()
        self.accessory = accessory()
        self.results = results()
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    PageHeader(title: item.title, subtitle: subtitle, symbol: item.symbol, tint: item.tint) {
                        HStack(spacing: Theme.Spacing.s) {
                            accessory
                            if model.phase == .scanning {
                                Button("Stop") { model.cancel() }.buttonStyle(SecondaryButtonStyle())
                            } else {
                                Button(model.result == nil ? scanTitle : "Scan Again") { model.scan() }
                                    .buttonStyle(PrimaryButtonStyle())
                                    .disabled(model.isBusy)
                                    .keyboardShortcut("r", modifiers: .command)
                            }
                        }
                    }
                    content
                }
                .padding(Theme.Spacing.page)
                .frame(maxWidth: 1100, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            if model.result != nil && !(model.result?.groups.isEmpty ?? true) {
                CleanupBar(model: model) { plan = model.makePlan() }
            }
        }
        .sheet(item: $plan) { plan in
            CleanupConfirmationSheet(plans: [plan]) {
                Task {
                    if let report = await model.perform(plan) {
                        reports = [report]
                        showReport = true
                    }
                }
            }
        }
        .sheet(isPresented: $showReport) { CleanupReportSheet(reports: reports) }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .idle:
            intro
        case .scanning:
            ScanProgressPanel(title: "Scanning \(item.title)", progress: model.progress) { model.cancel() }
        case .failed(let message):
            InfoBanner(kind: .error, text: message, actionTitle: "Try Again") { model.scan() }
            if model.result != nil { resultsSection }
        case .ready, .cleaning:
            resultsSection
        }
    }

    @ViewBuilder private var resultsSection: some View {
        if let result = model.result {
            ResultSummary(result: result, model: model)
            if result.groups.isEmpty {
                Card { EmptyStateView(symbol: "checkmark.seal", title: "All clear", message: emptyMessage) }
            } else {
                results
            }
        }
    }
}

extension ModuleScaffold where Accessory == EmptyView {
    init(model: ModuleModel, item: SidebarItem, subtitle: String, scanTitle: String = "Scan",
         emptyMessage: String = "Nothing to clean here. That’s good news.",
         @ViewBuilder intro: () -> Intro, @ViewBuilder results: () -> Results) {
        self.init(model: model, item: item, subtitle: subtitle, scanTitle: scanTitle, emptyMessage: emptyMessage,
                  intro: intro, accessory: { EmptyView() }, results: results)
    }
}

/// Totals, warnings and inaccessible-location notices for a finished scan.
struct ResultSummary: View {
    let result: ModuleScanResult
    let model: ModuleModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(spacing: Theme.Spacing.m) {
                StatTile(title: "Identified", value: Format.bytes(result.totalSize), caption: "\(Format.count(result.itemCount)) items",
                         symbol: "magnifyingglass", tint: result.category.tint)
                StatTile(title: "Selected", value: Format.bytes(model.selectedBytes), caption: "\(model.selectedItems.count) items",
                         symbol: "checkmark.circle", tint: Theme.indigo)
                StatTile(title: "Inspected", value: Format.count(result.inspectedCount),
                         caption: "in \(Format.duration(result.duration)) · \(Format.relative(result.finishedAt))",
                         symbol: "clock", tint: Theme.slate)
            }
            if !result.inaccessibleLocations.isEmpty {
                InfoBanner(kind: .warning,
                           text: "macOS did not allow access to \(result.inaccessibleLocations.count) location\(result.inaccessibleLocations.count == 1 ? "" : "s"), so they were skipped. Results may be incomplete.",
                           actionTitle: "Permissions") { Workspace.openSettings(.fullDiskAccess) }
            }
            ForEach(Array(Set(result.warnings)).sorted().prefix(3), id: \.self) { InfoBanner(kind: .info, text: $0) }
            if result.groups.count > 1 || result.itemCount > 1 {
                HStack {
                    CheckBox(state: model.overallState, isEnabled: !model.isBusy, label: "Select all") {
                        model.overallState == .all ? model.deselectAll() : model.selectAll()
                    }
                    Text(model.overallState == .all ? "Deselect All" : "Select All").font(.callout)
                    Spacer()
                    Button("Deselect All") { model.deselectAll() }.buttonStyle(.link).disabled(model.selection.isEmpty)
                }
            }
        }
    }
}

/// Sticky bottom bar with the selection total and the Clean button.
struct CleanupBar: View {
    let model: ModuleModel
    let onClean: () -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            if model.phase == .cleaning {
                ProgressView(value: Double(model.cleanupProgress.done), total: Double(max(model.cleanupProgress.total, 1)))
                    .frame(width: 160)
                Text("Moving to Trash… \(model.cleanupProgress.done) of \(model.cleanupProgress.total)").font(.callout)
            } else {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(model.selection.isEmpty ? Color.secondary : Theme.accent)
                Text(model.selection.isEmpty ? "Nothing selected" : "\(model.selectedItems.count) selected · \(Format.bytes(model.selectedBytes))")
                    .font(.callout.weight(.medium))
                    .contentTransition(.numericText())
            }
            Spacer()
            Button("Clean Selected…", action: onClean)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.selectedItems.isEmpty || model.isBusy)
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityHint("Shows a confirmation before anything is moved")
        }
        .padding(.horizontal, Theme.Spacing.page)
        .padding(.vertical, Theme.Spacing.m)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

/// Explains what a module will inspect before the first scan.
struct ScanIntroCard: View {
    let symbol: String
    let tint: Color
    let title: String
    let points: [String]
    let action: () -> Void
    var actionTitle = "Start Scan"

    var body: some View {
        Card(padding: Theme.Spacing.xl) {
            HStack(alignment: .top, spacing: Theme.Spacing.xl) {
                IconBadge(symbol: symbol, tint: tint, size: 64)
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    Text(title).font(.title3.weight(.semibold))
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(points, id: \.self) { point in
                            Label(point, systemImage: "checkmark").font(.callout).foregroundStyle(.secondary)
                                .labelStyle(BulletLabelStyle(tint: tint))
                        }
                    }
                    Button(actionTitle, action: action).buttonStyle(PrimaryButtonStyle()).padding(.top, 4)
                }
            }
        }
    }
}

struct BulletLabelStyle: LabelStyle {
    let tint: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon.foregroundStyle(tint).font(.caption.weight(.bold))
            configuration.title
        }
    }
}
