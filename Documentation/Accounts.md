# Accounts and profiles

Accounts are **optional**. Every cleaning, scanning and security feature works without signing in.

A profile adds a display name, photo, short bio, personal greeting on the Dashboard, and keeps the colour theme the user picks.

## Where the data lives

| Data | Location | Sent anywhere? |
|---|---|---|
| Profile (name, email, provider, bio, preferences) | `~/Library/Application Support/Halcyon/Account/Profile.json` (folder mode 700) | No |
| Photo | `…/Account/Avatar.png` (square, 512 px) | No |
| Apple / Google tokens | Not stored | — |

Halcyon has **no server**. The profile is never linked to scan results, file names or cleanup history. **Sign Out** deletes the profile and photo from the Mac. The Account folder sits inside Halcyon's own data folder, which the cleanup policy always protects.

## Sign in with Apple

Uses Apple's `AuthenticationServices` (`SignInWithAppleButton`). Apple returns a stable user identifier and, on the first sign-in only, the name and email (which may be a private relay address). On each visit to the Account page Halcyon checks the credential state and signs out locally if the user revoked access in Apple Account settings.

**Requirements:** a paid Apple Developer Program membership. Sign in with Apple needs the restricted `com.apple.developer.applesignin` entitlement, and Apple only grants it to apps signed by a developer team with a provisioning profile. With the default ad-hoc signing the button is shown disabled, with an explanation.

To enable it:
1. In Xcode select the **Halcyon** target → **Signing & Capabilities**, choose your **Team**, and set a bundle identifier you own.
2. Click **+ Capability** → **Sign in with Apple**. Xcode adds the entitlement to `Config/Halcyon.entitlements` and registers the App ID.
3. Build and run. Halcyon detects the entitlement at runtime and enables the button.

> Don't add the entitlement by hand while the project is ad-hoc signed: macOS refuses to launch an app that claims a restricted entitlement without a matching provisioning profile.

## Continue with Google

Implemented without any Google SDK, using OAuth 2.0 for native apps (authorization code + PKCE, RFC 7636) in Apple's secure `ASWebAuthenticationSession` sheet (ephemeral, no shared cookies). Halcyon requests only `openid email profile`, reads the name, email, verification flag and photo, then **revokes the access token immediately**. No client secret is involved.

To enable it:
1. In the [Google Cloud console](https://console.cloud.google.com/apis/credentials) create a project and configure the **OAuth consent screen** (app name *Halcyon*, your support email, scopes `openid`, `email`, `profile`).
2. Create **OAuth client ID → iOS** (this client type also works for native macOS apps). Bundle ID: `app.halcyon.mac` (or your own).
3. Copy the client ID (it ends in `.apps.googleusercontent.com`) into `AuthConfiguration.googleClientID` in `Halcyon/Features/Account/AccountModels.swift`.
4. While the consent screen is in "Testing" status, add your Google account as a test user; publish it before release.

Halcyon builds the redirect URI from the client ID (`com.googleusercontent.apps.<id>:/oauth2redirect`), so nothing else needs to be registered.

## Continue with Email

Creates a profile from a name and email address. Proper email sign-in (a confirmation code or magic link) requires a server to send mail and check codes, and Halcyon has none. So the address is stored locally and clearly labelled **Not verified**. If you later want verified email accounts or a profile that follows you across Macs, add a backend such as Firebase Authentication, Supabase Auth or Sign in with Apple's server-to-server API. That is a product decision with privacy implications, because user data would then live on a server.

## Customisation

- Display name, short bio (160 characters), photo (any image, centre-cropped).
- "Greet me by name" on the Dashboard.
- Colour theme: Aurora, Sunset, Ocean, Orchid or Forest; also available in Settings → General.
- Light, Dark or follow macOS.
