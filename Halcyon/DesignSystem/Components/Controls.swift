import SwiftUI
import HalcyonCore

struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color? = nil
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background {
                Capsule().fill(tint.map { AnyShapeStyle($0.vividGradient) } ?? AnyShapeStyle(Theme.accentGradient))
                    .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.35)
            }
            .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 1).opacity(isEnabled ? 1 : 0))
            .shadow(color: (tint ?? Theme.accent).opacity(isEnabled ? 0.28 : 0), radius: 10, y: 4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(configuration.isPressed ? 0.1 : 0.05), in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.cardStroke))
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Capsule())
    }
}

/// Large circular gauge used for storage.
struct RingGauge: View {
    let fraction: Double
    var lineWidth: CGFloat = 16
    /// White ring for use on top of the gradient hero.
    var onDarkBackground = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double = 0

    var body: some View {
        ZStack {
            Circle().stroke(onDarkBackground ? AnyShapeStyle(Color.white.opacity(0.22)) : AnyShapeStyle(Theme.subtleFill), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: shown)
                .stroke(onDarkBackground
                        ? AnyShapeStyle(AngularGradient(colors: [.white.opacity(0.75), .white, .white.opacity(0.75)], center: .center))
                        : AnyShapeStyle(Theme.ringGradient),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: (onDarkBackground ? Color.white : Theme.accent).opacity(onDarkBackground ? 0.5 : 0.25), radius: 6)
        }
        .onAppear { update() }
        .onChange(of: fraction) { update() }
        .accessibilityElement()
        .accessibilityLabel("Storage used")
        .accessibilityValue("\(Int((fraction * 100).rounded())) percent")
    }

    private func update() {
        let target = min(max(fraction, 0), 1)
        if reduceMotion { shown = target } else { withAnimation(.spring(duration: 1.1, bounce: 0.15)) { shown = target } }
    }
}

struct StorageSegment: Identifiable {
    let id = UUID()
    let label: String
    let bytes: Int64
    let color: Color
}

/// Horizontal segmented bar with legend.
struct SegmentedStorageBar: View {
    let segments: [StorageSegment]
    let total: Int64
    var height: CGFloat = 14

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(segments) { segment in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(segment.color.gradient)
                            .frame(width: max(2, geo.size.width * CGFloat(Double(segment.bytes) / Double(max(total, 1)))))
                            .help("\(segment.label): \(Format.bytes(segment.bytes))")
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(height: height)
            .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

            FlowLegend(segments: segments)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct FlowLegend: View {
    let segments: [StorageSegment]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading, spacing: 6) {
            ForEach(segments) { segment in
                HStack(spacing: 6) {
                    Circle().fill(segment.color).frame(width: 8, height: 8)
                    Text(segment.label).font(.caption).foregroundStyle(.secondary)
                    Text(Format.bytes(segment.bytes)).font(.caption.monospacedDigit())
                }
            }
        }
    }
}

/// Live scan progress with a cancel button. Progress is indeterminate unless the scanner knows the total.
struct ScanProgressPanel: View {
    let title: String
    let progress: ScanProgress
    var onCancel: (() -> Void)?

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(title).font(.headline)
                    Text(progress.phase).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    if let onCancel {
                        Button("Stop", role: .cancel, action: onCancel).buttonStyle(SecondaryButtonStyle())
                            .keyboardShortcut(.cancelAction)
                    }
                }
                if let fraction = progress.fraction {
                    ProgressView(value: fraction).tint(Theme.accent)
                } else {
                    ProgressView().progressViewStyle(.linear).tint(Theme.accent)
                }
                HStack(spacing: Theme.Spacing.l) {
                    metric("Items inspected", Format.count(progress.inspected))
                    metric("Findings", Format.count(progress.found))
                    if progress.foundBytes > 0 { metric("Potential space", Format.bytes(progress.foundBytes)) }
                }
                if let location = progress.currentLocation {
                    Text(Format.path(location))
                        .font(.caption.monospaced())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(progress.phase), \(progress.inspected) items inspected, \(progress.found) findings")
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit().contentTransition(.numericText())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }
}

enum CheckState { case none, some, all }

/// Tri-state checkbox that works with VoiceOver and the keyboard.
struct CheckBox: View {
    let state: CheckState
    var isEnabled = true
    var label: String
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(state == .none ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.accent))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.35)
        .accessibilityLabel(label)
        .accessibilityValue(state == .all ? "selected" : state == .some ? "partially selected" : "not selected")
        .accessibilityAddTraits(.isButton)
    }

    private var symbol: String {
        switch state {
        case .none: "circle"
        case .some: "minus.circle.fill"
        case .all: "checkmark.circle.fill"
        }
    }
}

extension View {
    /// Page container: scrollable, padded, with a max readable width.
    func pageContainer() -> some View {
        ScrollView {
            self
                .padding(Theme.Spacing.page)
                .frame(maxWidth: 1100, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden)
    }
}

enum Motion {
    static func standard(_ reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.1)
    }
}
