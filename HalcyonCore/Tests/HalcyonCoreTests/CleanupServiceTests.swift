import XCTest
@testable import HalcyonCore

final class CleanupServiceTests: XCTestCase {

    private func junkItems(_ box: TestSandbox) async throws -> [ScanItem] {
        let scanner = JunkScanner(category: .appCache, locations: box.locations, policy: box.policy)
        return try await scanner.scan().allItems
    }

    func testUnselectedItemsAreNeverCleaned() async throws {
        let box = try TestSandbox()
        let a = try box.file("Library/Caches/com.example.alpha/blob", bytes: 2048)
        let b = try box.file("Library/Caches/com.example.beta/blob", bytes: 2048)
        let c = try box.file("Library/Caches/com.example.gamma/blob", bytes: 2048)
        let items = try await junkItems(box)
        XCTAssertEqual(items.count, 3)

        let selected = items.filter { $0.name == "com.example.beta" }
        let service = CleanupService(policy: box.policy, trash: box.trash)
        let report = try await service.execute(CleanupRequest(category: .appCache, items: selected,
                                                              confirmation: ScanItem.confirmation(for: selected, category: .appCache)))
        XCTAssertEqual(report.trashed.count, 1)
        XCTAssertTrue(box.exists(a))
        XCTAssertFalse(box.exists(b))
        XCTAssertTrue(box.exists(c))
    }

    func testRequestIsRejectedWhenConfirmationDoesNotMatchSelection() async throws {
        let box = try TestSandbox()
        try box.file("Library/Caches/com.example.alpha/blob", bytes: 100)
        try box.file("Library/Caches/com.example.beta/blob", bytes: 100)
        let items = try await junkItems(box)
        let confirmation = ScanItem.confirmation(for: [items[0]], category: .appCache)
        let service = CleanupService(policy: box.policy, trash: box.trash)
        do {
            _ = try await service.execute(CleanupRequest(category: .appCache, items: items, confirmation: confirmation))
            XCTFail("Expected confirmation mismatch")
        } catch let error as CleanupError {
            XCTAssertEqual(error.errorDescription, CleanupError.confirmationMismatch.errorDescription)
        }
        XCTAssertTrue(items.allSatisfy { box.exists($0.path) })
    }

    func testCategoryPermissionsAreIndependent() async throws {
        let box = try TestSandbox()
        try box.file("Library/Caches/com.example.alpha/blob", bytes: 100)
        let items = try await junkItems(box)
        let service = CleanupService(policy: box.policy, trash: box.trash)
        // Confirmation for a different category does not authorise this one.
        let wrong = CleanupConfirmation(category: .systemJunk, itemIDs: Set(items.map(\.id)))
        do {
            _ = try await service.execute(CleanupRequest(category: .appCache, items: items, confirmation: wrong))
            XCTFail("Expected rejection")
        } catch {}
        XCTAssertTrue(box.exists(items[0].path))
    }

    func testFileModifiedAfterScanIsSkipped() async throws {
        let box = try TestSandbox()
        let log = try box.file("Library/Logs/App/old.log", bytes: 100, ageDays: 30)
        let scanner = JunkScanner(category: .systemJunk, locations: box.locations, policy: box.policy)
        let items = try await scanner.scan().allItems
        XCTAssertEqual(items.count, 1)

        try Data(repeating: 1, count: 500).write(to: URL(fileURLWithPath: log))
        let service = CleanupService(policy: box.policy, trash: box.trash)
        let report = try await service.execute(CleanupRequest(category: .systemJunk, items: items,
                                                              confirmation: ScanItem.confirmation(for: items, category: .systemJunk)))
        XCTAssertEqual(report.skipped.count, 1)
        XCTAssertTrue(box.exists(log))
    }

    func testFileDeletedAfterScanIsReportedNotCounted() async throws {
        let box = try TestSandbox()
        let log = try box.file("Library/Logs/App/old.log", bytes: 100, ageDays: 30)
        let items = try await JunkScanner(category: .systemJunk, locations: box.locations, policy: box.policy).scan().allItems
        try FileManager.default.removeItem(atPath: log)
        let report = try await CleanupService(policy: box.policy, trash: box.trash)
            .execute(CleanupRequest(category: .systemJunk, items: items, confirmation: ScanItem.confirmation(for: items, category: .systemJunk)))
        XCTAssertEqual(report.trashed.count, 0)
        XCTAssertEqual(report.trashedBytes, 0)
        XCTAssertEqual(report.skipped.count, 1)
    }

    func testFileReplacedAfterScanIsSkipped() async throws {
        let box = try TestSandbox()
        let log = try box.file("Library/Logs/App/old.log", bytes: 100, ageDays: 30)
        let items = try await JunkScanner(category: .systemJunk, locations: box.locations, policy: box.policy).scan().allItems
        // Same name, same size, same date — but a different file (new inode).
        let attrs = try FileManager.default.attributesOfItem(atPath: log)
        try FileManager.default.removeItem(atPath: log)
        try Data(count: 100).write(to: URL(fileURLWithPath: log))
        try FileManager.default.setAttributes([.modificationDate: attrs[.modificationDate]!], ofItemAtPath: log)
        let report = try await CleanupService(policy: box.policy, trash: box.trash)
            .execute(CleanupRequest(category: .systemJunk, items: items, confirmation: ScanItem.confirmation(for: items, category: .systemJunk)))
        XCTAssertEqual(report.skipped.count, 1)
        XCTAssertTrue(box.exists(log))
    }

    func testSymlinkSwappedIntoPathIsSkipped() async throws {
        let box = try TestSandbox()
        try box.file("Library/Caches/com.example.alpha/blob", bytes: 100)
        let items = try await junkItems(box)
        // Replace the cache folder's parent chain with a link pointing at "Documents".
        let precious = try box.file("Documents/precious/blob", bytes: 100)
        let cacheDir = items[0].path
        try FileManager.default.removeItem(atPath: cacheDir)
        try FileManager.default.createSymbolicLink(atPath: cacheDir, withDestinationPath: (precious as NSString).deletingLastPathComponent)
        let report = try await CleanupService(policy: box.policy, trash: box.trash)
            .execute(CleanupRequest(category: .appCache, items: items, confirmation: ScanItem.confirmation(for: items, category: .appCache)))
        XCTAssertEqual(report.trashed.count, 0)
        XCTAssertTrue(box.exists(precious))
    }

    func testPartialFailureIsReportedAndOthersContinue() async throws {
        let box = try TestSandbox()
        try box.file("Library/Caches/com.example.alpha/blob", bytes: 100)
        try box.file("Library/Caches/com.example.beta/blob", bytes: 100)
        let items = try await junkItems(box)
        let trash = FailingTrash(inner: box.trash, failingNames: ["com.example.alpha"])
        let report = try await CleanupService(policy: box.policy, trash: trash)
            .execute(CleanupRequest(category: .appCache, items: items, confirmation: ScanItem.confirmation(for: items, category: .appCache)))
        XCTAssertEqual(report.failed.count, 1)
        XCTAssertEqual(report.trashed.count, 1)
        XCTAssertFalse(report.failed[0].outcomeReason.isEmpty)
    }

    func testInterruptedCleaningStopsAndReportsRemainingAsSkipped() async throws {
        let box = try TestSandbox()
        for i in 0..<20 { try box.file("Library/Caches/com.example.app\(i)/blob", bytes: 100) }
        let items = try await junkItems(box)
        let service = CleanupService(policy: box.policy, trash: box.trash)
        let request = CleanupRequest(category: .appCache, items: items, confirmation: ScanItem.confirmation(for: items, category: .appCache))
        let task = Task { () -> CleanupReport in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await service.execute(request)
        }
        let report = try await task.value
        XCTAssertTrue(report.wasCancelled)
        XCTAssertEqual(report.trashed.count + report.skipped.count, items.count)
        XCTAssertEqual(report.trashed.count, 0)
    }

    func testDuplicatesRequireASurvivingCopy() async throws {
        let box = try TestSandbox()
        let one = try box.file("Downloads/a/report.pdf", bytes: 4096, content: 7)
        let two = try box.file("Downloads/b/report.pdf", bytes: 4096, content: 7)
        let result = try await DuplicateFinder(roots: [box.home + "/Downloads"], minimumSize: 1, policy: box.policy).scan()
        XCTAssertEqual(result.sets.count, 1)
        let all = result.sets[0].items
        let service = CleanupService(policy: box.policy, trash: box.trash)

        // Selecting every copy: refused.
        let refuse = try await service.execute(CleanupRequest(category: .duplicates, items: all,
                                                              confirmation: ScanItem.confirmation(for: all, category: .duplicates)))
        XCTAssertEqual(refuse.trashed.count, 0)
        XCTAssertTrue(box.exists(one) && box.exists(two))

        // Selecting one copy and keeping the other: allowed.
        let chosen = [all[1]]
        let ok = try await service.execute(CleanupRequest(category: .duplicates, items: chosen,
                                                          confirmation: ScanItem.confirmation(for: chosen, category: .duplicates),
                                                          duplicateKeepers: [result.sets[0].id: [all[0]]]))
        XCTAssertEqual(ok.trashed.count, 1)
        XCTAssertTrue(box.exists(all[0].path))
        XCTAssertFalse(box.exists(all[1].path))
    }

    func testPreflightCanBlockRunningBrowser() async throws {
        let box = try TestSandbox()
        try box.file("Library/Caches/com.example.alpha/blob", bytes: 100)
        let items = try await junkItems(box)
        let service = CleanupService(policy: box.policy, trash: box.trash) { _ in "The app is running." }
        let report = try await service.execute(CleanupRequest(category: .appCache, items: items,
                                                              confirmation: ScanItem.confirmation(for: items, category: .appCache)))
        XCTAssertEqual(report.skipped.count, 1)
        XCTAssertTrue(box.exists(items[0].path))
    }

    func testSuccessfulTrashOperationMovesItemAndReportsBytes() async throws {
        let box = try TestSandbox()
        try box.file("Library/Caches/com.example.alpha/blob", bytes: 3000)
        let items = try await junkItems(box)
        let report = try await CleanupService(policy: box.policy, trash: box.trash)
            .execute(CleanupRequest(category: .appCache, items: items, confirmation: ScanItem.confirmation(for: items, category: .appCache)))
        XCTAssertEqual(report.trashed.count, 1)
        XCTAssertEqual(report.trashedBytes, 3000)
        let trashed = try FileManager.default.contentsOfDirectory(atPath: box.trashFolder)
        XCTAssertEqual(trashed.count, 1)
    }
}

extension CleanupItemResult {
    var outcomeReason: String {
        switch outcome {
        case .movedToTrash: ""
        case .skipped(let r), .failed(let r): r
        }
    }
}
