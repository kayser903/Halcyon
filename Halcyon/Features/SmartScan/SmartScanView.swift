import SwiftUI
import HalcyonCore

struct SmartScanView: View {
    @Environment(AppState.self) private var app
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var plans: [CleanupPlan]?
    @State private var showReport = false

    private var model: SmartScanModel { app.smartScan }
    private var categories: [ScanCategory] { SmartScanModel.supported.filter { settings.smartScanCategories.contains($0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            PageHeader(title: "Smart Scan", subtitle: "Runs several independent scans in one go. It only reads — cleaning is a separate, explicit step for each category.",
                       symbol: "sparkles", tint: Theme.teal) {
                if model.isRunning {
                    Button("Stop") { model.cancel() }.buttonStyle(SecondaryButtonStyle())
                } else {
                    Button(model.finishedAt == nil ? "Start Smart Scan" : "Scan Again") { model.run() }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(categories.isEmpty || model.isCleaning)
                }
            }

            if !model.isRunning && model.finishedAt == nil {
                categoryPicker
            }

            VStack(spacing: Theme.Spacing.s) {
                ForEach(categories, id: \.self) { category in
                    CategoryResultRow(category: category, smart: model)
                }
            }

            if let module = model.currentCategory.flatMap({ app.model(for: $0) }), model.isRunning {
                ScanProgressPanel(title: "Inspecting \(module.category.title)", progress: module.progress) { model.cancel() }
            }

            if model.finishedAt != nil && !model.isRunning {
                summaryCard
            }
        }
        .pageContainer()
        .sheet(isPresented: Binding(get: { plans != nil }, set: { if !$0 { plans = nil } })) {
            CleanupConfirmationSheet(plans: plans ?? []) {
                let confirmed = plans ?? []
                Task {
                    await model.perform(confirmed)
                    showReport = !model.reports.isEmpty
                }
            }
        }
        .sheet(isPresented: $showReport) { CleanupReportSheet(reports: model.reports) }
    }

    private var categoryPicker: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                SectionTitle(title: "What to inspect")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), alignment: .leading)], alignment: .leading, spacing: Theme.Spacing.s) {
                    ForEach(SmartScanModel.supported, id: \.self) { category in
                        Toggle(isOn: Binding(
                            get: { settings.smartScanCategories.contains(category) },
                            set: { on in if on { settings.smartScanCategories.insert(category) } else { settings.smartScanCategories.remove(category) } }
                        )) {
                            Label(category.title, systemImage: category.symbol)
                        }
                        .toggleStyle(.checkbox)
                    }
                }
                Text("Large Files and Duplicates search the folders chosen on their pages; macOS may ask you once for access to each personal folder.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var summaryCard: some View {
        let modules = categories.compactMap { app.model(for: $0) }
        let identified = modules.reduce(Int64(0)) { $0 + $1.totalBytes }
        let included = categories.filter { model.includedInCleanup.contains($0) }
        let selectedBytes = included.compactMap { app.model(for: $0) }.reduce(Int64(0)) { $0 + $1.selectedBytes }
        return Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                HStack(alignment: .firstTextBaseline) {
                    Text(Format.bytes(identified)).font(.system(size: 34, weight: .bold, design: .rounded)).contentTransition(.numericText())
                    Text("identified across \(modules.count) categories").foregroundStyle(.secondary)
                    Spacer()
                }
                Text("To clean, tick “Include” for each category you want, review its selection, then press Clean Selected. Categories are never included automatically.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text(included.isEmpty ? "No categories included" : "\(included.count) categor\(included.count == 1 ? "y" : "ies") included · \(Format.bytes(selectedBytes)) selected")
                        .font(.callout.weight(.medium))
                    Spacer()
                    Button("Clean Selected…") { plans = model.plans() }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(selectedBytes == 0 || model.isCleaning)
                }
                if model.isCleaning { ProgressView("Cleaning…").controlSize(.small) }
            }
        }
    }
}

private struct CategoryResultRow: View {
    let category: ScanCategory
    let smart: SmartScanModel
    @Environment(AppState.self) private var app

    var body: some View {
        let module = app.model(for: category)
        let done = smart.completed.contains(category)
        let running = smart.currentCategory == category
        HStack(spacing: Theme.Spacing.m) {
            ZStack {
                IconBadge(symbol: category.symbol, tint: category.tint, size: 34)
                if running { ProgressView().controlSize(.small).offset(x: 14, y: 14) }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(category.title).font(.headline)
                Text(status(module: module, done: done, running: running)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let result = module?.result, done || !smart.isRunning {
                Text(Format.bytes(result.totalSize)).font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
                if smart.finishedAt != nil && !smart.isRunning && result.itemCount > 0 {
                    Toggle("Include", isOn: Binding(
                        get: { smart.includedInCleanup.contains(category) },
                        set: { on in if on { smart.includedInCleanup.insert(category) } else { smart.includedInCleanup.remove(category) } }
                    ))
                    .toggleStyle(.checkbox)
                    .help("Include this category’s current selection in Clean Selected")
                    Button("Review") { app.navigation = DashboardView.sidebarItem(for: category) }.buttonStyle(SecondaryButtonStyle())
                }
            }
        }
        .padding(Theme.Spacing.m)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.Radius.control + 2, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control + 2, style: .continuous)
            .strokeBorder(running ? category.tint.opacity(0.6) : Theme.cardStroke, lineWidth: running ? 1.5 : 1))
        .animation(.easeOut(duration: 0.25), value: done)
        .accessibilityElement(children: .contain)
    }

    private func status(module: ModuleModel?, done: Bool, running: Bool) -> String {
        if running { return "Scanning… \(Format.count(module?.progress.inspected ?? 0)) items inspected" }
        guard let module, let result = module.result else { return smart.isRunning ? "Waiting" : "Not scanned yet" }
        if case .failed(let message) = module.phase { return message }
        let selected = module.selectedItems.count
        return "\(Format.count(result.itemCount)) items found · \(selected) selected (\(Format.bytes(module.selectedBytes)))"
    }
}
