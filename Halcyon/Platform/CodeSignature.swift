import Foundation
import Security

/// Reads who signed an app bundle — used to show "Developer" in the Uninstaller and Startup Items.
enum CodeSignature {
    struct Details: Sendable {
        let developer: String?
        let teamIdentifier: String?
        let isApple: Bool
    }

    static func details(forBundleAt path: String) -> Details? {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &staticCode) == errSecSuccess,
              let code = staticCode else { return nil }
        var infoRef: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: UInt32(kSecCSSigningInformation)), &infoRef) == errSecSuccess,
              let info = infoRef as? [String: Any] else { return nil }
        let team = info[kSecCodeInfoTeamIdentifier as String] as? String
        var developer: String?
        if let certificates = info[kSecCodeInfoCertificates as String] as? [SecCertificate], let leaf = certificates.first {
            var name: CFString?
            if SecCertificateCopyCommonName(leaf, &name) == errSecSuccess, let name = name as String? {
                developer = cleanName(name)
            }
        }
        let identifier = info[kSecCodeInfoIdentifier as String] as? String
        let isApple = developer == "Apple" || (team == nil && (identifier?.hasPrefix("com.apple.") ?? false))
        return Details(developer: developer, teamIdentifier: team, isApple: isApple)
    }

    /// "Developer ID Application: Example Ltd (ABCDE12345)" → "Example Ltd".
    static func cleanName(_ commonName: String) -> String {
        var name = commonName
        for prefix in ["Developer ID Application: ", "Apple Mac OS Application Signing", "Apple Development: ", "Mac Developer: "] where name.hasPrefix(prefix) {
            name = String(name.dropFirst(prefix.count))
        }
        if commonName.hasPrefix("Software Signing") || commonName.hasPrefix("Apple Mac OS Application Signing") { return "Apple" }
        if let open = name.range(of: " (", options: .backwards), name.hasSuffix(")") {
            name = String(name[..<open.lowerBound])
        }
        return name.isEmpty ? commonName : name
    }
}
