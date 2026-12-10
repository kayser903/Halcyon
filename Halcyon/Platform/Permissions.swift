import Foundation
import HalcyonCore

/// What each feature needs and why. Shown in the Permissions page and before access prompts.
struct PermissionRequirement: Identifiable {
    let id: String
    let feature: String
    let symbol: String
    let needs: String
    let why: String
    let inspects: String
    let access: String
    let usage: String
}

enum PermissionCatalog {
    static let all: [PermissionRequirement] = [
        PermissionRequirement(id: "junk", feature: "System Junk & Application Cache", symbol: "trash.circle",
                              needs: "Your Library folder (no prompt needed)",
                              why: "Caches, logs and crash reports live in ~/Library.",
                              inspects: "File names, sizes and dates in allowlisted folders only.",
                              access: "Read while scanning; move to Trash only after you confirm.",
                              usage: "Shown to you on this Mac. Nothing leaves your computer."),
        PermissionRequirement(id: "personal", feature: "Large Files & Duplicates", symbol: "doc.text.magnifyingglass",
                              needs: "Folders you choose (Desktop, Documents, Downloads … ask once each)",
                              why: "These features look for big or repeated files in places you select.",
                              inspects: "File names, sizes and dates. Duplicate Finder also reads file contents to compare them.",
                              access: "Read while scanning; move to Trash only the files you select and confirm.",
                              usage: "File contents are hashed in memory only and never stored or sent."),
        PermissionRequirement(id: "browser", feature: "Browser Cleanup", symbol: "globe",
                              needs: "Full Disk Access for Safari's cache; other browsers need no extra permission",
                              why: "macOS protects Safari's data behind Full Disk Access.",
                              inspects: "The size of browser cache folders only. Never cookies, history, passwords or sessions.",
                              access: "Read while scanning; move cache folders to Trash only after you confirm.",
                              usage: "Shown to you on this Mac only."),
        PermissionRequirement(id: "uninstall", feature: "Uninstaller & Leftovers", symbol: "xmark.app",
                              needs: "Your Applications and Library folders; macOS may ask for App Management permission",
                              why: "To list apps and find their support files by bundle identifier.",
                              inspects: "App bundles' Info.plist and folders named after bundle identifiers.",
                              access: "Read while scanning; move selected items to Trash only after you confirm.",
                              usage: "Shown to you on this Mac only."),
        PermissionRequirement(id: "malware", feature: "Malware Scanner", symbol: "shield.lefthalf.filled",
                              needs: "Folders you choose to scan; an installed copy of ClamAV",
                              why: "ClamAV reads files to compare them with malware signatures.",
                              inspects: "File contents, locally, by ClamAV.",
                              access: "Read while scanning; quarantine moves a file only after you confirm.",
                              usage: "Signature updates are downloaded by ClamAV's freshclam over HTTPS. No file data is uploaded."),
        PermissionRequirement(id: "account", feature: "Account (optional)", symbol: "person.crop.circle",
                              needs: "Nothing on your Mac; a network connection only while signing in with Apple or Google",
                              why: "To personalise Halcyon with your name, photo and colour theme.",
                              inspects: "Only the name, email and photo you or your Apple/Google account share.",
                              access: "Stored in Halcyon's own folder; Sign Out deletes it.",
                              usage: "Never uploaded, never linked to your files or scans. Google access is revoked right after sign-in."),
        PermissionRequirement(id: "disk", feature: "Disk Analyzer", symbol: "chart.pie",
                              needs: "The folder you choose to analyse",
                              why: "To measure how much space each folder uses.",
                              inspects: "File names and sizes.",
                              access: "Read only. The Disk Analyzer never removes anything.",
                              usage: "Shown to you on this Mac only."),
    ]
}

enum PermissionProbe {
    /// Full Disk Access cannot be queried directly. Halcyon infers it by trying to list a folder
    /// macOS protects with FDA. The UI labels the result as "detected", not guaranteed.
    static func fullDiskAccessLikelyGranted(home: String) -> Bool {
        let probes = [PathUtilities.join(home, "Library", "Safari"),
                      PathUtilities.join(home, "Library", "Containers", "com.apple.stocks"),
                      "/Library/Application Support/com.apple.TCC"]
        for probe in probes where FileManager.default.fileExists(atPath: probe) {
            return (try? FileManager.default.contentsOfDirectory(atPath: probe)) != nil
        }
        return false
    }
}
