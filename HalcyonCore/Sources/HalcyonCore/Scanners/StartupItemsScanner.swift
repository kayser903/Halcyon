import Foundation

public struct StartupItem: Identifiable, Sendable, Hashable {
    public enum Scope: String, Sendable { case userAgent = "User agent", systemAgent = "System agent", systemDaemon = "System daemon" }

    public var id: String { plistPath }
    public let label: String
    public let plistPath: String
    public let scope: Scope
    public let program: String?
    /// The .app bundle containing the program, when there is one.
    public let associatedAppPath: String?
    public let runAtLoad: Bool
    public let keepAlive: Bool
    public let disabledInPlist: Bool
}

/// Reads launchd property lists. Read-only: Halcyon never removes or disables startup items;
/// it links to System Settings → General → Login Items & Extensions instead.
public struct StartupItemsScanner: Sendable {
    public let locations: SystemLocations

    public init(locations: SystemLocations) { self.locations = locations }

    public func scan() -> [StartupItem] {
        let folders: [(String, StartupItem.Scope)] = [
            (PathUtilities.join(locations.home, "Library", "LaunchAgents"), .userAgent),
            ("/Library/LaunchAgents", .systemAgent),
            ("/Library/LaunchDaemons", .systemDaemon),
        ]
        var items: [StartupItem] = []
        for (folder, scope) in folders {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { continue }
            for name in names where name.hasSuffix(".plist") {
                let path = PathUtilities.join(folder, name)
                guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                      let plist = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] else { continue }
                let label = plist["Label"] as? String ?? String(name.dropLast(6))
                let program = (plist["Program"] as? String) ?? (plist["ProgramArguments"] as? [String])?.first
                let keepAlive: Bool
                if let flag = plist["KeepAlive"] as? Bool { keepAlive = flag } else { keepAlive = plist["KeepAlive"] is [String: Any] }
                items.append(StartupItem(label: label, plistPath: path, scope: scope, program: program,
                                         associatedAppPath: program.flatMap(Self.enclosingApp),
                                         runAtLoad: plist["RunAtLoad"] as? Bool ?? false, keepAlive: keepAlive,
                                         disabledInPlist: plist["Disabled"] as? Bool ?? false))
            }
        }
        return items.sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
    }

    static func enclosingApp(of program: String) -> String? {
        guard let range = program.range(of: ".app/") else { return nil }
        return String(program[..<range.lowerBound]) + ".app"
    }
}
