# Testing

All destructive tests run inside a fresh temporary directory with a fake home folder (`TestSandbox`) and a sandboxed Trash (`SandboxTrash`). **No test ever touches real user files**, and UI tests replace the Trash with a provider that refuses every move.

```sh
swift test --package-path HalcyonCore                        # core tests
xcodebuild -project Halcyon.xcodeproj -scheme Halcyon test   # core tests + UI tests
```

## Coverage of the required scenarios

| Scenario | Test |
|---|---|
| Normal scanning | `ScannerTests.testSystemJunkRespectsAgeAndExtensions`, `testAppCacheExcludes…`, `testDiskAnalyzerTotalsMatch` |
| Empty directories | `testEmptyAndMissingDirectories` |
| Very large directories | `testScanCanBeCancelled` (600 files), `testInterruptedCleaning…` (20 targets); manual Instruments profiling recommended on real trees |
| Inaccessible directories / permission denied | `testInaccessibleDirectoryIsReportedNotFatal` |
| Symbolic links | `testWalkerNeverFollowsSymbolicLinks`, `testLargeFileScannerIgnoresSymlinkTargets`, `testSymlinkSwappedIntoPathIsSkipped` |
| Duplicate files | `testDuplicatesRequireASurvivingCopy`, `testHardLinksAreNotReportedAsDuplicates` |
| Identical names, different contents | `testIdenticalNamesWithDifferentContentAreNotDuplicates`, `testSameSizeSameEdgesDifferentMiddleIsNotDuplicate` |
| Files modified after scanning | `testFileModifiedAfterScanIsSkipped`, `testFileReplacedAfterScanIsSkipped` |
| Files deleted after scanning | `testFileDeletedAfterScanIsReportedNotCounted` |
| Browser currently running | `testBrowserScanOnlyIncludesInstalledBrowsersAndCacheFolders`, `testPreflightCanBlockRunningBrowser` |
| Scanner unavailable | `ClamAVParserTests.testUnavailableEngineIsReportedNotFaked` |
| Interrupted scanning | `testScanCanBeCancelled` |
| Interrupted cleaning | `testInterruptedCleaningStopsAndReportsRemainingAsSkipped` |
| Partial cleanup failure | `testPartialFailureIsReportedAndOthersContinue` |
| Successful Trash operation | `testSuccessfulTrashOperationMovesItemAndReportsBytes` |
| Quarantine and restore | `QuarantineTests` (round trip, never overwrite, refuse changed file) |
| Light / Dark Mode | `HalcyonUITests.testLightModeLaunches`, `testDarkModeLaunches` |
| Application relaunch | `HistoryStoreTests` (persistence across store instances); UI tests relaunch the app per test |
| Different macOS permissions | inaccessible-directory test; manual checklist below |
| **Unselected files cannot be cleaned** | `testUnselectedItemsAreNeverCleaned`, `testRequestIsRejectedWhenConfirmationDoesNotMatchSelection` |
| **A scan never changes the file system** | `testEveryScannerLeavesTheFileSystemUnchanged` |
| **Protected files are excluded** | `ProtectedPathPolicyTests` (system, secrets, libraries, repos, backups, other users, exclusions), `testPhotoLibraryIsShownButProtected`, `testDuplicatesInsideProtectedLocationsAreIgnored` |
| Category independence | `testCategoryPermissionsAreIndependent` |
| SHA-256 correctness | `HashingTests` (FIPS vectors; streaming vs. portable) |

## Manual checklist before a release

1. Fresh user account, no Full Disk Access: every page opens; Safari shows "Needs Full Disk Access"; nothing crashes.
2. Grant Full Disk Access, relaunch: Safari cache measured.
3. Run Smart Scan with all categories; Stop half way; run again.
4. Clean a few caches; check the Trash for the items and use **Put Back** on one.
5. Uninstall a test app (e.g. a small free app) and confirm its support files are in the Trash.
6. Install ClamAV, update signatures, download the harmless EICAR test file, scan Downloads, quarantine, restore, delete.
7. Unplug an external drive during a Large Files scan of it: the scan completes with an inaccessible-location notice.
8. VoiceOver: navigate the sidebar, select items, open and confirm the cleanup sheet using only the keyboard.
9. Reduce Motion on: no ring/page animations.
10. Profile a Smart Scan of a large home folder with Instruments (Time Profiler, Allocations).
