# Distribution

## Status of this repository

The project is configured to sign **ad-hoc** ("Sign to Run Locally") so it builds without an Apple Developer account. **It has not been signed with a Developer ID or notarized.** An ad-hoc build runs on the Mac that built it; other Macs will refuse to open it until it is signed and notarized.

## Making a DMG

```sh
zsh scripts/build-release.sh
```

This runs the HalcyonCore tests (`SKIP_TESTS=1` skips them), archives a universal Release build, and creates
`build/Halcyon-<version>.dmg` and `build/Halcyon-<version>.dmg.sha256`. The DMG opens as a styled window
(`Packaging/dmg-background.png` and `@2x`) with Halcyon on the left and an Applications shortcut on the right.
The first run asks to let Terminal control Finder; that permission is only used to arrange the window. If you
refuse, the DMG still works and opens as a plain window.

Without a Developer ID the DMG is **ad-hoc signed and not notarized**. People can still install it, but must approve
the first launch in System Settings › Privacy & Security (the README's Install section explains this).

## Publishing on GitHub

**By hand:** build the DMG, then create a release and attach both files:

```sh
gh release create v1.0.0 build/Halcyon-1.0.0.dmg build/Halcyon-1.0.0.dmg.sha256 \
  --title "Halcyon 1.0.0" --generate-notes
```

(or use the GitHub website: Releases › Draft a new release, and drag the two files in).

**Automatically:** `.github/workflows/release.yml` builds the DMG on a GitHub macOS runner whenever you push a
version tag (`git tag v1.0.0 && git push origin v1.0.0`) and attaches it to a new release. With the signing secrets
listed at the top of that file, the workflow signs with your Developer ID and notarizes; without them it publishes
an ad-hoc DMG. The workflow uses the `macos-26` runner so Xcode 26 is available for the Icon Composer icon. Raise
`MARKETING_VERSION` in the target's build settings before tagging so the file name and the About page match the tag.

## Recommended: direct distribution (Developer ID + notarization)

A cleaner must read other apps' caches (`~/Library/Caches/<other app>`), support folders and containers. The Mac App Store requires App Sandbox, which forbids exactly that. Halcyon is therefore designed for direct distribution with:

- **Hardened Runtime** on, with no exceptions (`ENABLE_HARDENED_RUNTIME = YES`).
- **App Sandbox off** (`Config/Halcyon.entitlements`). Least privilege comes from macOS privacy consent (TCC), the read-only scanners, the `ProtectedPathPolicy` and Trash-only cleanup.
- No other entitlements, no helper tools, no launch agents, no admin rights.

### Steps

1. Join the Apple Developer Program and create a **Developer ID Application** certificate in Xcode → Settings → Accounts.
2. Set your team: target **Halcyon** → Signing & Capabilities → Team. Change `PRODUCT_BUNDLE_IDENTIFIER` (`app.halcyon.mac`) to an identifier you own.
3. Store notarization credentials once:
   `xcrun notarytool store-credentials halcyon-notary --apple-id you@example.com --team-id TEAMID`
4. Build, sign, notarize and staple:
   ```sh
   DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" TEAM_ID=TEAMID NOTARY_PROFILE=halcyon-notary zsh scripts/build-release.sh
   ```
   This runs the core tests, archives a universal binary (`arm64 x86_64`), creates `build/Halcyon-<version>.dmg`, signs it, submits it to Apple's notary service, staples the ticket and verifies it with `spctl`. A notarized DMG opens on any Mac without the Open Anyway step. The Apple Developer Program costs 99 USD a year (fee waivers exist for some non-profits and education institutions).

Without `DEVELOPER_ID`, the script produces an ad-hoc `.app` and `.dmg` for local use.

### Manual alternative in Xcode

Product → Archive → Distribute App → **Direct Distribution** (Developer ID, upload for notarization) → Export. Then create a DMG with `hdiutil create -volname Halcyon -srcfolder Halcyon.app -format UDZO Halcyon.dmg`.

## Mac App Store comparison

| | Direct (Developer ID) | Mac App Store |
|---|---|---|
| App Sandbox | Not required | Required |
| Read other apps' caches / support files | Yes (subject to TCC) | No |
| Uninstaller & leftovers | Full | Only files the user picks via open panels |
| Browser caches | Yes | Only via user-selected folders |
| Running ClamAV from Homebrew | Yes | No (sandbox blocks executing external binaries) |
| Automatic updates | Add Sparkle or similar (not included) | Via the App Store |
| Review constraints on "cleaner" claims | None beyond notarization | Strict |

A sandboxed edition would be possible for Large Files, Duplicates and Disk Analyzer only, using security-scoped bookmarks for user-selected folders. It is not part of this release.

## Versioning

`MARKETING_VERSION` (1.0.0) and `CURRENT_PROJECT_VERSION` (1) are set in the target's build settings.
