import Foundation
import AppKit
import AuthenticationServices
import CryptoKit

/// "Sign in with Google" using OAuth 2.0 for native apps (authorization code + PKCE),
/// shown in Apple's secure web authentication sheet. No Google SDK and no client secret.
///
/// Halcyon reads only the basic profile (name, email, photo), then revokes the token
/// immediately — it keeps no Google credentials.
@MainActor
final class GoogleSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    struct Profile {
        let subject: String
        let name: String?
        let email: String?
        let emailVerified: Bool
        let pictureURL: URL?
    }

    enum Failure: LocalizedError {
        case notConfigured
        case cancelled
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .notConfigured: "Google sign-in isn't set up in this copy of Halcyon yet."
            case .cancelled: "Sign-in was cancelled."
            case .failed(let detail): "Google sign-in failed: \(detail)"
            }
        }
    }

    private var session: ASWebAuthenticationSession?
    nonisolated(unsafe) private var anchor: NSWindow?

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        anchor!
    }

    func signIn(clientID: String) async throws -> Profile {
        guard AuthConfiguration.isGoogleConfigured else { throw Failure.notConfigured }
        anchor = NSApp.keyWindow ?? NSApp.windows.first(where: \.isVisible) ?? NSApp.windows.first
        guard anchor != nil else { throw Failure.failed("No window is available to show the sign-in sheet.") }

        let verifier = Self.randomURLSafeString(length: 64)
        let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        let state = Self.randomURLSafeString(length: 24)
        let scheme = "com.googleusercontent.apps." + clientID.replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
        let redirectURI = scheme + ":/oauth2redirect"

        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "openid email profile"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "prompt", value: "select_account"),
        ]
        guard let authURL = components.url else { throw Failure.failed("Invalid sign-in address.") }

        let callback = try await authorize(url: authURL, scheme: scheme)
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard items.first(where: { $0.name == "state" })?.value == state else { throw Failure.failed("The response could not be verified.") }
        if let error = items.first(where: { $0.name == "error" })?.value {
            throw error == "access_denied" ? Failure.cancelled : Failure.failed(error)
        }
        guard let code = items.first(where: { $0.name == "code" })?.value else { throw Failure.failed("No authorisation code was returned.") }

        let accessToken = try await exchange(code: code, verifier: verifier, clientID: clientID, redirectURI: redirectURI)
        defer { Task.detached { await Self.revoke(accessToken) } }
        return try await fetchProfile(accessToken: accessToken)
    }

    private func authorize(url: URL, scheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, any Error>) in
            let handler: (URL?, (any Error)?) -> Void = { url, error in
                if let url {
                    continuation.resume(returning: url)
                } else if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    continuation.resume(throwing: Failure.cancelled)
                } else {
                    continuation.resume(throwing: Failure.failed(error?.localizedDescription ?? "Unknown error."))
                }
            }
            let session: ASWebAuthenticationSession
            if #available(macOS 14.4, *) {
                session = ASWebAuthenticationSession(url: url, callback: .customScheme(scheme), completionHandler: handler)
            } else {
                session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme, completionHandler: handler)
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = true
            self.session = session
            if !session.start() {
                continuation.resume(throwing: Failure.failed("The sign-in window could not be opened."))
            }
        }
    }

    private func exchange(code: String, verifier: String, clientID: String, redirectURI: String) async throws -> String {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.formBody([
            "code": code, "client_id": clientID, "redirect_uri": redirectURI,
            "grant_type": "authorization_code", "code_verifier": verifier,
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = json["access_token"] as? String else {
            throw Failure.failed("Google did not return a token.")
        }
        return token
    }

    private func fetchProfile(accessToken: String) async throws -> Profile {
        var request = URLRequest(url: URL(string: "https://openidconnect.googleapis.com/v1/userinfo")!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let subject = json["sub"] as? String else {
            throw Failure.failed("Your Google profile could not be read.")
        }
        return Profile(subject: subject, name: json["name"] as? String, email: json["email"] as? String,
                       emailVerified: json["email_verified"] as? Bool ?? false,
                       pictureURL: (json["picture"] as? String).flatMap(URL.init(string:)))
    }

    private nonisolated static func revoke(_ token: String) async {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/revoke")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formBody(["token": token])
        _ = try? await URLSession.shared.data(for: request)
    }

    // MARK: Helpers

    nonisolated static func randomURLSafeString(length: Int) -> String {
        let characters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in characters[Int(generator.next() % UInt64(characters.count))] })
    }

    nonisolated static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    nonisolated static func formBody(_ fields: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return Data(fields.map { key, value in
            "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)"
        }.joined(separator: "&").utf8)
    }
}
