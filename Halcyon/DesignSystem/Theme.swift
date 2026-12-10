import SwiftUI
import AppKit
import HalcyonCore

/// A selectable colour story. Every palette has three vivid stops used for the hero,
/// buttons, the storage ring and the aurora behind every page.
enum ThemePalette: String, CaseIterable, Identifiable, Codable {
    case aurora, sunset, ocean, orchid, forest

    var id: String { rawValue }

    var title: String {
        switch self {
        case .aurora: "Aurora"
        case .sunset: "Sunset"
        case .ocean: "Ocean"
        case .orchid: "Orchid"
        case .forest: "Forest"
        }
    }

    /// Three soft stops, from cool to warm — pastel enough to soothe, saturated enough to feel alive.
    var hexStops: [UInt32] {
        switch self {
        case .aurora: [0x86D9C9, 0x93A9F2, 0xC2AEF0]
        case .sunset: [0xFFC2A1, 0xF4A6BE, 0xBBA9F0]
        case .ocean: [0x8FD6EF, 0x8CA6EE, 0x9FE0D0]
        case .orchid: [0xF2B3D9, 0xB8A6F3, 0xA6C6F2]
        case .forest: [0xA8DDB8, 0x86CBC4, 0xA4B4E8]
        }
    }

    var colors: [Color] { hexStops.map { Color(hex: $0) } }

    /// The interactive accent (buttons, selection, checkboxes), deep enough for good contrast.
    var accent: Color {
        switch self {
        case .aurora: Color(light: 0x4F68D8, dark: 0x9AAEFF)
        case .sunset: Color(light: 0xC9587B, dark: 0xF5A3BC)
        case .ocean: Color(light: 0x2F74C8, dark: 0x8CC4F5)
        case .orchid: Color(light: 0x7D5BD6, dark: 0xBCA5F7)
        case .forest: Color(light: 0x2E8C70, dark: 0x8ED9B5)
        }
    }
}

/// Halcyon's visual language: vivid gradients over a soft aurora, frosted-glass cards,
/// generous spacing and continuous corners. Every colour adapts to Light and Dark Mode.
enum Theme {
    /// The active palette. Set by `RootView` from Settings; the view tree is rebuilt when it changes.
    nonisolated(unsafe) static var palette: ThemePalette = .aurora

    // MARK: Named colours — calm, slightly muted tones shared by categories and status
    static let teal = Color(light: 0x2FA592, dark: 0x6ED6C2)
    static let indigo = Color(light: 0x5B6AD6, dark: 0x9EA8F7)
    static let violet = Color(light: 0x8A6AD8, dark: 0xBFA8F5)
    static let amber = Color(light: 0xD4912F, dark: 0xF2C27A)
    static let coral = Color(light: 0xD8606E, dark: 0xF2A0A8)
    static let leaf = Color(light: 0x3E9F6E, dark: 0x86D6A8)
    static let sky = Color(light: 0x3B8CD6, dark: 0x8EC4F2)
    static let pink = Color(light: 0xC9649D, dark: 0xEFA8CF)
    static let lime = Color(light: 0x6C9F4A, dark: 0xADD68E)
    static let slate = Color(light: 0x5F6877, dark: 0xA7AFBF)

    static var accent: Color { palette.accent }

    static var heroGradient: LinearGradient {
        LinearGradient(colors: palette.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static var ringGradient: AngularGradient {
        AngularGradient(colors: palette.colors + [palette.colors[0]], center: .center)
    }

    /// Frosted glass that picks up a whisper of the background tint.
    static let cardBackground = Material.thickMaterial
    static let cardStroke = Color.primary.opacity(0.07)
    static let subtleFill = Color.primary.opacity(0.045)

    /// Soft wash used behind hero areas: the palette at low strength over glass.
    static var softWash: LinearGradient {
        LinearGradient(colors: palette.colors.map { $0.opacity(0.55) }, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Gradient for primary buttons: the accent with a gentle lift.
    static var accentGradient: LinearGradient {
        LinearGradient(colors: [accent.shifted(hue: -8, brightness: 0.08), accent], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    enum Radius {
        static let card: CGFloat = 18
        static let control: CGFloat = 12
        static let small: CGFloat = 8
    }

    enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 20
        static let xl: CGFloat = 28
        static let page: CGFloat = 28
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }

    /// A colour that resolves differently in Light and Dark Mode.
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: dark) : NSColor(hex: light)
        })
    }
}

extension Color {
    /// The same colour rotated around the colour wheel and slightly brightened — used for two-tone gradients.
    func shifted(hue degrees: Double, brightness: Double = 0.06) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            var resolved = NSColor.black
            appearance.performAsCurrentDrawingAppearance {
                resolved = NSColor(self).usingColorSpace(.sRGB) ?? NSColor(self)
            }
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            resolved.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            var newHue = h + CGFloat(degrees / 360)
            newHue -= floor(newHue)
            return NSColor(hue: newHue, saturation: s, brightness: min(b + CGFloat(brightness), 1), alpha: a)
        })
    }

    /// Gentle two-tone gradient from this colour (used by icon tiles).
    var vividGradient: LinearGradient {
        LinearGradient(colors: [self.shifted(hue: -6, brightness: 0.1), self.shifted(hue: 8, brightness: -0.02)],
                       startPoint: .top, endPoint: .bottom)
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

// MARK: Semantic styling of core types

extension ScanCategory {
    var symbol: String {
        switch self {
        case .systemJunk: "trash.circle"
        case .appCache: "shippingbox"
        case .largeFiles: "doc.text.magnifyingglass"
        case .duplicates: "square.on.square"
        case .browserCache: "globe"
        case .uninstaller: "xmark.app"
        case .leftovers: "puzzlepiece.extension"
        case .malware: "shield.lefthalf.filled"
        }
    }

    var tint: Color {
        switch self {
        case .systemJunk: Theme.teal
        case .appCache: Theme.sky
        case .largeFiles: Theme.violet
        case .duplicates: Theme.indigo
        case .browserCache: Theme.amber
        case .uninstaller: Theme.coral
        case .leftovers: Theme.lime
        case .malware: Theme.leaf
        }
    }
}

extension SafetyLevel {
    var tint: Color {
        switch self {
        case .safe: Theme.leaf
        case .review: Theme.amber
        case .caution: Theme.coral
        case .protected: Theme.slate
        }
    }

    var symbol: String {
        switch self {
        case .safe: "checkmark.seal.fill"
        case .review: "eye.fill"
        case .caution: "exclamationmark.triangle.fill"
        case .protected: "lock.fill"
        }
    }
}

extension FileKind {
    var symbol: String {
        switch self {
        case .video: "film"
        case .image: "photo"
        case .audio: "waveform"
        case .archive: "archivebox"
        case .document: "doc.richtext"
        case .installer: "shippingbox.and.arrow.backward"
        case .diskImage: "opticaldiscdrive"
        case .virtualMachine: "pc"
        case .developer: "hammer"
        case .application: "app.badge"
        case .other: "doc"
        }
    }

    var tint: Color {
        switch self {
        case .video: Theme.violet
        case .image: Theme.sky
        case .audio: Theme.coral
        case .archive: Theme.amber
        case .document: Theme.indigo
        case .installer: Theme.teal
        case .diskImage: Theme.slate
        case .virtualMachine: Theme.indigo
        case .developer: Theme.leaf
        case .application: Theme.teal
        case .other: Theme.slate
        }
    }
}

// MARK: Formatting

enum Format {
    static func bytes(_ value: Int64) -> String { ByteFormatter.string(value) }

    static func count(_ value: Int) -> String { value.formatted(.number) }

    static func relative(_ date: Date?) -> String {
        guard let date else { return "Never" }
        return date.formatted(.relative(presentation: .named))
    }

    static func date(_ date: Date?) -> String {
        guard let date else { return "—" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        if seconds < 1 { return "under a second" }
        return Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
    }

    private static let home = SystemLocations.current.home

    static func path(_ path: String) -> String {
        PathUtilities.abbreviatingHome(path, home: home)
    }
}
