import XCTest
@testable import HalcyonCore

final class ProtectedPathPolicyTests: XCTestCase {
    let locations = SystemLocations(home: "/Users/alex", temporaryDirectory: "/private/var/folders/xx/T",
                                    appSupport: "/Users/alex/Library/Application Support/Halcyon")
    var policy: ProtectedPathPolicy { ProtectedPathPolicy(locations: locations, userExclusions: ["/Users/alex/Projects"]) }

    func blocked(_ path: String, _ context: ProtectionContext = .userChosenFile, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(policy.evaluate(path, context: context).isBlocked, "\(path) should be blocked for \(context)", file: file, line: line)
    }

    func allowed(_ path: String, _ context: ProtectionContext, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(policy.evaluate(path, context: context).isBlocked, "\(path) should be allowed for \(context)", file: file, line: line)
    }

    func testSystemLocationsAreAlwaysBlocked() {
        for context in [ProtectionContext.automaticRule, .userChosenFile, .uninstaller, .leftover, .browserCache] {
            blocked("/System/Library/CoreServices/Finder.app", context)
            blocked("/usr/lib/libz.dylib", context)
            blocked("/private/var/db/receipts/x", context)
            blocked("/Library/Apple/System/Library/x", context)
            blocked("/Applications/Utilities/Terminal.app", context)
        }
    }

    func testStructuralFoldersCannotBeRemoved() {
        for path in ["/", "/Applications", "/Users/alex", "/Users/alex/Documents", "/Users/alex/Library", "/Users/alex/Library/Caches",
                     "/Users/alex/Library/Application Support", "/private/var/folders/xx/T"] {
            blocked(path, .userChosenFile)
            blocked(path, .uninstaller)
        }
    }

    func testSecretsAreProtected() {
        blocked("/Users/alex/.ssh/id_ed25519")
        blocked("/Users/alex/Library/Keychains/login.keychain-db")
        blocked("/Users/alex/Documents/vault.kdbx")
        blocked("/Users/alex/Downloads/cert.p12")
    }

    func testLibrariesRepositoriesAndBackupsAreProtected() {
        blocked("/Users/alex/Pictures/Photos Library.photoslibrary")
        blocked("/Users/alex/Pictures/Photos Library.photoslibrary/originals/a.heic")
        blocked("/Users/alex/Music/Music/Music Library.musiclibrary")
        blocked("/Users/alex/code/app/.git/objects/pack/p.pack")
        blocked("/Volumes/Backup/Backups.backupdb/Mac/2024/x")
        blocked("/Users/alex/Library/Application Support/MobileSync/Backup/abc")
    }

    func testOtherUsersAndOwnDataAndExclusions() {
        blocked("/Users/sam/Downloads/movie.mov")
        blocked("/Users/alex/Library/Application Support/Halcyon/Quarantine/x")
        blocked("/Users/alex/Projects/big.iso")
    }

    func testAutomaticRulesNeverTouchPersonalFoldersCloudOrContainers() {
        blocked("/Users/alex/Documents/report.pdf", .automaticRule)
        blocked("/Users/alex/Desktop/a.png", .automaticRule)
        blocked("/Users/alex/Library/Mobile Documents/com~apple~CloudDocs/a", .automaticRule)
        blocked("/Users/alex/Library/Containers/com.example/Data/x", .automaticRule)
        blocked("/Users/alex/Library/Application Support/Google/Chrome/Default/History", .browserCache)
        blocked("/Users/alex/Library/Application Support/Google/Chrome/Default/Cookies", .browserCache)
        blocked("/Users/alex/Library/Application Support/com.example/state", .automaticRule)
        blocked("/Users/alex/VirtualBox VMs/Ubuntu/disk.vdi", .automaticRule)
    }

    func testAllowedTargets() {
        allowed("/Users/alex/Library/Caches/com.example.app", .automaticRule)
        allowed("/Users/alex/Library/Logs/App/old.log", .automaticRule)
        allowed("/Users/alex/Library/Application Support/Google/Chrome/Default/GPUCache", .browserCache)
        allowed("/Users/alex/Library/Containers/com.apple.Safari/Data/Library/Caches", .browserCache)
        allowed("/Users/alex/Downloads/installer.dmg", .userChosenFile)
        allowed("/Applications/Example.app", .uninstaller)
        allowed("/Users/alex/Library/Containers/com.example.app", .uninstaller)
    }

    func testWarningsForRiskyUserChoices() {
        XCTAssertNotNil(policy.evaluate("/Users/alex/Library/Mobile Documents/com~apple~CloudDocs/big.mov", context: .userChosenFile).message)
        XCTAssertNotNil(policy.evaluate("/Users/alex/Downloads/vm.vmdk", context: .userChosenFile).message)
    }
}

final class HashingTests: XCTestCase {
    func testPortableSHA256KnownVectors() {
        func hex(_ s: String) -> String {
            var h = PortableSHA256()
            h.update(Data(s.utf8))
            return h.finalize().map { String(format: "%02x", $0) }.joined()
        }
        XCTAssertEqual(hex(""), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(hex("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(hex("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"),
                       "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    }

    func testStreamingMatchesPortableForLargeInput() throws {
        let box = try TestSandbox()
        let path = try box.file("big.bin", bytes: 3_000_000)
        var portable = PortableSHA256()
        portable.update(try Data(contentsOf: URL(fileURLWithPath: path)))
        let expected = portable.finalize().map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(try FileHasher.sha256(ofFileAt: path), expected)
    }
}

final class ClamAVParserTests: XCTestCase {
    func testScanLines() {
        XCTAssertEqual(ClamAVOutputParser.parseScanLine("/Users/a/clean.txt: OK"), .clean(path: "/Users/a/clean.txt"))
        XCTAssertEqual(ClamAVOutputParser.parseScanLine("/Users/a/eicar.com: Eicar-Test-Signature FOUND"),
                       .found(path: "/Users/a/eicar.com", signature: "Eicar-Test-Signature"))
        XCTAssertEqual(ClamAVOutputParser.parseScanLine("/Users/a/odd: name.txt: Osx.Trojan.Generic-1 FOUND"),
                       .found(path: "/Users/a/odd: name.txt", signature: "Osx.Trojan.Generic-1"))
        XCTAssertEqual(ClamAVOutputParser.parseScanLine("/Users/a/locked: Access denied. ERROR"),
                       .error(path: "/Users/a/locked", message: "Access denied. ERROR"))
        XCTAssertNil(ClamAVOutputParser.parseScanLine("LibClamAV Warning: something"))
        XCTAssertNil(ClamAVOutputParser.parseScanLine(""))
    }

    func testVersion() {
        let parsed = ClamAVOutputParser.parseVersion("ClamAV 1.4.1/27470/Tue Dec  3 09:34:21 2024\n")
        XCTAssertEqual(parsed?.engine, "1.4.1")
        XCTAssertEqual(parsed?.database, "27470")
        XCTAssertEqual(parsed?.date, "Tue Dec  3 09:34:21 2024")
        XCTAssertNil(ClamAVOutputParser.parseVersion("garbage"))
    }

    func testClassification() {
        XCTAssertEqual(ThreatClassification.classify(signature: "Eicar-Test-Signature"), .testSignature)
        XCTAssertEqual(ThreatClassification.classify(signature: "PUA.Osx.Adware.Foo"), .potentiallyUnwanted)
        XCTAssertEqual(ThreatClassification.classify(signature: "Heuristics.Phishing.Email"), .heuristic)
        XCTAssertEqual(ThreatClassification.classify(signature: "Osx.Trojan.Agent-1"), .malware)
    }

    func testUnavailableEngineIsReportedNotFaked() {
        XCTAssertNil(ClamAVEngine.locate(customPath: "/definitely/not/here/clamscan").flatMap { $0.clamscanPath == "/definitely/not/here/clamscan" ? $0 : nil })
    }

    func testPrivateSignatureFolder() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("halcyon-sig-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        XCTAssertFalse(ClamAVEngine.hasDatabase(at: dir))
        FileManager.default.createFile(atPath: dir + "/daily.cvd", contents: Data())
        XCTAssertTrue(ClamAVEngine.hasDatabase(at: dir))
        let engine = ClamAVEngine(clamscanPath: "/x/clamscan", freshclamPath: nil, databaseDirectory: "/a/b/ClamAV/database")
        XCTAssertEqual(engine.configurationPath, "/a/b/ClamAV/freshclam.conf")
        XCTAssertFalse(ClamAVEngine.configurationContents.contains("Example"))
    }
}

final class QuarantineTests: XCTestCase {
    func testQuarantineAndRestoreRoundTrip() async throws {
        let box = try TestSandbox()
        let path = try box.file("Downloads/suspicious.bin", bytes: 1234)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        let store = QuarantineStore(directory: box.locations.quarantineDirectory)
        let detection = ThreatDetection(path: path, signature: "Eicar-Test-Signature", engineVersion: "1.0", signatureVersion: "1")

        let record = try await store.quarantine(detection)
        XCTAssertFalse(box.exists(path))
        let records = await store.records()
        XCTAssertEqual(records.map(\.id), [record.id])
        XCTAssertEqual(record.size, 1234)

        let restored = try await store.restore(record.id)
        XCTAssertEqual(restored, path)
        XCTAssertTrue(box.exists(path))
        XCTAssertEqual(FileInfo.readIfPresent(atPath: path)?.permissions, 0o755)
        let remaining = await store.records()
        XCTAssertTrue(remaining.isEmpty)
    }

    func testRestoreNeverOverwritesExistingFile() async throws {
        let box = try TestSandbox()
        let path = try box.file("Downloads/thing.bin", bytes: 10)
        let store = QuarantineStore(directory: box.locations.quarantineDirectory)
        let record = try await store.quarantine(ThreatDetection(path: path, signature: "x", engineVersion: "1", signatureVersion: nil))
        try box.file("Downloads/thing.bin", bytes: 99)
        let restored = try await store.restore(record.id)
        XCTAssertEqual(PathUtilities.lastComponent(restored), "thing (restored).bin")
        XCTAssertEqual(FileInfo.readIfPresent(atPath: path)?.size, 99)
    }

    func testQuarantineRefusesChangedFile() async throws {
        let box = try TestSandbox()
        let path = try box.file("Downloads/thing.bin", bytes: 10)
        let store = QuarantineStore(directory: box.locations.quarantineDirectory)
        do {
            _ = try await store.quarantine(ThreatDetection(path: path, signature: "x", engineVersion: "1", signatureVersion: nil),
                                           expectedSHA256: "0000")
            XCTFail("expected refusal")
        } catch {}
        XCTAssertTrue(box.exists(path))
    }
}

final class HistoryStoreTests: XCTestCase {
    func testAppendPersistsAndPrunes() async throws {
        let box = try TestSandbox()
        let url = URL(fileURLWithPath: box.root + "/history.json")
        let store = HistoryStore(fileURL: url)
        try await store.append(HistoryRecord(kind: .moduleScan, date: Date().addingTimeInterval(-90 * 86_400), duration: 1, categories: [.systemJunk]), retentionDays: 0)
        try await store.append(HistoryRecord(kind: .cleanup, duration: 2, categories: [.appCache], trashedBytes: 10), retentionDays: 30)
        let reloaded = HistoryStore(fileURL: url)
        let all = await reloaded.all()
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all.first?.kind, .cleanup)
        let json = try String(contentsOf: url, encoding: .utf8)
        XCTAssertFalse(json.contains(box.home), "History must not contain file paths")
    }
}
