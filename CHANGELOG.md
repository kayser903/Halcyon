# Changelog

All notable changes to Halcyon are listed here. Versions follow [Semantic Versioning](https://semver.org).

## 1.0.0 — 2026-12-10

First public release.

### Cleaning
- **Smart Scan** runs System Junk, Application Cache, Browser Cleanup and Leftover Files checks in one go.
- **System Junk, Application Cache, Large Files, Duplicate Finder, Browser Cleanup, Uninstaller and Leftover Files**, each with its own review screen.
- Every category needs its own confirmation. Everything you clean goes to the **Trash**, so you can put it back.
- Each item is checked again right before it moves, and protected system and personal locations are never touched.

### Security
- **Malware Scanner** using the open-source ClamAV engine (installed separately with Homebrew). Halcyon keeps its own signature folder, so **Update Signatures** works with no extra setup.
- Detections are never deleted automatically: you can review, quarantine and restore them.
- **Security Overview** of macOS protections.

### Management
- **Disk Analyzer**, **Startup Items**, **Activity Overview**, **Scan History** and a plain-language **Permissions** guide.

### Design
- Five soft colour themes, Light and Dark Mode, frosted-glass cards and a new app icon (Icon Composer format on macOS 26 and later).
- An animated introduction showing how Halcyon cleans your Mac. You can skip it, replay it from Settings or turn it off. It honours Reduce Motion.
- Optional local profile; every feature works without an account.

### Privacy
- No analytics, tracking or ads. Scans run entirely on your Mac.
