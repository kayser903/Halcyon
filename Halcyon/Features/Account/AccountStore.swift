import SwiftUI
import AppKit
import AuthenticationServices
import Security
import UniformTypeIdentifiers

/// Optional user account. Everything works without signing in.
///
/// Privacy: the profile (name, email, photo, preferences) is stored only on this Mac in
/// ~/Library/Application Support/Halcyon/Account. Halcyon has no server. During sign-in the app talks
/// only to Apple or Google, and it never links the profile to scan results or file information.
@MainActor
@Observable
final class AccountStore {
    private(set) var profile: UserProfile?
    private(set) var avatar: NSImage?
    var isWorking = false
    var message: (kind: InfoBanner.Kind, text: String)?

    @ObservationIgnored let directory: URL
    @ObservationIgnored private let google = GoogleSignIn()

    init(directory: URL) {
        self.directory = directory
        load()
    }

    var isSignedIn: Bool { profile != nil }
    private var profileURL: URL { directory.appendingPathComponent("Profile.json") }
    private var avatarURL: URL { directory.appendingPathComponent("Avatar.png") }

    // MARK: Availability

    /// Sign in with Apple needs the `com.apple.developer.applesignin` entitlement, which Apple only
    /// grants to apps signed by a paid Apple Developer team.
    static var isAppleSignInAvailable: Bool {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        return SecTaskCopyValueForEntitlement(task, "com.apple.developer.applesignin" as CFString, nil) != nil
    }

    static var isGoogleSignInAvailable: Bool { AuthConfiguration.isGoogleConfigured }

    // MARK: Persistence

    private func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: profileURL), let stored = try? decoder.decode(UserProfile.self, from: data) {
            profile = stored
            avatar = NSImage(contentsOf: avatarURL)
        }
    }

    private func save() {
        guard let profile else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: NSNumber(value: Int16(0o700))])
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(profile).write(to: profileURL, options: .atomic)
        } catch {
            message = (.error, "Your profile could not be saved: \(error.localizedDescription)")
        }
    }

    /// Edits the profile and saves it.
    func update(_ change: (inout UserProfile) -> Void) {
        guard var edited = profile else { return }
        change(&edited)
        profile = edited
        save()
    }

    // MARK: Avatar

    func chooseAvatar() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a photo for your profile."
        guard panel.runModal() == .OK, let url = panel.url, let image = NSImage(contentsOf: url) else { return }
        setAvatar(image)
    }

    func setAvatar(_ image: NSImage) {
        guard let data = Self.squarePNG(from: image, side: 512) else {
            message = (.error, "That image could not be used.")
            return
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: avatarURL, options: .atomic)
            avatar = NSImage(data: data)
        } catch {
            message = (.error, "The photo could not be saved: \(error.localizedDescription)")
        }
    }

    func removeAvatar() {
        try? FileManager.default.removeItem(at: avatarURL)
        avatar = nil
    }

    /// Centre-crops and scales an image to a square PNG.
    static func squarePNG(from image: NSImage, side: Int) -> Data? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let crop = min(cg.width, cg.height)
        let rect = CGRect(x: (cg.width - crop) / 2, y: (cg.height - crop) / 2, width: crop, height: crop)
        guard let square = cg.cropping(to: rect),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(square, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let output = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: output).representation(using: .png, properties: [:])
    }

    // MARK: Sign in

    func handleAppleSignIn(_ result: Result<ASAuthorization, any Error>) {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                message = (.error, "Apple returned an unexpected credential.")
                return
            }
            // Apple shares the name and email only the first time; keep what we already have otherwise.
            let formatter = PersonNameComponentsFormatter()
            let name = credential.fullName.map { formatter.string(from: $0) }.flatMap { $0.isEmpty ? nil : $0 }
            let existing = profile?.providerUserID == credential.user ? profile : nil
            profile = UserProfile(id: existing?.id ?? UUID(), provider: .apple, providerUserID: credential.user,
                                  displayName: name ?? existing?.displayName ?? "Halcyon User",
                                  email: credential.email ?? existing?.email, emailVerified: true,
                                  bio: existing?.bio ?? "", showGreeting: existing?.showGreeting ?? true,
                                  createdAt: existing?.createdAt ?? Date())
            save()
            message = (.success, "Signed in with your Apple Account.")
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code == .canceled { return }
            message = (.error, "Sign in with Apple failed: \(error.localizedDescription)")
        }
    }

    func signInWithGoogle() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let result = try await google.signIn(clientID: AuthConfiguration.googleClientID)
            let existing = profile?.providerUserID == result.subject ? profile : nil
            profile = UserProfile(id: existing?.id ?? UUID(), provider: .google, providerUserID: result.subject,
                                  displayName: existing?.displayName ?? result.name ?? "Halcyon User",
                                  email: result.email, emailVerified: result.emailVerified,
                                  bio: existing?.bio ?? "", showGreeting: existing?.showGreeting ?? true,
                                  createdAt: existing?.createdAt ?? Date())
            save()
            if avatar == nil, let url = result.pictureURL,
               let downloaded = try? await URLSession.shared.data(from: url), let image = NSImage(data: downloaded.0) {
                setAvatar(image)
            }
            message = (.success, "Signed in with your Google Account.")
        } catch GoogleSignIn.Failure.cancelled {
            return
        } catch {
            message = (.error, error.localizedDescription)
        }
    }

    /// Creates a profile from a name and email address. Halcyon has no server to send a
    /// verification email, so the address is marked as not verified.
    @discardableResult
    func continueWithEmail(name: String, email: String) -> Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmedName.isEmpty else {
            message = (.error, "Please enter your name.")
            return false
        }
        guard Self.isValidEmail(trimmedEmail) else {
            message = (.error, "Please enter a valid email address.")
            return false
        }
        profile = UserProfile(provider: .email, providerUserID: nil, displayName: trimmedName, email: trimmedEmail, emailVerified: false)
        save()
        message = (.success, "Welcome, \(profile?.firstName ?? trimmedName)!")
        return true
    }

    static func isValidEmail(_ email: String) -> Bool {
        email.range(of: #"^[A-Z0-9a-z._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$"#, options: .regularExpression) != nil
    }

    /// Removes the profile and photo from this Mac.
    func signOut() {
        try? FileManager.default.removeItem(at: profileURL)
        try? FileManager.default.removeItem(at: avatarURL)
        profile = nil
        avatar = nil
        message = (.info, "You’re signed out. Your profile was removed from this Mac.")
    }

    /// If the user stopped using Sign in with Apple for Halcyon, sign out locally too.
    func verifyAppleCredential() {
        guard let profile, profile.provider == .apple, let userID = profile.providerUserID, Self.isAppleSignInAvailable else { return }
        ASAuthorizationAppleIDProvider().getCredentialState(forUserID: userID) { state, _ in
            guard state == .revoked else { return }
            Task { @MainActor in self.signOut() }
        }
    }

    // MARK: Greeting

    var greeting: String? {
        guard let profile, profile.showGreeting else { return nil }
        let hour = Calendar.current.component(.hour, from: Date())
        let part = hour < 12 ? "Good morning" : hour < 18 ? "Good afternoon" : "Good evening"
        return "\(part), \(profile.firstName)."
    }
}
