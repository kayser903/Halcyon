**Halcyon 1.0.0** is the first public release of Halcyon, a free and private Mac cleaner that never removes anything you didn't choose.

### Highlights
- 🧹 **Smart Scan** plus dedicated tools for system junk, app caches, large files, duplicates, browser data, uninstalling apps and leftovers
- 🗑️ **Everything goes to the Trash.** Each category needs your OK, and items are checked again right before they move.
- 🛡️ **Malware scanning** with ClamAV (optional, `brew install clamav`). One click downloads the signatures, and detections are never deleted automatically.
- 📊 Disk Analyzer, Startup Items, Activity Overview and Scan History
- 🎨 Five soft colour themes, Light and Dark Mode, and an animated introduction
- 🔒 No analytics, tracking or ads. Everything stays on your Mac.

### Install
1. Download **Halcyon-1.0.0.dmg** below.
2. Open it and drag **Halcyon** onto **Applications**.
3. Open Halcyon. This build isn't notarized by Apple yet, so the first time macOS 15 or later says it can't verify the app: click **Done**, then go to **System Settings › Privacy & Security** and click **Open Anyway**. You only do this once.

**Requirements:** macOS 14 Sonoma or later; Apple silicon or Intel (universal app).

**Check your download:** `shasum -a 256 Halcyon-1.0.0.dmg` should print the value in `Halcyon-1.0.0.dmg.sha256`.

See [CHANGELOG.md](https://github.com/kayser903/Halcyon/blob/main/CHANGELOG.md) for the full list of features.
