# Security and malware scanning

## Engine choice and licensing

Halcyon uses **ClamAV** (Cisco Talos), the most widely used open-source antivirus engine with actively maintained signatures.

- **Licence:** ClamAV is GPL-2.0. Linking `libclamav` into Halcyon, or bundling ClamAV binaries in the app, would make the combined work subject to the GPL's redistribution terms.
- **Decision:** Halcyon does **not** link, bundle, modify or redistribute ClamAV. It runs the user's own installation (`clamscan`, `freshclam`) as a separate program and parses its documented text output. This "arm's-length" use keeps Halcyon's MIT licence independent. If a future version wants to ship ClamAV inside the app, that distribution must satisfy GPL-2.0 (source availability for the shipped ClamAV, licence text, etc.) and should be reviewed by a lawyer.
- **macOS compatibility:** ClamAV 1.x is available natively for Apple silicon and Intel via Homebrew (`/opt/homebrew/bin` or `/usr/local/bin`) and MacPorts (`/opt/local/bin`). A custom path can be set in Settings → Security.

## Setup

```sh
brew install clamav
```

Then press **Update Signatures** in Halcyon. Halcyon keeps its own signature folder at
`~/Library/Application Support/Halcyon/ClamAV/database` with a minimal `freshclam.conf` beside it, and runs
`freshclam --config-file=… --datadir=…` against that folder. ClamAV's system configuration is never edited and no
admin rights are needed. If you already maintain ClamAV's default database yourself, Halcyon uses it until its own
folder holds signatures.

## Signature updates

Updates are performed by ClamAV's own `freshclam`, which downloads signed databases from `database.clamav.net` over HTTPS and verifies their digital signatures itself. Halcyon never downloads or executes code; it only starts `freshclam` when you press **Update Signatures** and shows its result. No file data, names or metadata are uploaded.

## How a scan runs

`clamscan --recursive --stdout --no-summary --follow-dir-symlinks=0 --follow-file-symlinks=0 --cross-fs=no <paths…>`

- Arguments are passed as an array with no shell, and every path is absolute.
- Symbolic links are not followed; other file systems are not crossed (external drives are scanned only when chosen explicitly).
- Each `path: OK` / `path: <signature> FOUND` line is parsed as it arrives (paths may contain `": "`, so the status after the last separator is used), giving live progress, files inspected and detections.
- Exit status 2 with no files scanned is reported as an error (or "signatures unavailable"), never as a clean result.
- "No detections" is always worded as *no known threats found with signatures version N* — never "your Mac is safe".

Displayed per detection: signature name, file, full location, detection date, engine version, signature version/date, classification (malware, potentially unwanted, heuristic — needs review, test file) and recommended action.

## Quarantine

Detections are **never deleted automatically**. Quarantine is offered per detection and requires confirmation.

1. The file is re-read and hashed (SHA-256); a record (original path, permissions, size, date, signature, hash) is written **before** the move, so a crash can't lose the original location.
2. The file is moved to `~/Library/Application Support/Halcyon/Quarantine/<uuid>/payload` (folder mode 700) and its mode set to `0400` — readable by you, executable by no one.
3. **Restore** moves it back and restores its permissions. If something now exists at the original path, the file is restored alongside it as `name (restored).ext` — nothing is overwritten.
4. **Delete Permanently** is available per record only, after a separate destructive confirmation.

## Real-time protection

Not implemented. System-wide real-time monitoring requires Apple's Endpoint Security framework, a restricted entitlement Apple must grant, a system extension and user approval. Halcyon does not simulate it and is not a replacement for endpoint security software. macOS's XProtect continues to run.

## Other security properties of the app

- No administrator privileges, no helper tools, no launch agents, no persistent elevated privileges.
- Hardened Runtime enabled with no exceptions.
- External tools are launched only from fixed absolute paths (`/usr/bin/csrutil`, `/usr/sbin/spctl`, `/usr/bin/fdesetup`, `/usr/libexec/ApplicationFirewall/socketfilterfw`, and the located ClamAV binaries).
- Logs use OSLog with paths marked private; file contents are never logged.
