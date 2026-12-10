import SwiftUI
import HalcyonCore

struct DiskAnalyzerView: View {
    @Bindable var model: DiskAnalyzerModel
    @Environment(AppState.self) private var app
    @State private var hovered: DiskNode.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            PageHeader(title: "Disk Analyzer", subtitle: "See where your space goes. The analyzer only reads — it never removes anything.",
                       symbol: "chart.pie", tint: Theme.violet) {
                HStack {
                    Button("Choose Folder…") { model.chooseRoot() }.buttonStyle(SecondaryButtonStyle()).disabled(model.isScanning)
                    if model.isScanning {
                        Button("Stop") { model.cancel() }.buttonStyle(SecondaryButtonStyle())
                    } else {
                        Button(model.analysis == nil ? "Analyze" : "Analyze Again") { model.analyze() }.buttonStyle(PrimaryButtonStyle())
                    }
                }
            }
            volumeCard
            if model.isScanning {
                ScanProgressPanel(title: "Measuring \(PathUtilities.lastComponent(model.rootPath))", progress: model.progress) { model.cancel() }
            }
            if let error = model.errorMessage { InfoBanner(kind: .error, text: error) }
            if let analysis = model.analysis, let node = model.currentNode {
                categoriesCard(analysis)
                breadcrumb
                TreemapView(nodes: node.children.filter { $0.size > 0 }, hovered: $hovered) { model.open($0) }
                    .frame(height: 340)
                    .accessibilityHidden(true)
                listCard(node)
                if analysis.inaccessibleCount > 0 {
                    InfoBanner(kind: .warning, text: "\(analysis.inaccessibleCount) folders could not be read and are not included. Grant Full Disk Access or choose specific folders for a more complete picture.",
                               actionTitle: "Privacy Settings") { Workspace.openSettings(.fullDiskAccess) }
                }
            } else if !model.isScanning {
                ScanIntroCard(symbol: "chart.pie", tint: Theme.violet, title: "Analyze \(Format.path(model.rootPath))",
                              points: ["Builds a map of folders by size",
                                       "Drill into any folder and reveal items in Finder",
                                       "APFS snapshots, purgeable space and other users’ files are not visible to folder scanning — they are shown separately as estimates"],
                              action: { model.analyze() }, actionTitle: "Analyze")
            }
        }
        .pageContainer()
    }

    private var volumeCard: some View {
        let system = app.system
        return Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                SectionTitle(title: system.volumeName ?? "Startup Disk", detail: system.totalCapacity.map { Format.bytes($0) + " total" })
                if let total = system.totalCapacity, let used = system.usedCapacity {
                    SegmentedStorageBar(segments: Self.volumeSegments(system, total: total, used: used), total: total)
                    Text("Volume figures come from macOS. “Purgeable” is space macOS can free on its own (for example cached iCloud files and APFS snapshots); Halcyon never deletes snapshots.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Volume capacity is unavailable.").foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Used = total − (available incl. purgeable). Purgeable is shown separately as an estimate.
    static func volumeSegments(_ system: SystemSnapshot, total: Int64, used: Int64) -> [StorageSegment] {
        var segments = [StorageSegment(label: "Used", bytes: used, color: Theme.indigo)]
        if let purgeable = system.purgeableEstimate {
            segments.append(StorageSegment(label: "Purgeable (estimated)", bytes: purgeable, color: Theme.amber))
        }
        segments.append(StorageSegment(label: "Available", bytes: system.availableCapacity ?? max(total - used, 0), color: Theme.leaf.opacity(0.6)))
        return segments
    }

    private func categoriesCard(_ analysis: DiskAnalysis) -> some View {
        let sorted = analysis.byKind.filter { $0.value > 0 }.sorted { $0.value > $1.value }
        return Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                SectionTitle(title: "By type", detail: "in \(Format.path(analysis.root.path)) · \(Format.bytes(analysis.root.size))")
                SegmentedStorageBar(segments: sorted.map { StorageSegment(label: $0.key.title, bytes: $0.value, color: $0.key.tint) },
                                    total: analysis.root.size)
            }
        }
    }

    private var breadcrumb: some View {
        HStack(spacing: 4) {
            Button(PathUtilities.lastComponent(model.analysis?.root.path ?? model.rootPath)) { model.goUp(to: nil) }
                .buttonStyle(.link)
            ForEach(Array(model.path.enumerated()), id: \.element.id) { pair in
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                Button(pair.element.name) { model.goUp(to: pair.offset) }.buttonStyle(.link)
            }
            Spacer()
            TextField("Search in this folder", text: $model.searchText).textFieldStyle(.roundedBorder).frame(maxWidth: 220)
        }
    }

    private func listCard(_ node: DiskNode) -> some View {
        Card(padding: 0) {
            LazyVStack(spacing: 0) {
                ForEach(model.visibleChildren.prefix(300)) { child in
                    HStack(spacing: Theme.Spacing.m) {
                        Image(systemName: icon(child)).foregroundStyle(child.kind == .directory ? Theme.indigo : child.fileKind.tint).frame(width: 20)
                        Text(child.name).lineLimit(1).truncationMode(.middle)
                        if child.kind == .aggregate { Text("\(Format.count(child.fileCount)) items").font(.caption).foregroundStyle(.secondary) }
                        if child.kind == .inaccessible { Pill(text: "No access", tint: Theme.amber) }
                        Spacer()
                        GeometryReader { geo in
                            Capsule().fill(Theme.subtleFill)
                                .overlay(alignment: .leading) {
                                    Capsule().fill(Theme.violet.gradient)
                                        .frame(width: geo.size.width * CGFloat(Double(child.size) / Double(max(node.size, 1))))
                                }
                        }
                        .frame(width: 120, height: 6)
                        Text(Format.bytes(child.size)).font(.callout.monospacedDigit()).frame(width: 90, alignment: .trailing)
                        if child.kind != .aggregate {
                            Button { Workspace.reveal(child.path) } label: { Image(systemName: "magnifyingglass.circle") }
                                .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Show \(child.name) in Finder")
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.m)
                    .padding(.vertical, 7)
                    .background(hovered == child.id ? Theme.subtleFill : Color.clear)
                    .contentShape(Rectangle())
                    .onTapGesture { model.open(child) }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(child.isExpandable ? .isButton : [])
                    .accessibilityAction(named: "Open") { model.open(child) }
                    Divider()
                }
            }
        }
    }

    private func icon(_ node: DiskNode) -> String {
        switch node.kind {
        case .directory: "folder.fill"
        case .package: node.fileKind == .application ? "app.badge" : "shippingbox.fill"
        case .file: node.fileKind.symbol
        case .aggregate: "ellipsis.circle"
        case .inaccessible: "lock.fill"
        }
    }
}

/// Squarified treemap of the current folder's children.
struct TreemapView: View {
    let nodes: [DiskNode]
    @Binding var hovered: DiskNode.ID?
    let onOpen: (DiskNode) -> Void

    var body: some View {
        GeometryReader { geo in
            let rects = Treemap.layout(values: nodes.map { Double($0.size) }, in: CGRect(origin: .zero, size: geo.size))
            ZStack(alignment: .topLeading) {
                ForEach(Array(zip(nodes, rects)), id: \.0.id) { pair in
                    let node = pair.0
                    let rect = pair.1
                    TreemapCell(node: node, isHovered: hovered == node.id)
                        .frame(width: max(rect.width - 2, 0), height: max(rect.height - 2, 0))
                        .offset(x: rect.minX + 1, y: rect.minY + 1)
                        .onHover { inside in hovered = inside ? node.id : (hovered == node.id ? nil : hovered) }
                        .onTapGesture { onOpen(node) }
                        .help("\(node.name) — \(Format.bytes(node.size))")
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
    }
}

private struct TreemapCell: View {
    let node: DiskNode
    let isHovered: Bool

    private var color: Color {
        switch node.kind {
        case .directory: Theme.indigo
        case .aggregate, .inaccessible: Theme.slate
        default: node.fileKind.tint
        }
    }

    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(color.gradient.opacity(isHovered ? 0.95 : 0.75))
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(node.name).font(.caption.weight(.semibold)).lineLimit(1)
                    Text(Format.bytes(node.size)).font(.caption2.monospacedDigit()).opacity(0.85)
                }
                .foregroundStyle(.white)
                .padding(6)
            }
            .clipped()
    }
}

/// Squarified treemap layout (Bruls, Huizing & van Wijk).
enum Treemap {
    static func layout(values: [Double], in rect: CGRect) -> [CGRect] {
        let total = values.reduce(0, +)
        guard total > 0, rect.width > 0, rect.height > 0 else { return values.map { _ in .zero } }
        let scale = Double(rect.width * rect.height) / total
        let areas = values.map { $0 * scale }
        var result = [CGRect](repeating: .zero, count: values.count)
        var remaining = rect
        var index = 0
        while index < areas.count {
            let shortSide = Double(min(remaining.width, remaining.height))
            var row: [Int] = [index]
            var rowSum = areas[index]
            var next = index + 1
            while next < areas.count {
                let candidateSum = rowSum + areas[next]
                if worst(row.map { areas[$0] } + [areas[next]], sum: candidateSum, side: shortSide) <= worst(row.map { areas[$0] }, sum: rowSum, side: shortSide) {
                    row.append(next)
                    rowSum = candidateSum
                    next += 1
                } else {
                    break
                }
            }
            let horizontal = remaining.width >= remaining.height
            let thickness = shortSide > 0 ? CGFloat(rowSum / shortSide) : 0
            var offset: CGFloat = 0
            for i in row {
                let length = rowSum > 0 ? CGFloat(areas[i] / rowSum) * CGFloat(shortSide) : 0
                result[i] = horizontal
                    ? CGRect(x: remaining.minX, y: remaining.minY + offset, width: thickness, height: length)
                    : CGRect(x: remaining.minX + offset, y: remaining.minY, width: length, height: thickness)
                offset += length
            }
            if horizontal {
                remaining = CGRect(x: remaining.minX + thickness, y: remaining.minY, width: max(remaining.width - thickness, 0), height: remaining.height)
            } else {
                remaining = CGRect(x: remaining.minX, y: remaining.minY + thickness, width: remaining.width, height: max(remaining.height - thickness, 0))
            }
            index = next
        }
        return result
    }

    private static func worst(_ row: [Double], sum: Double, side: Double) -> Double {
        guard let maxArea = row.max(), let minArea = row.min(), sum > 0, side > 0, minArea > 0 else { return .infinity }
        let side2 = side * side
        let sum2 = sum * sum
        return max(side2 * maxArea / sum2, sum2 / (side2 * minArea))
    }
}
