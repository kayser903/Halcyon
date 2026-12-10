<p align="center"><img src="Documentation/images/intro.png" width="420" alt="Halcyon: keep your Mac calm and clean"></p>

# Halcyon — a calm, careful Mac cleaner

<p>
  <a href="../../releases/latest"><img alt="Download" src="https://img.shields.io/github/v/release/kayser903/Halcyon?label=download&color=4F68D8"></a>
  <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-8CA6EE">
  <img alt="Apple silicon and Intel" src="https://img.shields.io/badge/Apple%20silicon%20%2B%20Intel-universal-86D9C9">
  <img alt="Swift and SwiftUI" src="https://img.shields.io/badge/Swift-SwiftUI-F4A6BE">
  <a href="LICENSE"><img alt="Licence" src="https://img.shields.io/github/license/kayser903/Halcyon?color=C2AEF0"></a>
</p>

Halcyon is a free, native macOS app that helps you understand your storage, find files you no longer need, check for malware and keep your Mac tidy — **without ever removing anything you didn't explicitly choose.**

It is free forever: no subscriptions, ads, analytics or artificial limits — and an account is entirely optional.

Designed and developed by **Md Kayser Ahmed Hridoy** · [LinkedIn](https://www.linkedin.com/in/kayser903/) · [kayserahmed903@gmail.com](mailto:kayserahmed903@gmail.com)

## Install

1. Open the [**Releases**](../../releases/latest) page and download **Halcyon-<version>.dmg**.
2. Open the DMG and drag **Halcyon** onto the **Applications** folder.
3. Open Halcyon from Applications or Launchpad.

**If macOS says it can't verify Halcyon.** Until a release is notarized by Apple, macOS 15 and later block the first launch with "Apple could not verify Halcyon is free of malware". This is macOS's standard message for any app not signed with a paid Apple Developer certificate; it doesn't mean anything was found. To open it:

1. Click **Done** in that message.
2. Open **System Settings › Privacy & Security** and scroll to the **Security** section.
3. Next to "Halcyon was blocked to protect your Mac", click **Open Anyway**, then confirm with your password or Touch ID.

You only need to do this once. On macOS 14, you can instead Control-click Halcyon in Applications and choose **Open**. Each release also includes a `.sha256` file so you can check the download: `shasum -a 256 Halcyon-<version>.dmg`.

**Optional: malware scanning.** Install ClamAV with [Homebrew](https://brew.sh) (`brew install clamav`), then press **Update Signatures** in Halcyon's Malware Scanner. No other setup is needed.

**Uninstall.** Drag Halcyon from Applications to the Trash. Its own data (history, quarantine, signatures, settings) is in `~/Library/Application Support/Halcyon` and `~/Library/Preferences/app.halcyon.mac.plist`; delete those too if you like.

## The safety promise

1. **Scanning only reads.** Every scanner is read-only, and a test proves it (`testEveryScannerLeavesTheFileSystemUnchanged`).
2. **You select every item.** Only regenerable caches and old logs are pre-ticked, and only after a scan. Large files, duplicates, leftovers, app data and anything marked *caution* are never pre-selected.
3. **You confirm every cleanup.** A confirmation lists exactly what will move. It cannot be turned off.
4. **Everything goes to the Trash.** Halcyon uses `FileManager.trashItem`, the same mechanism as Finder (so "Put Back" works). It never deletes permanently, never uses `rm`, `sudo` or shell commands for cleaning, and never empties the Trash.
5. **Every target is re-checked right before it moves.** Same category and selection, still allowed by the protected-path policy, still at the same canonical path (no symlink swapped in), same inode, same size and date. Anything that changed is skipped and reported.
6. **Categories are independent.** Permission to clean one category never covers another. Smart Scan scans; cleaning needs a separate, explicit "Include" per category and a confirmation.
7. **Honest numbers.** All figures come from the Mac. Estimates are labelled. Reports separate *identified*, *selected*, *moved to Trash* and *failed*.

## Features

| Area | What it does |
|---|---|
| **Dashboard** | Real Mac model, macOS version, processor, memory, battery, storage ring and purgeable estimate, scan status. |
| **Smart Scan** | Runs the chosen modules one after another, shows live progress and a per-category report. Never cleans by itself. |
| **System Junk** | Allowlisted rules: old user logs, old crash reports, old temp files, Xcode DerivedData / DeviceSupport, simulator caches, npm and Gradle caches. |
| **Application Cache** | `~/Library/Caches` per app, Apple and browser caches excluded, running apps flagged. |
| **Large Files** | Folders you choose, size threshold, list and grid views, filter by type, sort, search, Reveal in Finder. Photo libraries/VMs shown but protected or flagged. |
| **Duplicate Finder** | Size → edge hash → SHA-256 → byte-by-byte. Hard links aren't duplicates. You pick which copy to keep; cleaning is refused if every copy is selected. |
| **Browser Cleanup** | Cache folders of installed Safari, Chrome, Edge, Brave, Firefox, Vivaldi, Arc, Opera. Never cookies, history, passwords, autofill, sessions, bookmarks or extensions. Won't clean a running browser and never closes it. |
| **Uninstaller** | App bundle + support files matched by exact bundle identifier; name-only matches and shared group containers flagged; Apple apps can't be removed. |
| **Leftover Files** | Bundle-identifier folders that no installed app (or LaunchServices) owns, with confidence levels. Nothing pre-selected. |
| **Malware Scanner** | On-demand scans with your installed **ClamAV** (quick, Downloads, full, custom folder, external drive), signature updates, detections with reasons, **quarantine and restore**. If ClamAV isn't installed it says so — never fake results. |
| **Security Overview** | Read-only SIP, Gatekeeper, FileVault, firewall and XProtect status. |
| **Disk Analyzer** | Squarified treemap, type breakdown, drill-down, search, reveal. Read-only. |
| **Startup Items** | Launch agents and daemons with app, developer and status; links to Login Items settings. Never disables anything. |
| **Activity Overview** | Memory, load and thermal state — explicitly no fake "RAM cleaning". |
| **Account (optional)** | Sign in with Apple, Google or email; display name, photo, bio, personal greeting and colour theme. Stored only on this Mac — see [Accounts](Documentation/Accounts.md). |
| **Design** | Five soft colour themes (Aurora, Sunset, Ocean, Orchid, Forest), a gentle aurora backdrop, frosted-glass cards and refined typography; an animated launch screen (skippable, can be turned off); Light and Dark Mode; Reduce Motion respected. |
| **History, Permissions, Settings, About** | Local, path-free history; a plain-language permission guide; preferences; licences and privacy policy. |

## Requirements

- macOS 14 Sonoma or later (Apple silicon or Intel; Release builds are universal).
- Xcode 26 or later to build (folder-synchronised groups and the Icon Composer app icon).
- Optional: ClamAV for malware scanning (`brew install clamav`).

## Build and run

```sh
open Halcyon.xcodeproj          # then press ⌘R
```

From the command line:

```sh
swift test --package-path HalcyonCore                       # core unit + integration tests
xcodebuild -project Halcyon.xcodeproj -scheme Halcyon build # app
xcodebuild -project Halcyon.xcodeproj -scheme Halcyon test  # core tests + UI smoke tests
zsh scripts/build-release.sh                                # universal Release build + styled DMG in ./build
```

The project signs "to run locally" (ad-hoc) out of the box so it builds without an Apple Developer account. For distribution, see [Documentation/Distribution.md](Documentation/Distribution.md).

## Project layout

```
Halcyon.xcodeproj        Xcode project (app target, UI test target, shared scheme)
HalcyonCore/             Swift package: all scanning, cleanup, security and persistence logic (no UI)
  Sources/HalcyonCore/
    Models/              ScanItem, ScanGroup, ScanCategory, SafetyLevel, FileKind …
    FileSystem/          lstat-based FileInfo, read-only FileWalker, DirectorySizer, path utilities
    Policy/              ProtectedPathPolicy — the single, auditable allow/deny gate
    Rules/               JunkRules and BrowserCatalog — explicit allowlists
    Scanners/            Junk, Large files, Duplicates, Browser, App inventory, Uninstall planner,
                         Leftovers, Disk analyzer, Startup items
    Cleanup/             CleanupService (revalidate → Trash → report), TrashProvider
    Security/            MalwareEngine protocol, ClamAV engine + parser, QuarantineStore
    Persistence/         HistoryStore (aggregate numbers only)
    Utilities/           SHA-256 hashing, process runner (no shell), logging
  Tests/HalcyonCoreTests/  Unit and integration tests in throw-away sandboxes
Halcyon/                 SwiftUI app (MVVM)
  App/                   App entry, AppState (composition root), AppSettings
  DesignSystem/          Theme, colours, components (cards, gauges, buttons, progress, checkboxes)
  Features/              One folder per screen; Shared/ holds the scan→review→clean scaffold
  Platform/              macOS integrations: system info, NSWorkspace, code signatures, security posture
  Resources/             Asset catalog, Icon Composer app icon (AppIcon.icon), logo and photo
HalcyonUITests/          UI smoke tests (run with a Trash provider that refuses every move)
Config/                  Entitlements
Documentation/           Architecture, rules, security, permissions, distribution, testing, limitations
scripts/                 build-release.sh (Release build → styled, checksummed DMG)
Packaging/               DMG window background (1x and 2x)
.github/workflows/       release.yml: builds the DMG and publishes a GitHub Release on version tags
```

## Documentation

- [Architecture](Documentation/Architecture.md)
- [Cleanup rules (allowlists and denylists)](Documentation/CleanupRules.md)
- [Security and malware scanning](Documentation/Security.md)
- [Permission setup guide](Documentation/Permissions.md)
- [Testing](Documentation/Testing.md)
- [Distribution: signing, notarization, DMG, App Store](Documentation/Distribution.md)
- [Accounts and profiles](Documentation/Accounts.md)
- [Known limitations](Documentation/KnownLimitations.md)

## Privacy

Halcyon works entirely on your Mac. It does not upload files, directory listings, file names or metadata, has no analytics or advertising SDKs and needs no account. If you choose to sign in, it contacts only Apple or Google to confirm who you are; your profile stays on this Mac. Settings live in `UserDefaults`; history (totals only, never paths) lives in `~/Library/Application Support/Halcyon/History.json`. The only optional network use is ClamAV's own `freshclam` downloading signatures over HTTPS.

## Licence

MIT — © 2026 Md Kayser Ahmed Hridoy, see [LICENSE](LICENSE). ClamAV is a separate GPL-2.0 program that Halcyon can run but does not include.
