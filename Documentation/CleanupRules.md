# Cleanup rules

Halcyon finds junk only through the explicit rules below (`HalcyonCore/Rules`). Nothing is
considered disposable just because a folder is called "Cache" or "Temp". Every rule is evaluated
again by `ProtectedPathPolicy` at scan time **and** immediately before cleaning.

## Allowlist — System Junk and Application Cache (`JunkRuleCatalog`)

| Rule | Location | What qualifies | Safety | Pre-selected |
|---|---|---|---|---|
| Application Cache | `~/Library/Caches/<child>` | Each child folder. Children starting `com.apple.`, Apple-managed names (CloudKit, GeoServices, FamilyCircle…) and browser caches are excluded. | Safe if the name is a bundle id; *Review* if the owner can't be identified or the app is running | Safe ones only |
| User Logs | `~/Library/Logs/**` | Regular files you own, not modified for 7+ days (DiagnosticReports excluded here) | Safe | Yes |
| Crash & Diagnostic Reports | `~/Library/Logs/DiagnosticReports/**` | `.ips .crash .diag .spin .hang .panic .*_resource` older than 3 days | Safe | Yes |
| Old Temporary Files | `$TMPDIR/**` | Files you own not modified for 7+ days | Review | No |
| Xcode Build Products | `~/Library/Developer/Xcode/DerivedData/<child>` | Each project folder | Review | No |
| Xcode Device Support | `~/Library/Developer/Xcode/iOS DeviceSupport/<child>` | Each OS version | Review | No |
| Simulator Caches | `~/Library/Developer/CoreSimulator/Caches/<child>` | Each child | Safe | Yes |
| npm cache | `~/.npm/_cacache` | Whole folder | Review | No |
| Gradle cache | `~/.gradle/caches` | Whole folder | Review | No |

Deliberately **not** included: Xcode Archives (needed to symbolicate crashes), language files inside apps (breaks code signatures), system caches in `/Library` or `/System` (need admin and are managed by macOS), QuickLook and other `/var/folders/*/C` caches, APFS snapshots, Mail downloads and anything in app containers.

## Allowlist — Browser cache (`BrowserCatalog`)

| Browser | Cache locations |
|---|---|
| Safari | `~/Library/Caches/com.apple.Safari`, `~/Library/Containers/com.apple.Safari/Data/Library/Caches` (needs Full Disk Access) |
| Chrome, Edge, Brave, Vivaldi, Arc | `~/Library/Caches/<vendor>/…` and, per profile, `GPUCache`, `Code Cache`, `DawnCache`, `GrShaderCache`, `ShaderCache`, `component_crx_cache` |
| Firefox | `~/Library/Caches/Firefox`, `~/Library/Caches/Mozilla` |
| Opera | `~/Library/Caches/com.operasoftware.Opera` |

Only installed browsers are shown. Any cache folder that unexpectedly contains a personal-data name (Cookies, History, Login Data, Web Data, Bookmarks, Local Storage, IndexedDB, Sessions, Extensions, `places.sqlite`, `cookies.sqlite`, `logins.json`, `key4.db`, …) becomes unselectable. Clearing cookies, history or passwords is not offered in this version; if added, it must be a separate feature with its own consent.

## Uninstaller (`UninstallPlanner`)

Exact bundle-identifier matches (high confidence): `Application Support/<id>`, `Caches/<id>`, `Preferences/<id>.plist`, `Preferences/ByHost/<id>.*.plist`, `Saved Application State/<id>.savedState`, `Containers/<id>`, `Application Scripts/<id>`, `HTTPStorages/<id>[.binarycookies]`, `WebKit/<id>`, `Logs/<id>`, `Cookies/<id>.binarycookies`, `LaunchAgents/<id>*.plist`.
Flagged, never pre-selected: group containers ending in `.<id>` (may be shared), and folders matched by app name only (medium confidence). Identifiers belonging to another installed app are never proposed. Apple apps cannot be uninstalled.

## Leftovers (`LeftoverScanner`)

Reverse-DNS names in documented support folders that don't match an installed app, a helper/extension of one (prefix match in either direction), a running app, Apple, or anything LaunchServices knows. Containers, Preferences and LaunchAgents get medium confidence. Nothing is pre-selected.

## Denylist — `ProtectedPathPolicy`

Always blocked, in every context:

- Structural folders themselves: `/`, `/Applications`, `/Users`, `/Volumes`, `/Library`, your home, its standard folders (Desktop, Documents, Downloads, Movies, Music, Pictures, Library, Public, .Trash), and standard Library folders themselves.
- Operating system: `/System`, `/usr`, `/bin`, `/sbin`, `/etc`, `/private/etc`, `/private/var/db`, `/Library/Apple`, `/Library/Keychains`, `/Library/Security`, `/opt`, `/Applications/Utilities`.
- Halcyon's own data folder (managed by Quarantine/History only).
- Other users' home folders.
- Secrets: `~/.ssh`, `~/.gnupg`, `~/.aws`, `~/.kube`, `~/.docker`, `~/Library/Keychains`, 1Password data; extensions `keychain`, `keychain-db`, `kdbx`, `kdb`, `opvault`, `agilekeychain`, `1pif`, `1pux`, `pem`, `p12`, `pfx`, `key`, `ovpn`.
- Version control: anything inside `.git`, `.svn`, `.hg`.
- Media libraries and backups: anything inside `.photoslibrary`, `.musiclibrary`, `.tvlibrary`, `.imovielibrary`, `.aplibrary`, `.fcpbundle`, `.logicx`, `.backupbundle`; `Backups.backupdb`; iOS backups in `MobileSync/Backup`.
- Personal app data outside the uninstaller: Mail, Messages, Calendars, Safari, Accounts, Cookies, IdentityServices, Suggestions.
- Locations you exclude in Settings.

Additionally blocked for **automatic rules and browser cache**: your personal folders, cloud-synced storage (iCloud Drive, CloudStorage, Dropbox, OneDrive, Google Drive), virtual machines, app containers (except Safari's cache folder), Application Support (except browser GPU/shader/code caches) and any personal-data name.

For **files you choose** (Large Files, Duplicates): cloud-synced files, VMs and items inside `~/Library` are allowed with a visible warning.

For the **uninstaller and leftovers**: personal folders and cloud storage are blocked; containers and group containers carry warnings.

The policy is covered by `ProtectedPathPolicyTests`.
