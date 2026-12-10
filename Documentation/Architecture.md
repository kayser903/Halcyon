# Architecture

## Layers

```
┌──────────────────────────── Halcyon (app target, SwiftUI) ─────────────────────────────┐
│ Features/*View          Presentation. No file-system logic.                            │
│ Features/*Model         @MainActor @Observable view models (ModuleModel, SmartScanModel, │
│                         UninstallerModel, MalwareModel, DiskAnalyzerModel)              │
│ App/AppState            Composition root: builds scanners with the current settings,    │
│                         policy and running-app snapshot; owns stores; records history.  │
│ Platform/*              macOS-only adapters (NSWorkspace, IOKit, Security, SMAppService) │
│ DesignSystem/*          Theme + reusable components                                     │
└────────────────────────────────────────┬────────────────────────────────────────────────┘
                                         │ depends on
┌──────────────────────────── HalcyonCore (Swift package, no UI) ────────────────────────┐
│ Scanners  →  ScanItem / ScanGroup / ModuleScanResult  →  CleanupService  →  TrashProvider │
│     │                       ▲                               │                           │
│     └──── FileWalker / FileInfo (lstat, never follows links) ┘                           │
│ ProtectedPathPolicy  ← consulted by every scanner AND again by CleanupService            │
│ JunkRules / BrowserCatalog  (explicit allowlists)                                        │
│ MalwareEngine ← ClamAVEngine (external process)   QuarantineStore (actor)   HistoryStore │
└──────────────────────────────────────────────────────────────────────────────────────────┘
```

The core has no SwiftUI/AppKit imports, so every safety property can be unit-tested against
temporary directories.

## Pattern: one state machine for every module

`ModuleModel` implements **Scan → Analyze → Review → Select → Clean → Confirm → Execute → Complete**:

1. `scan()` builds the operation on the main actor (snapshotting settings, policy, running apps), runs it off the main actor, streams throttled progress (≤10 updates/s) and supports cancellation.
2. `apply(_:)` stores the immutable `ModuleScanResult` and sets the initial selection from `suggestedSelection` (only `.safe`, high-confidence, selectable items can ever be suggested — enforced in `ScanItem.init`). Large Files, Duplicates and Leftovers start with nothing selected.
3. Selection changes only through explicit user actions (`toggle`, group toggle, select/deselect all, "Keep Only This").
4. `makePlan()` turns the current selection into a `CleanupPlan` (for duplicates it also records the copies being kept and blocks the plan if a set has no survivor).
5. The confirmation sheet shows the plan. Only its button calls `perform(_:)`, which creates a `CleanupConfirmation` (category + exact item IDs) and a `CleanupRequest`.
6. `CleanupService.execute` rejects requests whose confirmation doesn't match exactly, or which mix categories, then revalidates and trashes each item, reporting every outcome.

Smart Scan reuses the same module models sequentially; its "Clean Selected" builds one plan **per explicitly included category** and executes them as separate requests.

## Concurrency

- View models are `@MainActor`. Scanners are `Sendable` value types whose `async` methods run on the cooperative pool; directory walks check `Task.checkCancellation()` every 256 entries.
- `QuarantineStore` and `HistoryStore` are actors.
- `ProcessRunner` runs external tools without a shell on a background queue, streaming lines and terminating the process on task cancellation.
- Strict concurrency checking is set to *complete* (Swift 5 language mode), so diagnostics can be resolved before switching to Swift 6 mode.

## Data model

`ScanItem` records: id, canonical path, kind, logical and allocated size, file count, modified/created dates, category, group, related app, reason, safety level, ownership confidence, protection context, notes, selectability, suggestion, duplicate key — and a snapshot (device + inode, node type, size, mtime) used for revalidation.

## Persistence

- Settings: `UserDefaults` (`AppSettings`). No setting can disable confirmation.
- History: `~/Library/Application Support/Halcyon/History.json` with aggregate numbers only.
- Quarantine: `~/Library/Application Support/Halcyon/Quarantine/<uuid>/{record.json,payload}`.

## Deployment target

macOS 14.0 — needed for the Observation framework (`@Observable`), modern SwiftUI APIs and `SMAppService`. Release builds are universal (`arm64 x86_64`).
