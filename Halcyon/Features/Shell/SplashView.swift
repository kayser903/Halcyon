import SwiftUI
import AppKit

/// The launch animation: a short cartoon of what Halcyon does, about 9.5 seconds.
///
/// 1. A tired, cluttered Mac: caches, logs, duplicates and leftovers pile up on its screen.
/// 2. A friendly magnifier scans it. Each item gets a label; nothing is touched.
/// 3. A checklist: you choose what goes.
/// 4. A broom sweeps the clutter off the screen and into the Trash.
/// 5. The Mac smiles, sparkles pop, and the Halcyon logo and name appear.
///
/// Click, press Return or Escape, or use "Skip" to end it early. With Reduce Motion
/// it's a brief, still title card. Every frame is a pure function of the elapsed time.
struct SplashView: View {
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var finished = false

    /// Length of the full story, in seconds.
    static let duration: Double = 9.6

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            AuroraBackground()

            if reduceMotion {
                fitted(SplashStory(t: 9.2))
            } else {
                TimelineView(.animation) { context in
                    fitted(SplashStory(t: CGFloat(context.date.timeIntervalSince(start))))
                }
            }

            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Button(action: finish) {
                        HStack(spacing: 4) {
                            Text("Skip")
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                        }
                        .font(.system(size: 13, weight: .medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(.thickMaterial))
                        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Skip the introduction")
                }
            }
            .padding(22)
        }
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.return) { finish(); return .handled }
        .onKeyPress(.escape) { finish(); return .handled }
        .task {
            start = Date()
            try? await Task.sleep(for: .seconds(reduceMotion ? 1.2 : Self.duration))
            finish()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Halcyon introduction")
    }

    /// Lays the story out on a fixed 860 × 640 stage and scales it to the window.
    private func fitted(_ story: SplashStory) -> some View {
        GeometryReader { geo in
            let scale = min(1.2, geo.size.width / 860, geo.size.height / 640)
            story
                .frame(width: 860, height: 640)
                .scaleEffect(scale)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .accessibilityHidden(true)
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        onFinish()
    }
}

// MARK: - Timing helpers

/// 0 before `a`, 1 after `b`, linear in between.
private func ramp(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
    min(max((t - a) / (b - a), 0), 1)
}

/// Smoothstep easing.
private func ease(_ x: CGFloat) -> CGFloat { x * x * (3 - 2 * x) }

/// Ease-out with a little overshoot, for things that pop in.
private func backOut(_ x: CGFloat) -> CGFloat {
    guard x > 0 else { return 0 }
    let c1: CGFloat = 1.70158
    let c3 = c1 + 1
    return 1 + c3 * pow(x - 1, 3) + c1 * pow(x - 1, 2)
}

private func lerp(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat { a + (b - a) * x }

/// A single up-and-down pulse between `a` and `b`.
private func bump(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
    let r = ramp(t, a, b)
    return (r > 0 && r < 1) ? sin(.pi * r) : 0
}

private func bezier(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ p: CGFloat) -> CGPoint {
    let q = 1 - p
    return CGPoint(x: q * q * a.x + 2 * q * p * c.x + p * p * b.x,
                   y: q * q * a.y + 2 * q * p * c.y + p * p * b.y)
}

// MARK: - The story

private struct SplashStory: View {
    let t: CGFloat

    // Beats (seconds)
    private static let scanStart: CGFloat = 1.95
    private static let reviewStart: CGFloat = 3.7
    private static let sweepStart: CGFloat = 4.85
    private static let sweepEnd: CGFloat = 6.15
    private static let happyStart: CGFloat = 6.35
    private static let finaleStart: CGFloat = 7.3

    // Stage geometry: the Mac's screen centre and size, in stage coordinates.
    private static let screenCenter = CGPoint(x: 0, y: -26)
    private static let screenSize = CGSize(width: 312, height: 184)
    private static let trashCenter = CGPoint(x: 290, y: 84)
    private static let ink = Color(hex: 0x2A2F45)

    struct Caption {
        let title: String
        let detail: String
        let start: CGFloat
        let end: CGFloat
    }

    static let captions: [Caption] = [
        Caption(title: "Over time, every Mac gathers clutter.",
                detail: "Caches, logs, duplicates and leftovers quietly pile up.", start: 0.2, end: scanStart),
        Caption(title: "Halcyon takes a careful look.",
                detail: "Scanning only reads. Nothing is moved or changed.", start: scanStart, end: reviewStart),
        Caption(title: "You choose what goes.",
                detail: "Every category waits for your OK.", start: reviewStart, end: sweepStart),
        Caption(title: "Swept neatly into the Trash.",
                detail: "Nothing is erased for good, so you can always put it back.", start: sweepStart, end: happyStart),
        Caption(title: "Ahh… calm and clean.",
                detail: "That's how your Mac feels with Halcyon.", start: happyStart, end: finaleStart),
    ]

    struct Junk {
        let symbol: String
        let label: String
        let tint: Color
        let x: CGFloat   // relative to the screen centre
        let y: CGFloat
        let tilt: Double
    }

    static let junk: [Junk] = [
        Junk(symbol: "shippingbox.fill", label: "Caches", tint: Theme.amber, x: -112, y: -54, tilt: -12),
        Junk(symbol: "doc.text.fill", label: "Logs", tint: Theme.sky, x: -46, y: -66, tilt: 8),
        Junk(symbol: "doc.on.doc.fill", label: "Duplicates", tint: Theme.violet, x: 54, y: -62, tilt: -6),
        Junk(symbol: "archivebox.fill", label: "Old installers", tint: Theme.coral, x: 116, y: -26, tilt: 14),
        Junk(symbol: "globe", label: "Browser data", tint: Theme.teal, x: -116, y: 36, tilt: 10),
        Junk(symbol: "film.fill", label: "Large files", tint: Theme.indigo, x: -10, y: 64, tilt: -4),
        Junk(symbol: "puzzlepiece.extension.fill", label: "Leftovers", tint: Theme.pink, x: 108, y: 52, tilt: -10),
    ]

    /// Grey dust specks on the screen, in screen coordinates.
    static let dust: [(x: CGFloat, y: CGFloat, size: CGFloat)] = (0..<22).map { i in
        let x = CGFloat((i * 71) % 290) - 145
        let y = CGFloat((i * 47) % 170) - 85
        let size = CGFloat(3 + (i * 13) % 4)
        return (x: x, y: y, size: size)
    }

    var body: some View {
        ZStack {
            captionLayer.offset(y: -246)

            stage
                .offset(y: 34)
                .opacity(1 - stageOut)
                .scaleEffect(1 - 0.12 * stageOut)
                .blur(radius: 6 * stageOut)

            finale

            progressDots.offset(y: 294)
        }
        .frame(width: 860, height: 640)
    }

    // MARK: Derived timing

    private var stageOut: CGFloat { ease(ramp(t, Self.finaleStart - 0.05, Self.finaleStart + 0.4)) }
    private var scanProgress: CGFloat { ease(ramp(t, Self.scanStart + 0.2, Self.reviewStart - 0.25)) }
    private var scanX: CGFloat { lerp(-150, 150, scanProgress) }
    private var scanVisibility: CGFloat { ramp(t, Self.scanStart, Self.scanStart + 0.3) * (1 - ramp(t, Self.reviewStart - 0.25, Self.reviewStart + 0.05)) }
    private var broomProgress: CGFloat { ramp(t, Self.sweepStart, Self.sweepEnd) }
    private var broomX: CGFloat { lerp(-200, 210, broomProgress) }
    private var broomVisibility: CGFloat { ramp(t, Self.sweepStart - 0.15, Self.sweepStart + 0.05) * (1 - ramp(t, Self.sweepEnd - 0.05, Self.sweepEnd + 0.2)) }
    private var macHop: CGFloat { -sin(.pi * ramp(t, Self.happyStart, Self.happyStart + 0.5)) * 16 }

    /// When the broom reaches a junk item and flicks it towards the Trash.
    private func leaveTime(_ item: Junk) -> CGFloat {
        let p = (item.x - 30 + 200) / 410
        return Self.sweepStart + (Self.sweepEnd - Self.sweepStart) * min(max(p, 0), 1)
    }

    // MARK: Captions

    private var captionLayer: some View {
        ZStack {
            ForEach(0..<Self.captions.count, id: \.self) { i in
                let caption = Self.captions[i]
                let fadeIn = ease(ramp(t, caption.start, caption.start + 0.35))
                let fadeOut = ease(ramp(t, caption.end - 0.3, caption.end))
                VStack(spacing: 8) {
                    Text(caption.title)
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                    Text(caption.detail)
                        .font(.system(size: 16))
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .opacity(fadeIn * (1 - fadeOut))
                .offset(y: 14 * (1 - fadeIn) - 10 * fadeOut)
                .blur(radius: 4 * fadeOut)
            }
        }
    }

    private var progressDots: some View {
        let starts = Self.captions.map(\.start) + [Self.finaleStart]
        let current = starts.lastIndex(where: { t >= $0 }) ?? 0
        return HStack(spacing: 7) {
            ForEach(0..<starts.count, id: \.self) { i in
                Capsule()
                    .fill(i == current ? Theme.accent : Color.primary.opacity(0.15))
                    .frame(width: i == current ? 18 : 7, height: 7)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: current)
        .opacity(ramp(t, 0.3, 0.6))
    }

    // MARK: Stage

    private var stage: some View {
        ZStack {
            Ellipse()
                .fill(Color.black.opacity(0.10))
                .frame(width: 320, height: 26)
                .blur(radius: 10)
                .offset(y: 148)
                .opacity(ramp(t, 0.1, 0.5))

            checklist.offset(x: -290, y: -10)
            trashCan.offset(x: Self.trashCenter.x, y: Self.trashCenter.y)
            movedChip.offset(x: Self.trashCenter.x, y: Self.trashCenter.y + 64)

            mac.offset(y: macHop)

            scanner
            dustPuffs
            broom

            ForEach(0..<Self.junk.count, id: \.self) { i in
                junkItem(i)
            }

            sparkles
        }
        .frame(width: 860, height: 420)
    }

    // MARK: The Mac

    private var mac: some View {
        let enter = backOut(ramp(t, 0, 0.75))
        let shiver = sin(t * 11) * 0.7 * ramp(t, 0.9, 1.1) * (1 - ramp(t, 1.6, 1.9))
        let stand = LinearGradient(colors: [Color(hex: 0xE6E9F0), Color(hex: 0xC6CBD7)], startPoint: .top, endPoint: .bottom)
        return ZStack {
            Capsule().fill(stand).frame(width: 156, height: 12).offset(y: 131)
            Taper(topInset: 6, bottomInset: 0).fill(stand).frame(width: 56, height: 32).offset(y: 110)
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0xFFFFFF), Color(hex: 0xE8EBF2)], startPoint: .top, endPoint: .bottom))
                .frame(width: 340, height: 230)
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.white.opacity(0.9), lineWidth: 1))
                .shadow(color: Color.black.opacity(0.13), radius: 18, y: 10)
                .offset(y: -20)
            Circle().fill(Color.black.opacity(0.22)).frame(width: 5, height: 5).offset(y: -127)
            screen.offset(x: Self.screenCenter.x, y: Self.screenCenter.y)
        }
        .scaleEffect(max(0.01, enter))
        .opacity(ramp(t, 0, 0.25))
        .rotationEffect(.degrees(Double(shiver)))
    }

    private var screen: some View {
        let w = Self.screenSize.width
        let h = Self.screenSize.height
        let wiped = max(0, min(w, broomX + 10 + w / 2))
        return ZStack {
            LinearGradient(colors: [Color(hex: 0x9CA3B0), Color(hex: 0x7C8494)], startPoint: .top, endPoint: .bottom)
            dustSpecks
            ZStack {
                Theme.heroGradient
                LinearGradient(colors: [Color.white.opacity(0.35), .clear], startPoint: .top, endPoint: .center)
            }
            .mask(alignment: .leading) { Rectangle().frame(width: wiped) }
            scanLight
            face
            sweatDrop
            screenShine
        }
        .frame(width: w, height: h)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var dustSpecks: some View {
        ZStack {
            ForEach(0..<Self.dust.count, id: \.self) { i in
                let d = Self.dust[i]
                let swept = ramp(broomX, d.x - 40, d.x - 10)
                Circle()
                    .fill(Color.white.opacity(0.45))
                    .frame(width: d.size, height: d.size)
                    .offset(x: d.x, y: d.y)
                    .opacity(ramp(t, 0.4 + CGFloat(i) * 0.03, 0.8 + CGFloat(i) * 0.03) * (1 - swept))
            }
        }
    }

    private var scanLight: some View {
        ZStack {
            LinearGradient(colors: [Theme.accent.opacity(0), Theme.accent.opacity(0.3)], startPoint: .leading, endPoint: .trailing)
                .frame(width: 90)
                .offset(x: scanX - 45)
            Rectangle()
                .fill(LinearGradient(colors: [Color.white, Theme.accent.opacity(0.8)], startPoint: .top, endPoint: .bottom))
                .frame(width: 3)
                .shadow(color: .white, radius: 6)
                .offset(x: scanX)
        }
        .opacity(scanVisibility)
    }

    private var lookOffset: CGFloat {
        if t < Self.reviewStart { return scanX / 150 * 4 }
        if t < Self.sweepStart { return -4 }
        return max(-4, min(4, broomX / 200 * 4))
    }

    private var face: some View {
        let tired = 1 - ramp(t, Self.scanStart - 0.1, Self.scanStart + 0.2)
        let happy = ramp(t, Self.sweepEnd - 0.1, Self.happyStart)
        let curious = (1 - tired) * (1 - happy)
        let blink = 1 - 0.9 * max(bump(t, 3.0, 3.18), bump(t, 4.45, 4.63))
        let mouth = t < Self.reviewStart
            ? lerp(-0.55, 0.05, ease(ramp(t, Self.scanStart, Self.scanStart + 0.5)))
            : lerp(0.05, 1.0, ease(ramp(t, Self.sweepEnd - 0.25, Self.happyStart + 0.1)))
        let ink = Self.ink.opacity(0.85)
        let stroke = StrokeStyle(lineWidth: 4.5, lineCap: .round)
        return ZStack {
            ForEach([-1, 1], id: \.self) { side in
                let s = CGFloat(side)
                Capsule().fill(ink)
                    .frame(width: 20, height: 4)
                    .rotationEffect(.degrees(Double(side) * 9))
                    .offset(x: s * 30, y: -12)
                    .opacity(tired)
                Capsule().fill(ink)
                    .frame(width: 10, height: 13)
                    .scaleEffect(x: 1, y: blink)
                    .offset(x: s * 30 + lookOffset, y: -14)
                    .opacity(curious)
                Smile(curve: -1)
                    .stroke(ink, style: stroke)
                    .frame(width: 22, height: 10)
                    .offset(x: s * 30, y: -10)
                    .opacity(happy)
                Ellipse().fill(Theme.pink.opacity(0.5))
                    .frame(width: 18, height: 10)
                    .offset(x: s * 48, y: 6)
                    .opacity(happy)
            }
            Smile(curve: mouth)
                .stroke(ink, style: stroke)
                .frame(width: 40, height: 16)
                .offset(y: 20)
        }
        .scaleEffect(1 + 0.08 * bump(t, Self.happyStart, Self.happyStart + 0.5))
        .opacity(ramp(t, 0.35, 0.6))
    }

    private var sweatDrop: some View {
        Image(systemName: "drop.fill")
            .font(.system(size: 15))
            .foregroundStyle(Theme.sky.opacity(0.9))
            .offset(x: 64, y: -38 + 10 * ramp(t, 0.9, 1.9))
            .opacity(ramp(t, 0.9, 1.1) * (1 - ramp(t, 1.7, 1.95)))
    }

    private var screenShine: some View {
        LinearGradient(colors: [.clear, Color.white.opacity(0.7), .clear], startPoint: .leading, endPoint: .trailing)
            .frame(width: 70, height: 320)
            .rotationEffect(.degrees(20))
            .offset(x: lerp(-240, 240, ease(ramp(t, Self.happyStart, Self.happyStart + 0.6))))
            .opacity(ramp(t, Self.happyStart, Self.happyStart + 0.05) * (1 - ramp(t, Self.happyStart + 0.55, Self.happyStart + 0.6)))
    }

    // MARK: Characters

    private var scanner: some View {
        let x = Self.screenCenter.x + scanX
        let y = Self.screenCenter.y - 6 + sin(t * 5) * 6
        let blink = 1 - 0.9 * bump(t, 2.7, 2.86)
        return MagnifierFigure(blink: blink)
            .rotationEffect(.degrees(-8 + Double(sin(t * 3)) * 6))
            .scaleEffect(0.6 + 0.4 * backOut(ramp(t, Self.scanStart, Self.scanStart + 0.4)))
            .offset(x: x, y: y)
            .opacity(scanVisibility)
    }

    private var broom: some View {
        let x = Self.screenCenter.x + broomX
        let swing = Double(sin(t * 16)) * 10
        return BroomFigure()
            .rotationEffect(.degrees(22 + swing), anchor: .bottom)
            .offset(x: x, y: Self.screenCenter.y + 92 - 64 - 4 + sin(t * 16) * 2)
            .opacity(broomVisibility)
    }

    private var dustPuffs: some View {
        ZStack {
            ForEach(0..<4, id: \.self) { k in
                let kk = CGFloat(k)
                Circle()
                    .fill(Color.white.opacity(0.7))
                    .frame(width: 12 + kk * 4, height: 12 + kk * 4)
                    .blur(radius: 2)
                    .offset(x: Self.screenCenter.x + broomX - 30 - kk * 18,
                            y: Self.screenCenter.y + 80 - kk * 5 + sin(t * 12 + kk) * 3)
                    .opacity(broomVisibility * 0.55 * (1 - kk / 4) * (0.6 + 0.4 * sin(t * 12 + kk)))
            }
        }
    }

    private func junkItem(_ i: Int) -> some View {
        let item = Self.junk[i]
        let ii = CGFloat(i)
        let appear = backOut(ramp(t, 0.35 + ii * 0.12, 0.7 + ii * 0.12))
        let base = CGPoint(x: Self.screenCenter.x + item.x, y: Self.screenCenter.y + item.y)
        let leave = leaveTime(item)
        let fly = ramp(t, leave, leave + 0.6)
        let p = fly * fly
        let target = CGPoint(x: Self.trashCenter.x, y: Self.trashCenter.y - 34)
        let control = CGPoint(x: (base.x + target.x) / 2 + 20, y: min(base.y, target.y) - 150)
        let pos = bezier(base, control, target, p)
        let wobble = sin(t * 2.4 + ii) * 2.5 * (1 - fly)
        let tagged = ramp(scanX, item.x - 10, item.x + 10)
        let highlight = tagged * (1 - ramp(t, Self.reviewStart + 0.2, Self.reviewStart + 0.6))
        let tagOpacity = tagged * (1 - ramp(fly, 0, 0.25))
        return ZStack {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(item.tint.gradient)
                    .frame(width: 36, height: 36)
                    .shadow(color: item.tint.opacity(0.35), radius: 5, y: 3)
                Image(systemName: item.symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white, lineWidth: 2)
                    .frame(width: 44, height: 44)
                    .opacity(highlight)
            }
            .rotationEffect(.degrees(item.tilt + Double(sin(t * 1.7 + ii)) * 4 + Double(fly) * 300))
            .scaleEffect(1 - 0.55 * fly)

            Text(item.label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .fixedSize()
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(Self.ink.opacity(0.82)))
                .offset(y: 30)
                .opacity(tagOpacity)
                .scaleEffect(0.8 + 0.2 * tagged)
        }
        .scaleEffect(max(0.01, appear))
        .offset(x: pos.x, y: pos.y + wobble)
        .opacity(ramp(t, 0.35 + ii * 0.12, 0.45 + ii * 0.12) * (1 - ramp(fly, 0.85, 1)))
    }

    private var checklist: some View {
        let shown = ease(ramp(t, Self.reviewStart - 0.05, Self.reviewStart + 0.3))
        let gone = ease(ramp(t, Self.sweepStart + 0.1, Self.sweepStart + 0.45))
        let names = ["Caches", "Logs", "Duplicates", "Leftovers"]
        return VStack(alignment: .leading, spacing: 9) {
            Text("Review").font(.system(size: 13, weight: .semibold))
            ForEach(0..<names.count, id: \.self) { k in
                let kk = CGFloat(k)
                let tick = backOut(ramp(t, Self.reviewStart + 0.25 + kk * 0.17, Self.reviewStart + 0.5 + kk * 0.17))
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(Color.secondary.opacity(0.5), lineWidth: 1.5)
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(Theme.accent)
                            .scaleEffect(max(0.01, tick))
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .scaleEffect(max(0.01, tick))
                    }
                    .frame(width: 18, height: 18)
                    Text(names[k]).font(.system(size: 12))
                    Spacer(minLength: 0)
                }
            }
            Text("Move to Trash")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(Capsule().fill(Theme.accentGradient))
                .scaleEffect(1 - 0.1 * bump(t, Self.sweepStart - 0.2, Self.sweepStart))
        }
        .padding(14)
        .frame(width: 170)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.thickMaterial))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
        .shadow(color: Color.black.opacity(0.10), radius: 14, y: 8)
        .scaleEffect(0.9 + 0.1 * shown)
        .offset(x: -40 * (1 - shown) - 30 * gone)
        .opacity(shown * (1 - gone))
    }

    private var trashCan: some View {
        let shown = backOut(ramp(t, Self.sweepStart - 0.3, Self.sweepStart + 0.1))
        let open = ease(ramp(t, Self.sweepStart, Self.sweepStart + 0.2)) * (1 - ease(ramp(t, Self.happyStart - 0.1, Self.happyStart + 0.1)))
        let landings = Self.junk.map { leaveTime($0) + 0.6 }
        let squash = landings.map { bump(t, $0, $0 + 0.2) }.max() ?? 0
        let metal = LinearGradient(colors: [Color(hex: 0xF3F5F9), Color(hex: 0xCDD3DE)], startPoint: .top, endPoint: .bottom)
        return ZStack {
            Taper(topInset: 0, bottomInset: 7)
                .fill(metal)
                .frame(width: 66, height: 74)
                .overlay {
                    HStack(spacing: 11) {
                        ForEach(0..<3, id: \.self) { _ in
                            Capsule().fill(Theme.slate.opacity(0.25)).frame(width: 3, height: 46)
                        }
                    }
                }
                .shadow(color: Color.black.opacity(0.12), radius: 8, y: 5)
            ZStack {
                Capsule().fill(metal).frame(width: 78, height: 10)
                Capsule().fill(Color(hex: 0xC2C8D4)).frame(width: 22, height: 7).offset(y: -7)
            }
            .rotationEffect(.degrees(-40 * Double(open)), anchor: .leading)
            .offset(y: -42)
        }
        .scaleEffect(x: 1 + 0.06 * squash, y: 1 - 0.08 * squash, anchor: .bottom)
        .scaleEffect(max(0.01, shown))
        .opacity(ramp(t, Self.sweepStart - 0.3, Self.sweepStart - 0.15))
    }

    private var movedChip: some View {
        HStack(spacing: 5) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.leaf)
            Text("In the Trash").font(.system(size: 11, weight: .semibold))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(.thickMaterial))
        .fixedSize()
        .scaleEffect(max(0.01, backOut(ramp(t, Self.happyStart - 0.1, Self.happyStart + 0.25))))
        .opacity(ramp(t, Self.happyStart - 0.1, Self.happyStart))
    }

    private var sparkles: some View {
        let spots: [(CGFloat, CGFloat, CGFloat)] = [(-205, -120, 30), (196, -132, 26), (-178, 40, 20), (205, 8, 22), (-64, -172, 18), (92, -168, 24)]
        return ZStack {
            ForEach(0..<spots.count, id: \.self) { k in
                let s = spots[k]
                let pop = backOut(ramp(t, Self.happyStart + CGFloat(k) * 0.06, Self.happyStart + 0.4 + CGFloat(k) * 0.06))
                Image(systemName: "sparkle")
                    .font(.system(size: s.2, weight: .medium))
                    .foregroundStyle(LinearGradient(colors: [.white, Theme.accent.opacity(0.9)], startPoint: .top, endPoint: .bottom))
                    .shadow(color: Theme.accent.opacity(0.6), radius: 6)
                    .rotationEffect(.degrees(Double(t) * 40 + Double(k) * 25))
                    .scaleEffect(max(0.01, pop))
                    .offset(x: s.0, y: s.1)
                    .opacity(ramp(t, Self.happyStart + CGFloat(k) * 0.06, Self.happyStart + 0.1 + CGFloat(k) * 0.06))
            }
        }
    }

    // MARK: Finale

    private var finale: some View {
        let start = Self.finaleStart
        let logoIn = backOut(ramp(t, start + 0.1, start + 0.7))
        let shown = ramp(t, start, start + 0.25)
        let shine = ease(ramp(t, start + 0.7, start + 1.4))
        let ripple = ease(ramp(t, start + 0.4, start + 1.3))
        let titleIn = ease(ramp(t, start + 0.45, start + 0.8))
        let taglineIn = ease(ramp(t, start + 0.6, start + 0.95))
        let pillsIn = ease(ramp(t, start + 0.8, start + 1.2))
        return VStack(spacing: 22) {
            ZStack {
                Circle()
                    .strokeBorder(Theme.accent.opacity(0.35), lineWidth: 2)
                    .frame(width: 200, height: 200)
                    .scaleEffect(0.9 + 0.8 * ripple)
                    .opacity(shown * (1 - ripple))
                logo(shine: shine)
                    .frame(width: 150, height: 150)
                    .shadow(color: Theme.accent.opacity(0.3), radius: 24, y: 10)
                    .scaleEffect(max(0.01, logoIn))
            }
            .frame(height: 220)
            VStack(spacing: 8) {
                Text("Halcyon")
                    .font(.system(size: 40, weight: .semibold))
                    .opacity(titleIn)
                    .offset(y: 10 * (1 - titleIn))
                Text("Keep your Mac calm and clean.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .opacity(taglineIn)
                    .offset(y: 10 * (1 - taglineIn))
            }
            HStack(spacing: 8) {
                pill("lock.shield.fill", "Private by design")
                pill("hand.raised.fill", "Nothing deleted without you")
                pill("heart.fill", "Free forever")
            }
            .opacity(pillsIn)
            .offset(y: 8 * (1 - pillsIn))
        }
        .opacity(shown)
    }

    private func logo(shine: CGFloat) -> some View {
        let icon = Image("HalcyonLogo").resizable()
        return icon.overlay {
            LinearGradient(colors: [.clear, Color.white.opacity(0.75), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: 60)
                .rotationEffect(.degrees(20))
                .offset(x: lerp(-190, 190, shine))
                .mask(icon)
                .allowsHitTesting(false)
        }
    }

    private func pill(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).foregroundStyle(Theme.accent)
            Text(text)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(Capsule().fill(.thickMaterial))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.07)))
    }
}

// MARK: - Shapes and figures

/// A curved line: positive `curve` bends down (a smile), negative bends up (a frown or a "^" eye).
private struct Smile: Shape {
    var curve: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.midY),
                          control: CGPoint(x: rect.midX, y: rect.midY + curve * rect.height))
        return path
    }
}

/// A trapezoid, for the Mac's stand, the Trash can and the broom head.
private struct Taper: Shape {
    var topInset: CGFloat
    var bottomInset: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + topInset, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - topInset, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - bottomInset, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + bottomInset, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// A friendly magnifying glass with eyes and a smile. Its frame is the lens.
private struct MagnifierFigure: View {
    let blink: CGFloat

    var body: some View {
        let ink = Color(hex: 0x2A2F45)
        ZStack {
            Capsule()
                .fill(LinearGradient(colors: [Color(hex: 0x4A5170), Color(hex: 0x2F3550)], startPoint: .top, endPoint: .bottom))
                .frame(width: 12, height: 36)
                .rotationEffect(.degrees(-45))
                .offset(x: 34, y: 34)
            Circle().fill(Color.white.opacity(0.45))
            Circle().strokeBorder(Theme.accent, lineWidth: 7)
            Circle().trim(from: 0.55, to: 0.7)
                .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .padding(12)
            HStack(spacing: 10) {
                Capsule().fill(ink).frame(width: 6, height: 9).scaleEffect(x: 1, y: blink)
                Capsule().fill(ink).frame(width: 6, height: 9).scaleEffect(x: 1, y: blink)
            }
            .offset(y: -3)
            Smile(curve: 0.9)
                .stroke(ink, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .frame(width: 12, height: 5)
                .offset(y: 9)
        }
        .frame(width: 58, height: 58)
        .shadow(color: Color.black.opacity(0.15), radius: 6, y: 4)
    }
}

/// A cartoon broom; its frame's bottom edge is the bristles' tips.
private struct BroomFigure: View {
    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(LinearGradient(colors: [Color(hex: 0xD29A66), Color(hex: 0xA8703F)], startPoint: .leading, endPoint: .trailing))
                .frame(width: 8, height: 86)
            Capsule()
                .fill(Theme.coral)
                .frame(width: 30, height: 8)
            Taper(topInset: 6, bottomInset: -4)
                .fill(LinearGradient(colors: [Color(hex: 0xF4CF86), Color(hex: 0xE2A94F)], startPoint: .top, endPoint: .bottom))
                .frame(width: 44, height: 34)
                .overlay {
                    HStack(spacing: 6) {
                        ForEach(0..<5, id: \.self) { _ in
                            Capsule().fill(Color(hex: 0xC98B3A).opacity(0.6)).frame(width: 2, height: 24)
                        }
                    }
                    .offset(y: 3)
                }
        }
        .frame(height: 128)
        .shadow(color: Color.black.opacity(0.15), radius: 5, y: 4)
    }
}
