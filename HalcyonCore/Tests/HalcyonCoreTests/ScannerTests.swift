import XCTest
@testable import HalcyonCore

final class ScannerTests: XCTestCase {

    // MARK: Read-only guarantee

    func testEveryScannerLeavesTheFileSystemUnchanged() async throws {
        let box = try TestSandbox()
        try box.file("Library/Caches/com.example.alpha/a", bytes: 5000)
        try box.file("Library/Caches/Homebrew/b", bytes: 5000)
        try box.file("Library/Logs/App/old.log", bytes: 100, ageDays: 30)
        try box.file("Library/Logs/DiagnosticReports/App.ips", bytes: 100, ageDays: 30)
        try box.file("Library/Caches/Google/Chrome/Default/Cache/data_1", bytes: 1000)
        try box.file("Library/Application Support/com.gone.app/state.db", bytes: 1000)
        try box.file("Downloads/big.mov", bytes: 300_000)
        try box.file("Downloads/x/dup.bin", bytes: 20_000, content: 3)
        try box.file("Downloads/y/dup.bin", bytes: 20_000, content: 3)
        try box.file("old.tmp", bytes: 10, ageDays: 30, under: box.tmp)
        let before = try box.fingerprint()

        _ = try await JunkScanner(category: .systemJunk, locations: box.locations, policy: box.policy).scan()
        _ = try await JunkScanner(category: .appCache, locations: box.locations, policy: box.policy).scan()
        _ = try await LargeFileScanner(roots: [box.home + "/Downloads"], minimumSize: 100_000, policy: box.policy).scan()
        _ = try await DuplicateFinder(roots: [box.home], minimumSize: 1, policy: box.policy).scan()
        _ = try await BrowserScanner(locations: box.locations, policy: box.policy, runningBundleIDs: [], isInstalled: { _ in true }).scan()
        _ = try await LeftoverScanner(locations: box.locations, policy: box.policy, installedBundleIDs: []).scan()
        _ = try await DiskAnalyzer(root: box.home, leafThreshold: 1).analyze()

        let after = try box.fingerprint()
        XCTAssertEqual(before, after, "A scan must never modify, move or create files")
    }

    // MARK: Junk

    func testSystemJunkRespectsAgeAndExtensions() async throws {
        let box = try TestSandbox()
        try box.file("Library/Logs/App/old.log", bytes: 100, ageDays: 30)
        try box.file("Library/Logs/App/fresh.log", bytes: 100)
        try box.file("Library/Logs/DiagnosticReports/Old.ips", bytes: 100, ageDays: 10)
        try box.file("Library/Logs/DiagnosticReports/notes.txt", bytes: 100, ageDays: 10)
        let result = try await JunkScanner(category: .systemJunk, locations: box.locations, policy: box.policy).scan()
        let names = Set(result.allItems.map(\.name))
        XCTAssertEqual(names, ["old.log", "Old.ips"])
        XCTAssertTrue(result.allItems.allSatisfy { !$0.reason.isEmpty })
    }

    func testAppCacheExcludesAppleAndBrowserCachesAndFlagsUnidentified() async throws {
        let box = try TestSandbox()
        try box.file("Library/Caches/com.apple.Something/a", bytes: 100)
        try box.file("Library/Caches/Google/Chrome/x", bytes: 100)
        try box.file("Library/Caches/com.example.app/a", bytes: 100)
        try box.file("Library/Caches/pip/a", bytes: 100)
        let result = try await JunkScanner(category: .appCache, locations: box.locations, policy: box.policy,
                                           runningBundleIDs: []).scan()
        let byName = Dictionary(uniqueKeysWithValues: result.allItems.map { ($0.name, $0) })
        XCTAssertNil(byName["com.apple.Something"])
        XCTAssertNil(byName["Google"])
        XCTAssertEqual(byName["com.example.app"]?.safety, .safe)
        XCTAssertEqual(byName["com.example.app"]?.suggestedSelection, true)
        XCTAssertEqual(byName["pip"]?.safety, .review)
        XCTAssertEqual(byName["pip"]?.suggestedSelection, false)
    }

    func testRunningAppCacheIsNotPreselected() async throws {
        let box = try TestSandbox()
        try box.file("Library/Caches/com.example.running/a", bytes: 100)
        let result = try await JunkScanner(category: .appCache, locations: box.locations, policy: box.policy,
                                           runningBundleIDs: ["com.example.running"]).scan()
        XCTAssertEqual(result.allItems.first?.suggestedSelection, false)
        XCTAssertFalse(result.allItems.first?.notes.isEmpty ?? true)
    }

    func testEmptyAndMissingDirectories() async throws {
        let box = try TestSandbox()
        try box.folder("Library/Caches/com.example.empty")
        let result = try await JunkScanner(category: .appCache, locations: box.locations, policy: box.policy).scan()
        XCTAssertTrue(result.allItems.isEmpty)
        let none = try await LargeFileScanner(roots: [box.home + "/DoesNotExist"], minimumSize: 1, policy: box.policy).scan()
        XCTAssertTrue(none.allItems.isEmpty)
        XCTAssertFalse(none.warnings.isEmpty)
    }

    // MARK: Large files

    func testLargeFilesAreNeverPreselectedAndSortedBySize() async throws {
        let box = try TestSandbox()
        try box.file("Movies/a.mov", bytes: 300_000)
        try box.file("Movies/b.zip", bytes: 500_000)
        try box.file("Movies/small.txt", bytes: 10)
        let result = try await LargeFileScanner(roots: [box.home + "/Movies"], minimumSize: 100_000, policy: box.policy).scan()
        XCTAssertEqual(result.itemCount, 2)
        XCTAssertTrue(result.allItems.allSatisfy { !$0.suggestedSelection && $0.safety == .caution })
        XCTAssertEqual(result.groups.first?.items.first?.name, "b.zip")
    }

    func testPhotoLibraryIsShownButProtected() async throws {
        let box = try TestSandbox()
        try box.file("Pictures/Photos Library.photoslibrary/database/Photos.sqlite", bytes: 200_000)
        let result = try await LargeFileScanner(roots: [box.home + "/Pictures"], minimumSize: 100_000, policy: box.policy).scan()
        XCTAssertEqual(result.itemCount, 1)
        XCTAssertFalse(result.allItems[0].isSelectable)
        XCTAssertEqual(result.allItems[0].safety, .protected)
    }

    // MARK: Symlinks

    func testWalkerNeverFollowsSymbolicLinks() throws {
        let box = try TestSandbox()
        let outside = try box.file("outside/secret.bin", bytes: 400_000, under: box.root)
        try box.folder("Downloads")
        try FileManager.default.createSymbolicLink(atPath: box.home + "/Downloads/link", withDestinationPath: (outside as NSString).deletingLastPathComponent)
        var visited: [String] = []
        try FileWalker().walk(root: box.home + "/Downloads") { entry in
            visited.append(entry.name)
            return .descend
        }
        XCTAssertEqual(visited, ["link"])
    }

    func testLargeFileScannerIgnoresSymlinkTargets() async throws {
        let box = try TestSandbox()
        let outside = try box.file("outside/huge.bin", bytes: 400_000, under: box.root)
        try box.folder("Downloads")
        try FileManager.default.createSymbolicLink(atPath: box.home + "/Downloads/huge-link.bin", withDestinationPath: outside)
        let result = try await LargeFileScanner(roots: [box.home + "/Downloads"], minimumSize: 1, policy: box.policy).scan()
        XCTAssertTrue(result.allItems.isEmpty)
    }

    // MARK: Inaccessible directories

    func testInaccessibleDirectoryIsReportedNotFatal() async throws {
        let box = try TestSandbox()
        let locked = try box.folder("Downloads/locked")
        try box.file("Downloads/locked/inside.bin", bytes: 300_000)
        try box.file("Downloads/visible.bin", bytes: 300_000)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked) }
        if getuid() == 0 { throw XCTSkip("Permissions are not enforced for root") }
        let result = try await LargeFileScanner(roots: [box.home + "/Downloads"], minimumSize: 1, policy: box.policy).scan()
        XCTAssertEqual(result.allItems.map(\.name), ["visible.bin"])
        XCTAssertEqual(result.inaccessibleLocations.count, 1)
    }

    // MARK: Cancellation

    func testScanCanBeCancelled() async throws {
        let box = try TestSandbox()
        for i in 0..<600 { try box.file("Downloads/f\(i).bin", bytes: 10) }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await LargeFileScanner(roots: [box.home + "/Downloads"], minimumSize: 1, policy: box.policy).scan()
        }
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
    }

    // MARK: Duplicates

    func testIdenticalNamesWithDifferentContentAreNotDuplicates() async throws {
        let box = try TestSandbox()
        try box.file("Documents/a/notes.txt", bytes: 5000, content: 1)
        try box.file("Documents/b/notes.txt", bytes: 5000, content: 2)
        try box.file("Documents/c/other-name.txt", bytes: 5000, content: 1)
        let result = try await DuplicateFinder(roots: [box.home + "/Documents"], minimumSize: 1, policy: box.policy).scan()
        XCTAssertEqual(result.sets.count, 1)
        XCTAssertEqual(Set(result.sets[0].items.map(\.parentPath).map(PathUtilities.lastComponent)), ["a", "c"])
        XCTAssertTrue(result.sets[0].items.allSatisfy { !$0.suggestedSelection })
        XCTAssertEqual(result.totalReclaimable, 5000)
    }

    func testSameSizeSameEdgesDifferentMiddleIsNotDuplicate() async throws {
        let box = try TestSandbox()
        var data = Data(repeating: 9, count: 400_000)
        let documents = try box.folder("Documents")
        try data.write(to: URL(fileURLWithPath: documents + "/one.bin"))
        data[200_000] = 1
        try data.write(to: URL(fileURLWithPath: box.home + "/Documents/two.bin"))
        let result = try await DuplicateFinder(roots: [box.home + "/Documents"], minimumSize: 1, policy: box.policy).scan()
        XCTAssertTrue(result.sets.isEmpty)
    }

    func testHardLinksAreNotReportedAsDuplicates() async throws {
        let box = try TestSandbox()
        let original = try box.file("Documents/original.bin", bytes: 5000, content: 4)
        try FileManager.default.linkItem(atPath: original, toPath: box.home + "/Documents/hardlink.bin")
        let result = try await DuplicateFinder(roots: [box.home + "/Documents"], minimumSize: 1, policy: box.policy).scan()
        XCTAssertTrue(result.sets.isEmpty)
    }

    func testDuplicatesInsideProtectedLocationsAreIgnored() async throws {
        let box = try TestSandbox()
        try box.file("Pictures/Lib.photoslibrary/originals/a.jpg", bytes: 5000, content: 4)
        try box.file("Pictures/a.jpg", bytes: 5000, content: 4)
        try box.file("Pictures/proj/.git/objects/x", bytes: 5000, content: 4)
        let result = try await DuplicateFinder(roots: [box.home + "/Pictures"], minimumSize: 1, includeHiddenItems: true, policy: box.policy).scan()
        XCTAssertTrue(result.sets.isEmpty)
    }

    // MARK: Browser

    func testBrowserScanOnlyIncludesInstalledBrowsersAndCacheFolders() async throws {
        let box = try TestSandbox()
        try box.file("Library/Caches/Google/Chrome/Default/Cache/data_1", bytes: 1000)
        try box.file("Library/Application Support/Google/Chrome/Default/GPUCache/data_0", bytes: 1000)
        try box.file("Library/Application Support/Google/Chrome/Default/Cookies", bytes: 1000)
        try box.file("Library/Application Support/Google/Chrome/Default/History", bytes: 1000)
        try box.file("Library/Caches/Firefox/Profiles/x/cache2/entries/1", bytes: 1000)
        let scanner = BrowserScanner(locations: box.locations, policy: box.policy, runningBundleIDs: ["com.google.Chrome"],
                                     isInstalled: { $0 == "com.google.Chrome" })
        let result = try await scanner.scan()
        XCTAssertEqual(result.browsers.map(\.browser.id), ["chrome"])
        XCTAssertTrue(result.browsers[0].isRunning)
        let paths = result.module.allItems.map(\.path)
        XCTAssertEqual(paths.count, 2)
        XCTAssertFalse(paths.contains { $0.hasSuffix("Cookies") || $0.hasSuffix("History") })
        XCTAssertTrue(result.module.allItems.allSatisfy { !$0.suggestedSelection }, "Running browser caches must not be pre-selected")
    }

    func testBrowserCacheContainingPersonalDataIsNotSelectable() async throws {
        let box = try TestSandbox()
        try box.file("Library/Caches/Firefox/Profiles/x/cookies.sqlite", bytes: 1000)
        let scanner = BrowserScanner(locations: box.locations, policy: box.policy, runningBundleIDs: [], isInstalled: { _ in true })
        let item = try await scanner.scan().module.allItems.first
        XCTAssertEqual(item?.isSelectable, false)
    }

    // MARK: Uninstaller & leftovers

    func testUninstallPlanMatchesBundleIdentifierAndFlagsNameMatches() async throws {
        let box = try TestSandbox()
        let app = try makeApp(in: box, name: "Widget", bundleID: "com.example.widget")
        try box.file("Library/Application Support/com.example.widget/data", bytes: 100)
        try box.file("Library/Caches/com.example.widget/c", bytes: 100)
        try box.file("Library/Preferences/com.example.widget.plist", bytes: 100)
        try box.file("Library/Application Support/Widget/data", bytes: 100)
        try box.file("Library/Application Support/com.example.widgetpro/data", bytes: 100)
        let installed = try await AppInventory(searchRoots: [box.home + "/Applications"]).scan()
        XCTAssertEqual(installed.first?.bundleIdentifier, "com.example.widget")
        let plan = try UninstallPlanner(locations: box.locations, policy: box.policy, installedApps: installed).plan(for: installed[0])
        let all = plan.flatMap(\.items)
        XCTAssertTrue(all.contains { $0.path == app })
        XCTAssertTrue(all.contains { $0.path.hasSuffix("Caches/com.example.widget") && $0.confidence == .high })
        let nameMatch = all.first { $0.path.hasSuffix("Application Support/Widget") }
        XCTAssertEqual(nameMatch?.confidence, .medium)
        XCTAssertEqual(nameMatch?.suggestedSelection, false)
        XCTAssertFalse(all.contains { $0.path.contains("widgetpro") })
        // Application Support data is never pre-selected.
        XCTAssertEqual(all.first { $0.path.hasSuffix("Application Support/com.example.widget") }?.suggestedSelection, false)
    }

    func testAppleAppsCannotBeUninstalled() async throws {
        let box = try TestSandbox()
        try makeApp(in: box, name: "Notes", bundleID: "com.apple.Notes")
        let installed = try await AppInventory(searchRoots: [box.home + "/Applications"]).scan()
        XCTAssertFalse(installed[0].canUninstall)
        let plan = try UninstallPlanner(locations: box.locations, policy: box.policy, installedApps: installed).plan(for: installed[0])
        XCTAssertTrue(plan.isEmpty)
    }

    func testLeftoversIgnoreInstalledHelpersAndApple() async throws {
        let box = try TestSandbox()
        try box.file("Library/Application Support/com.gone.app/data", bytes: 100)
        try box.file("Library/Application Support/com.installed.app.helper/data", bytes: 100)
        try box.file("Library/Preferences/com.apple.finder.plist", bytes: 100)
        try box.file("Library/Preferences/com.gone.app.plist", bytes: 100)
        try box.file("Library/Application Support/Some Folder/data", bytes: 100)
        let result = try await LeftoverScanner(locations: box.locations, policy: box.policy,
                                               installedBundleIDs: ["com.installed.app"]).scan()
        XCTAssertEqual(Set(result.allItems.map(\.name)), ["com.gone.app", "com.gone.app.plist"])
        XCTAssertTrue(result.allItems.allSatisfy { !$0.suggestedSelection })
    }

    // MARK: Disk analyzer

    func testDiskAnalyzerTotalsMatch() async throws {
        let box = try TestSandbox()
        try box.file("Movies/a.mov", bytes: 1000)
        try box.file("Movies/sub/b.mp3", bytes: 2000)
        try box.file("Documents/c.pdf", bytes: 500)
        let analysis = try await DiskAnalyzer(root: box.home, leafThreshold: 1).analyze()
        XCTAssertEqual(analysis.root.size, 3500)
        XCTAssertEqual(analysis.byKind[.video], 1000)
        XCTAssertEqual(analysis.byKind[.audio], 2000)
        XCTAssertEqual(analysis.root.children.first?.name, "Movies")
    }

    // MARK: Helpers

    @discardableResult
    private func makeApp(in box: TestSandbox, name: String, bundleID: String) throws -> String {
        let plist: [String: Any] = ["CFBundleIdentifier": bundleID, "CFBundleName": name, "CFBundleShortVersionString": "1.2.3"]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        let path = try box.folder("Applications/\(name).app/Contents")
        try data.write(to: URL(fileURLWithPath: path + "/Info.plist"))
        try box.file("Applications/\(name).app/Contents/MacOS/\(name)", bytes: 1000)
        return box.home + "/Applications/\(name).app"
    }
}
