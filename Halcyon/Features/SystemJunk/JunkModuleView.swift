import SwiftUI
import AppKit
import HalcyonCore

/// System Junk, Application Cache and Leftover Files share this page.
struct JunkModuleView: View {
    let model: ModuleModel
    let item: SidebarItem
    let subtitle: String

    var body: some View {
        ModuleScaffold(model: model, item: item, subtitle: subtitle) {
            ScanIntroCard(symbol: item.symbol, tint: item.tint, title: introTitle, points: introPoints) { model.scan() }
        } results: {
            ResultsList(model: model, displayName: AppNames.displayName(for:))
        }
    }

    private var introTitle: String {
        switch model.category {
        case .systemJunk: "Find old logs, crash reports and temporary files"
        case .appCache: "Measure the caches apps keep on this Mac"
        default: "Look for files left behind by deleted apps"
        }
    }

    private var introPoints: [String] {
        switch model.category {
        case .systemJunk:
            ["Only allowlisted locations in your Library and temporary folder are checked",
             "Logs older than 7 days and crash reports older than 3 days",
             "Xcode and developer caches are shown for review, never pre-selected",
             "Scanning is read-only; nothing changes until you confirm"]
        case .appCache:
            ["Checks ~/Library/Caches, where apps keep data they can recreate",
             "macOS system caches and browser caches are excluded here",
             "Caches of running apps are flagged and not pre-selected",
             "Scanning is read-only; nothing changes until you confirm"]
        default:
            ["Matches support folders by bundle identifier, never by name alone",
             "Anything that belongs to an installed app, helper or Apple is ignored",
             "Each finding shows a confidence level — nothing is pre-selected",
             "Scanning is read-only; nothing changes until you confirm"]
        }
    }
}

/// Resolves "com.example.App" to the app's display name when the app is installed.
enum AppNames {
    // Only ever touched from SwiftUI view bodies, which run on the main thread.
    nonisolated(unsafe) private static var cache: [String: String] = [:]

    static func displayName(for group: ScanGroup) -> String {
        guard let bundleID = group.items.first?.relatedApp else { return group.title }
        if let cached = cache[bundleID] { return cached }
        var name = group.title
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        cache[bundleID] = name
        return name
    }
}
