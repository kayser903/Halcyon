import Foundation

/// How the user signed in.
enum AuthProvider: String, Codable {
    case apple, google, email

    var title: String {
        switch self {
        case .apple: "Apple Account"
        case .google: "Google Account"
        case .email: "Email"
        }
    }

    var symbol: String {
        switch self {
        case .apple: "apple.logo"
        case .google: "g.circle.fill"
        case .email: "envelope.fill"
        }
    }
}

/// The user's profile. Stored only on this Mac (~/Library/Application Support/Halcyon/Account).
/// It is never linked to scan results and never uploaded anywhere.
struct UserProfile: Codable, Equatable {
    var id = UUID()
    var provider: AuthProvider
    /// Stable identifier from Apple ("user") or Google ("sub"). Nil for email profiles.
    var providerUserID: String?
    var displayName: String
    var email: String?
    /// True only when Apple or Google vouched for the address.
    var emailVerified: Bool
    var bio: String = ""
    var showGreeting = true
    var createdAt = Date()

    var firstName: String {
        displayName.split(separator: " ").first.map(String.init) ?? displayName
    }

    var initials: String {
        let parts = displayName.split(separator: " ").prefix(2)
        let letters = parts.compactMap(\.first).map(String.init).joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }
}

/// Settings for the optional Google sign-in.
///
/// To enable it, create an OAuth client of type "iOS" (it also works for macOS apps) in the
/// Google Cloud console with bundle ID `app.halcyon.mac`, then paste its client ID here, e.g.
/// "1234567890-abcdefg.apps.googleusercontent.com". See Documentation/Accounts.md.
enum AuthConfiguration {
    static let googleClientID = ""

    static var isGoogleConfigured: Bool { googleClientID.hasSuffix(".apps.googleusercontent.com") }
}
