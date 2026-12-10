# Known limitations

## About this delivery

- **Build status.** Builds with no errors or warnings in Xcode 27.2 on macOS 27.2.1 (Apple silicon) and runs; Smart Scan, Dashboard and Startup Items were checked on a real Mac. Run the automated tests yourself with `swift test --package-path HalcyonCore` and ⌘U in Xcode.
- **Not signed or notarized.** See Distribution.md.

## macOS restrictions (by design)

- **Full Disk Access cannot be queried.** Halcyon infers it from a test read and labels the result "detected".
- **Safari data** is visible only with Full Disk Access.
- **Other apps' containers** (`~/Library/Containers`) are protected on macOS 14+. Measuring an orphaned container may trigger macOS's "access data from other apps" prompt; uninstalling may require **App Management** permission.
- **Apps owned by root** (installed by some `.pkg` installers) may fail to move to the Trash without an administrator; Halcyon reports this and suggests using Finder. It never asks for admin rights.
- **APFS snapshots, purgeable space and system-managed storage** can't be measured by directory scanning. The dashboard shows macOS's own volume figures and a purgeable estimate (difference between "available" and "available for important usage"), clearly labelled. Halcyon never deletes snapshots.
- **APFS clones:** duplicate files that are clones share blocks, so reclaimable space can be lower than reported.
- **Space is freed only when the Trash is emptied.** Halcyon never empties it.
- **Available system updates** have no supported public API; Halcyon links to Software Update.
- **Startup items:** status is read from launchd property lists. macOS's Background Task Management can override it; management happens in System Settings → Login Items & Extensions. Login items registered via `SMAppService` by other apps are not enumerable through a public API.
- **Code-signature developer names** come from the leaf certificate; unsigned apps show "Unknown".
- **Real-time malware protection** is not provided (requires a restricted Endpoint Security entitlement).
- **Malware scanning requires ClamAV**, installed separately. `clamscan` loads its database for every scan, so even small scans take 10–30 s to start; a future version could use `clamd`.
- **Browser cookies/history cleanup** is intentionally not offered in this version.
- **Accounts:** Sign in with Apple needs a paid Apple Developer team; Google sign-in needs your own Google OAuth client ID; email profiles can't be verified because Halcyon has no server. Profiles don't sync between Macs. See Accounts.md.
- **Mac App Store**: the full feature set is incompatible with App Sandbox (see Distribution.md).

## Ideas for later versions

- Swift 6 language mode once all strict-concurrency warnings are resolved.
- `clamd`-based faster scanning; scheduled scans (via `SMAppService` login item, opt-in).
- Sparkle-based updates for direct distribution.
- Localisation (string catalog is enabled; English only today).
- Opt-in, separately-consented cleanup of browser history/cookies.
- **App icon on macOS 26 and later.** The icon ships in two forms: `Resources/AppIcon.icon` (Icon Composer layers: background, display, wave and sparkles), which macOS 26+ uses so the system draws it in its own shape with Liquid Glass, and the classic `AppIcon.appiconset` for older macOS. If the Dock, Finder or Launchpad still shows an older icon after rebuilding, macOS is showing a cached copy: quit Halcyon, use Product › Clean Build Folder in Xcode, run again, then run `killall Dock` in Terminal (a restart also clears it). The layers can be refined in Apple's Icon Composer app.
