import AppKit
import ServiceManagement
import HalcyonCore

/// Small wrappers around NSWorkspace and System Settings deep links.
@MainActor
enum Workspace {
    static func runningBundleIDs() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    static func isInstalled(bundleID: String) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
    }

    static func isRunning(bundleID: String) -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier?.caseInsensitiveCompare(bundleID) == .orderedSame }
    }

    static func reveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    static func open(_ path: String) {
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    static func icon(for path: String) -> NSImage {
        NSWorkspace.shared.icon(forFile: path)
    }

    static func openTrash() {
        let trash = FileManager.default.urls(for: .trashDirectory, in: .userDomainMask).first
        if let trash { NSWorkspace.shared.open(trash) }
    }

    enum SettingsPane: String {
        case fullDiskAccess = "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
        case filesAndFolders = "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders"
        case privacySecurity = "x-apple.systempreferences:com.apple.preference.security"
        case loginItems = "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
        case softwareUpdate = "x-apple.systempreferences:com.apple.Software-Update-Settings.extension"
        case storage = "x-apple.systempreferences:com.apple.settings.Storage"
        case appManagement = "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles"
    }

    static func openSettings(_ pane: SettingsPane) {
        if let url = URL(string: pane.rawValue) { NSWorkspace.shared.open(url) }
    }

    static func openActivityMonitor() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// Mounted, browsable volumes other than the startup disk (external and network drives).
    static func externalVolumes() -> [URL] {
        let keys: [URLResourceKey] = [.volumeIsRootFileSystemKey, .volumeIsBrowsableKey, .volumeNameKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return urls.filter { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return values?.volumeIsRootFileSystem == false && values?.volumeIsBrowsable == true
        }
    }

    /// Shows an open panel for choosing folders. Returns nil if the user cancels.
    static func chooseFolders(message: String, allowsMultiple: Bool = true) -> [String]? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = allowsMultiple
        panel.canCreateDirectories = false
        panel.message = message
        panel.prompt = "Choose"
        guard panel.runModal() == .OK else { return nil }
        return panel.urls.map { PathUtilities.realPath($0.path) ?? $0.path }
    }

    static func chooseFile(message: String) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.message = message
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return url.path
    }
}

/// Launch at login via the supported ServiceManagement API (no custom launch agents).
@MainActor
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static var statusDescription: String {
        switch SMAppService.mainApp.status {
        case .enabled: "Enabled"
        case .requiresApproval: "Waiting for your approval in System Settings → Login Items"
        case .notRegistered: "Off"
        case .notFound: "Unavailable for this copy of the app"
        @unknown default: "Unknown"
        }
    }

    static func set(_ enabled: Bool) throws {
        if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}
