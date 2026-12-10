import Foundation

/// Where each supported browser keeps *cache* data. Only these locations are ever proposed.
/// Cookies, history, passwords, autofill, sessions, bookmarks and extensions are never included:
/// they live elsewhere in the profile, and `ProtectedPathPolicy.personalDataNames` blocks them
/// as defence in depth should a browser ever move them inside a cache folder.
public struct BrowserDefinition: Sendable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let bundleIdentifiers: [String]
    /// Folders (relative to home) that are entirely cache by contract.
    public let cacheRoots: [String]
    /// Chromium-style profile root (relative to home), whose profile folders contain cache sub-folders.
    public let profileRoot: String?
    /// Cache folder names inside each profile, or directly inside `profileRoot`.
    public let profileCacheFolders: [String]
    public let needsFullDiskAccess: Bool

    public init(id: String, name: String, bundleIdentifiers: [String], cacheRoots: [String], profileRoot: String? = nil,
                profileCacheFolders: [String] = [], needsFullDiskAccess: Bool = false) {
        self.id = id
        self.name = name
        self.bundleIdentifiers = bundleIdentifiers
        self.cacheRoots = cacheRoots
        self.profileRoot = profileRoot
        self.profileCacheFolders = profileCacheFolders
        self.needsFullDiskAccess = needsFullDiskAccess
    }
}

public enum BrowserCatalog {
    static let chromiumCacheFolders = ["GPUCache", "DawnCache", "DawnGraphiteCache", "DawnWebGPUCache", "GrShaderCache", "ShaderCache", "component_crx_cache"]

    public static let all: [BrowserDefinition] = [
        BrowserDefinition(id: "safari", name: "Safari", bundleIdentifiers: ["com.apple.Safari"],
                          cacheRoots: ["Library/Caches/com.apple.Safari", "Library/Containers/com.apple.Safari/Data/Library/Caches"],
                          needsFullDiskAccess: true),
        BrowserDefinition(id: "chrome", name: "Google Chrome", bundleIdentifiers: ["com.google.Chrome"],
                          cacheRoots: ["Library/Caches/Google/Chrome"],
                          profileRoot: "Library/Application Support/Google/Chrome", profileCacheFolders: chromiumCacheFolders),
        BrowserDefinition(id: "edge", name: "Microsoft Edge", bundleIdentifiers: ["com.microsoft.edgemac"],
                          cacheRoots: ["Library/Caches/Microsoft Edge"],
                          profileRoot: "Library/Application Support/Microsoft Edge", profileCacheFolders: chromiumCacheFolders),
        BrowserDefinition(id: "brave", name: "Brave", bundleIdentifiers: ["com.brave.Browser"],
                          cacheRoots: ["Library/Caches/BraveSoftware/Brave-Browser"],
                          profileRoot: "Library/Application Support/BraveSoftware/Brave-Browser", profileCacheFolders: chromiumCacheFolders),
        BrowserDefinition(id: "vivaldi", name: "Vivaldi", bundleIdentifiers: ["com.vivaldi.Vivaldi"],
                          cacheRoots: ["Library/Caches/Vivaldi"],
                          profileRoot: "Library/Application Support/Vivaldi", profileCacheFolders: chromiumCacheFolders),
        BrowserDefinition(id: "arc", name: "Arc", bundleIdentifiers: ["company.thebrowser.Browser"],
                          cacheRoots: ["Library/Caches/Arc", "Library/Caches/company.thebrowser.Browser"],
                          profileRoot: "Library/Application Support/Arc/User Data", profileCacheFolders: chromiumCacheFolders),
        BrowserDefinition(id: "opera", name: "Opera", bundleIdentifiers: ["com.operasoftware.Opera"],
                          cacheRoots: ["Library/Caches/com.operasoftware.Opera"]),
        BrowserDefinition(id: "firefox", name: "Mozilla Firefox", bundleIdentifiers: ["org.mozilla.firefox"],
                          cacheRoots: ["Library/Caches/Firefox", "Library/Caches/Mozilla"]),
    ]
}
