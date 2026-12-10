import SwiftUI

/// Soft, colourful glow behind every page, built from the active palette.
/// Static (no animation) so it costs nothing while scanning.
struct AuroraBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let colors = Theme.palette.colors
        let strength = scheme == .dark ? 0.26 : 0.22
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                (scheme == .dark ? Color(hex: 0x111320) : Color(hex: 0xF7F8FB))
                Circle()
                    .fill(colors[0])
                    .frame(width: w * 0.65, height: w * 0.65)
                    .position(x: w * 0.12, y: h * 0.05)
                    .opacity(strength)
                Circle()
                    .fill(colors[1])
                    .frame(width: w * 0.6, height: w * 0.6)
                    .position(x: w * 0.95, y: h * 0.25)
                    .opacity(strength * 0.85)
                Circle()
                    .fill(colors[2])
                    .frame(width: w * 0.7, height: w * 0.7)
                    .position(x: w * 0.55, y: h * 1.05)
                    .opacity(strength * 0.8)
            }
            .blur(radius: 130)
            .overlay((scheme == .dark ? Color.black : Color.white).opacity(scheme == .dark ? 0.18 : 0.28))
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Gently drifting light blobs for the dashboard hero. Respects Reduce Motion.
struct HeroGlow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Circle().fill(.white.opacity(0.35))
                    .frame(width: geo.size.width * 0.45)
                    .offset(x: geo.size.width * (phase ? 0.32 : 0.22), y: -geo.size.height * (phase ? 0.35 : 0.2))
                Circle().fill(Theme.palette.colors[2].opacity(0.45))
                    .frame(width: geo.size.width * 0.4)
                    .offset(x: geo.size.width * (phase ? 0.05 : 0.15), y: geo.size.height * (phase ? 0.45 : 0.35))
                Circle().fill(Theme.palette.colors[0].opacity(0.45))
                    .frame(width: geo.size.width * 0.35)
                    .offset(x: -geo.size.width * (phase ? 0.35 : 0.25), y: geo.size.height * 0.1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .blur(radius: 60)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) { phase = true }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A row of palette swatches for choosing the app's colour story.
struct PalettePicker: View {
    @Binding var selection: ThemePalette

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            ForEach(ThemePalette.allCases) { palette in
                Button {
                    selection = palette
                } label: {
                    VStack(spacing: 6) {
                        Circle()
                            .fill(LinearGradient(colors: palette.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 38, height: 38)
                            .overlay(Circle().strokeBorder(.white.opacity(0.6), lineWidth: 1))
                            .overlay(
                                Circle().strokeBorder(palette.accent, lineWidth: 3).padding(-5)
                                    .opacity(selection == palette ? 1 : 0)
                            )
                            .shadow(color: palette.colors[1].opacity(0.45), radius: 6, y: 2)
                        Text(palette.title).font(.caption.weight(selection == palette ? .semibold : .regular))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(palette.title) colour theme")
                .accessibilityAddTraits(selection == palette ? .isSelected : [])
            }
        }
    }
}
