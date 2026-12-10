import SwiftUI
import Combine
import HalcyonCore

/// Read-only overview of memory and load. Halcyon deliberately offers no "RAM cleaning":
/// macOS manages memory itself, and forcing it to purge only slows the Mac down.
struct ActivityView: View {
    @Environment(AppState.self) private var app
    @State private var sample: ActivitySample?
    private let timer = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            PageHeader(title: "Activity Overview", subtitle: "How your Mac is using memory and processor time right now. Updates every few seconds while this page is open.",
                       symbol: "waveform.path.ecg", tint: Theme.coral) {
                Button("Open Activity Monitor") { Workspace.openActivityMonitor() }.buttonStyle(SecondaryButtonStyle())
            }
            if let sample {
                Card {
                    VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                        SectionTitle(title: "Memory", detail: "\(Format.bytes(Int64(sample.totalMemory))) installed")
                        SegmentedStorageBar(segments: [
                            StorageSegment(label: "App memory", bytes: Int64(sample.active), color: Theme.sky),
                            StorageSegment(label: "Wired", bytes: Int64(sample.wired), color: Theme.coral),
                            StorageSegment(label: "Compressed", bytes: Int64(sample.compressed), color: Theme.amber),
                            StorageSegment(label: "Cached files", bytes: Int64(sample.inactive), color: Theme.slate),
                            StorageSegment(label: "Free", bytes: Int64(sample.free), color: Theme.leaf.opacity(0.5)),
                        ], total: Int64(sample.totalMemory), height: 18)
                        Text("“Cached files” is memory macOS keeps to make apps and files open faster and frees instantly when needed. Unused memory is wasted memory — there’s nothing to clean.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(spacing: Theme.Spacing.m) {
                    StatTile(title: "Load (1 / 5 / 15 min)", value: String(format: "%.2f", sample.loadAverage.0),
                             caption: String(format: "%.2f · %.2f", sample.loadAverage.1, sample.loadAverage.2) + " on \(app.system.coreCount) cores",
                             symbol: "cpu", tint: Theme.indigo)
                    StatTile(title: "Thermal state", value: thermal(sample.thermalState), symbol: "thermometer.medium", tint: Theme.amber)
                    StatTile(title: "Uptime", value: Format.duration(sample.uptime), symbol: "clock", tint: Theme.slate)
                }
            } else {
                InfoBanner(kind: .warning, text: "Memory statistics are unavailable.")
            }
        }
        .pageContainer()
        .onAppear { sample = ActivitySample.read() }
        .onReceive(timer) { _ in sample = ActivitySample.read() }
    }

    private func thermal(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: "Normal"
        case .fair: "Warm"
        case .serious: "Hot"
        case .critical: "Critical"
        @unknown default: "Unknown"
        }
    }
}
