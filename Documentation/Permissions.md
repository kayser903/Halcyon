# Permission setup guide

Halcyon works with whatever access you give it. Without any extra permission, System Junk, Application Cache, most of Browser Cleanup, the Uninstaller, Leftovers, Startup Items and the Dashboard all work.

| Feature | Needs | Why | Read / write |
|---|---|---|---|
| System Junk, App Cache | Your Library folder — no prompt | Caches and logs live there | Read to scan; Trash only after confirmation |
| Large Files, Duplicates | Folders you choose; macOS asks once for Desktop, Documents, Downloads | Personal folders are protected by macOS privacy controls | Read (Duplicates also reads contents to hash them); Trash only selected files |
| Browser Cleanup | Nothing for Chrome/Edge/Brave/Firefox…; **Full Disk Access** for Safari's cache | Safari data is protected | Read; Trash only cache folders after confirmation |
| Uninstaller, Leftovers | Applications and Library; macOS may ask for **App Management** when moving apps, or show "access data from other apps" when measuring containers | To list apps and find support files | Read; Trash only after confirmation |
| Malware Scanner | Folders you choose; installed ClamAV | ClamAV reads file contents | Read; quarantine only after confirmation |
| Disk Analyzer | The folder you choose | To measure sizes | Read only |

## Granting or revoking access

- **Full Disk Access:** System Settings → Privacy & Security → Full Disk Access → turn **Halcyon** on or off (use **+** if it isn't listed). Quit and reopen Halcyon afterwards.
- **Files and Folders:** System Settings → Privacy & Security → Files and Folders → Halcyon.
- **App Management** (moving apps to the Trash): System Settings → Privacy & Security → App Management.

Halcyon's Permissions page has buttons that open each of these panels. It detects Full Disk Access with a harmless test read and labels the result as *detected*, because macOS offers no API to query it.

## What Halcyon never does

It never bypasses App Sandbox, System Integrity Protection, Transparency Consent and Control (TCC) or POSIX permissions; never asks for an administrator password; and never shows repeated permission prompts — folders are only touched when you start a scan that includes them.
