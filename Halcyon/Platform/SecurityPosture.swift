import Foundation
import HalcyonCore

/// Read-only security status of this Mac, gathered from Apple's own command-line tools
/// (no administrator rights needed). Any check that cannot be read is reported as "Unknown".
struct SecurityCheck: Identifiable, Sendable {
    enum Status: Sendable { case good, attention, unknown }
    let id: String
    let title: String
    let detail: String
    let status: Status
    let symbol: String
}

enum SecurityPosture {
    static func evaluate() async -> [SecurityCheck] {
        async let sip = check(id: "sip", title: "System Integrity Protection", symbol: "lock.shield",
                              executable: "/usr/bin/csrutil", arguments: ["status"],
                              good: { $0.localizedCaseInsensitiveContains("enabled") && !$0.localizedCaseInsensitiveContains("disabled") },
                              goodText: "Enabled — macOS system files are protected.",
                              badText: "SIP appears to be disabled. Apple recommends keeping it on.")
        async let gatekeeper = check(id: "gatekeeper", title: "Gatekeeper", symbol: "checkmark.shield",
                                     executable: "/usr/sbin/spctl", arguments: ["--status"],
                                     good: { $0.contains("assessments enabled") },
                                     goodText: "On — apps are checked before they open.",
                                     badText: "Gatekeeper assessments are disabled.")
        async let fileVault = check(id: "filevault", title: "FileVault Disk Encryption", symbol: "externaldrive.badge.checkmark",
                                    executable: "/usr/bin/fdesetup", arguments: ["status"],
                                    good: { $0.contains("FileVault is On") },
                                    goodText: "On — your disk is encrypted.",
                                    badText: "FileVault is off. You can turn it on in System Settings → Privacy & Security.")
        async let firewall = check(id: "firewall", title: "Firewall", symbol: "flame",
                                   executable: "/usr/libexec/ApplicationFirewall/socketfilterfw", arguments: ["--getglobalstate"],
                                   good: { $0.localizedCaseInsensitiveContains("enabled") },
                                   goodText: "On — unwanted incoming connections are blocked.",
                                   badText: "The firewall is off. You can enable it in System Settings → Network → Firewall.")
        var results = await [sip, gatekeeper, fileVault, firewall]
        results.append(xprotect())
        return results
    }

    private static func check(id: String, title: String, symbol: String, executable: String, arguments: [String],
                              good: @Sendable (String) -> Bool, goodText: String, badText: String) async -> SecurityCheck {
        guard FileManager.default.isExecutableFile(atPath: executable),
              let result = try? await ProcessRunner.output(executable: executable, arguments: arguments),
              result.status == 0 || !result.output.isEmpty else {
            return SecurityCheck(id: id, title: title, detail: "Could not be determined on this Mac.", status: .unknown, symbol: symbol)
        }
        let ok = good(result.output)
        return SecurityCheck(id: id, title: title, detail: ok ? goodText : badText, status: ok ? .good : .attention, symbol: symbol)
    }

    private static func xprotect() -> SecurityCheck {
        let paths = ["/Library/Apple/System/Library/CoreServices/XProtect.bundle/Contents/Info.plist",
                     "/System/Library/CoreServices/XProtect.bundle/Contents/Info.plist"]
        for path in paths {
            if let data = FileManager.default.contents(atPath: path),
               let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
               let version = plist["CFBundleShortVersionString"] as? String {
                return SecurityCheck(id: "xprotect", title: "XProtect (built-in malware protection)", detail: "Version \(version). Apple updates it automatically.",
                                     status: .good, symbol: "shield.checkered")
            }
        }
        return SecurityCheck(id: "xprotect", title: "XProtect (built-in malware protection)", detail: "Version could not be read.", status: .unknown, symbol: "shield.checkered")
    }
}
