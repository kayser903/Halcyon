import SwiftUI
import HalcyonCore

/// The basic surface of the app: frosted glass with a soft highlight edge.
struct Card<Content: View>: View {
    var padding: CGFloat = Theme.Spacing.l
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(scheme == .dark ? 0.18 : 0.7), .white.opacity(scheme == .dark ? 0.04 : 0.15)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1)
            )
            .shadow(color: .black.opacity(scheme == .dark ? 0.22 : 0.045), radius: 16, y: 6)
    }
}

/// Large title area shown at the top of every page.
struct PageHeader<Accessory: View>: View {
    let title: String
    let subtitle: String
    let symbol: String
    var tint: Color = Theme.accent
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.m) {
            IconBadge(symbol: symbol, tint: tint, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 26, weight: .semibold))
                Text(subtitle).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Theme.Spacing.l)
            accessory
        }
        .accessibilityElement(children: .contain)
    }
}

extension PageHeader where Accessory == EmptyView {
    init(title: String, subtitle: String, symbol: String, tint: Color = Theme.accent) {
        self.init(title: title, subtitle: subtitle, symbol: symbol, tint: tint) { EmptyView() }
    }
}

/// A rounded SF Symbol tile with a vivid two-tone gradient and a glossy highlight.
struct IconBadge: View {
    let symbol: String
    var tint: Color = Theme.accent
    var size: CGFloat = 32

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
            .fill(tint.vividGradient)
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                    .strokeBorder(.white.opacity(0.22), lineWidth: 0.5)
            )
            .frame(width: size, height: size)
            .overlay(Image(systemName: symbol).font(.system(size: size * 0.46, weight: .medium)).foregroundStyle(.white))
            .shadow(color: tint.opacity(0.22), radius: size * 0.14, y: size * 0.06)
            .accessibilityHidden(true)
    }
}

/// A compact metric tile with a gradient icon and a tinted value.
struct StatTile: View {
    let title: String
    let value: String
    var caption: String?
    let symbol: String
    var tint: Color = Theme.accent

    var body: some View {
        Card(padding: Theme.Spacing.m + 4) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                HStack(spacing: Theme.Spacing.s) {
                    IconBadge(symbol: symbol, tint: tint, size: 26)
                    Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    Spacer()
                }
                Text(value)
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let caption {
                    Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Section title inside a page.
struct SectionTitle: View {
    let title: String
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.headline)
            if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
            Spacer()
        }
        .accessibilityAddTraits(.isHeader)
    }
}

/// Informational, warning or error banner with an optional action.
struct InfoBanner: View {
    enum Kind { case info, warning, error, success }
    let kind: Kind
    let text: String
    var actionTitle: String?
    var action: (() -> Void)?

    private var tint: Color {
        switch kind {
        case .info: Theme.sky
        case .warning: Theme.amber
        case .error: Theme.coral
        case .success: Theme.leaf
        }
    }

    private var symbol: String {
        switch kind {
        case .info: "info.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "xmark.octagon.fill"
        case .success: "checkmark.circle.fill"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.s + 2) {
            Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.link)
            }
        }
        .padding(Theme.Spacing.m)
        .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(tint.opacity(0.25)))
        .accessibilityElement(children: .combine)
    }
}

struct SafetyBadge: View {
    let level: SafetyLevel

    var body: some View {
        Label(level.title, systemImage: level.symbol)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(level.tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(level.tint.opacity(0.12), in: Capsule())
            .accessibilityLabel("Safety: \(level.title)")
    }
}

struct Pill: View {
    let text: String
    var tint: Color = Theme.slate

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(tint.opacity(0.12), in: Capsule())
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: Theme.Spacing.m) {
            Image(systemName: symbol)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(Theme.accent.opacity(0.85))
                .accessibilityHidden(true)
            Text(title).font(.title3.weight(.semibold))
            Text(message).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 440)
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(PrimaryButtonStyle()).padding(.top, Theme.Spacing.s)
            }
        }
        .padding(Theme.Spacing.xl)
        .frame(maxWidth: .infinity)
    }
}
