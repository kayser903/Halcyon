import SwiftUI
import HalcyonCore

enum AppearancePreference: String, CaseIterable, Identifiable, Codable {
    case system, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: "Follow macOS"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// User preferences, stored locally in UserDefaults.
///
/// Note what is *not* here: there is no setting that skips the cleanup confirmation or
/// pre-authorises any category. Explicit consent cannot be turned off.
@MainActor
final class AppSettings: ObservableObject {
    private let defaults: UserDefaults

    @Published var appearance: AppearancePreference { didSet { save("appearance", appearance.rawValue) } }
    @Published var themePalette: ThemePalette {
        didSet {
            Theme.palette = themePalette
            save("themePalette", themePalette.rawValue)
        }
    }
    @Published var largeFileThresholdMB: Int { didSet { save("largeFileThresholdMB", largeFileThresholdMB) } }
    @Published var largeFileRoots: [String] { didSet { save("largeFileRoots", largeFileRoots) } }
    @Published var duplicateRoots: [String] { didSet { save("duplicateRoots", duplicateRoots) } }
    @Published var duplicateMinimumKB: Int { didSet { save("duplicateMinimumKB", duplicateMinimumKB) } }
    @Published var duplicateByteComparison: Bool { didSet { save("duplicateByteComparison", duplicateByteComparison) } }
    @Published var includeHiddenFiles: Bool { didSet { save("includeHiddenFiles", includeHiddenFiles) } }
    @Published var excludedPaths: [String] { didSet { save("excludedPaths", excludedPaths) } }
    @Published var historyRetentionDays: Int { didSet { save("historyRetentionDays", historyRetentionDays) } }
    @Published var keepCleanupHistory: Bool { didSet { save("keepCleanupHistory", keepCleanupHistory) } }
    @Published var clamscanPath: String { didSet { save("clamscanPath", clamscanPath) } }
    @Published var smartScanCategories: Set<ScanCategory> { didSet { save("smartScanCategories", smartScanCategories.map(\.rawValue)) } }
    @Published var hasCompletedOnboarding: Bool { didSet { save("hasCompletedOnboarding", hasCompletedOnboarding) } }
    @Published var showLaunchAnimation: Bool { didSet { save("showLaunchAnimation", showLaunchAnimation) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let home = SystemLocations.current.home
        appearance = AppearancePreference(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        let palette = ThemePalette(rawValue: defaults.string(forKey: "themePalette") ?? "") ?? .aurora
        themePalette = palette
        Theme.palette = palette
        largeFileThresholdMB = defaults.object(forKey: "largeFileThresholdMB") as? Int ?? 500
        largeFileRoots = defaults.stringArray(forKey: "largeFileRoots") ?? ["Downloads", "Movies", "Desktop", "Documents"].map { home + "/" + $0 }
        duplicateRoots = defaults.stringArray(forKey: "duplicateRoots") ?? [home + "/Downloads", home + "/Documents"]
        duplicateMinimumKB = defaults.object(forKey: "duplicateMinimumKB") as? Int ?? 1024
        duplicateByteComparison = defaults.object(forKey: "duplicateByteComparison") as? Bool ?? true
        includeHiddenFiles = defaults.bool(forKey: "includeHiddenFiles")
        excludedPaths = defaults.stringArray(forKey: "excludedPaths") ?? []
        historyRetentionDays = defaults.object(forKey: "historyRetentionDays") as? Int ?? 90
        keepCleanupHistory = defaults.object(forKey: "keepCleanupHistory") as? Bool ?? true
        clamscanPath = defaults.string(forKey: "clamscanPath") ?? ""
        let stored = defaults.stringArray(forKey: "smartScanCategories")?.compactMap(ScanCategory.init(rawValue:))
        smartScanCategories = Set(stored ?? [.systemJunk, .appCache, .browserCache, .leftovers])
        hasCompletedOnboarding = defaults.bool(forKey: "hasCompletedOnboarding")
        showLaunchAnimation = defaults.object(forKey: "showLaunchAnimation") as? Bool ?? true
    }

    private func save(_ key: String, _ value: Any) {
        defaults.set(value, forKey: key)
    }

    var largeFileThresholdBytes: Int64 { Int64(max(largeFileThresholdMB, 1)) * 1_048_576 }
}
