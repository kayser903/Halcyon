import Foundation

/// Uses an independently installed ClamAV (`clamscan` / `freshclam`) as a separate process.
///
/// Licensing: ClamAV is GPL-2.0. Halcyon does **not** link, bundle or redistribute ClamAV; it runs
/// the user's own installation as an external program and parses its documented text output.
/// See Documentation/Security.md.
///
/// Signatures: when `databaseDirectory` is set, Halcyon keeps its own signature folder there
/// (inside ~/Library/Application Support/Halcyon) with its own minimal `freshclam.conf`, so updates
/// work on a fresh Homebrew install without editing ClamAV's system configuration and without
/// admin rights. Until that folder holds a database, ClamAV's default database is used.
public struct ClamAVEngine: MalwareEngine {
    public let clamscanPath: String
    public let freshclamPath: String?
    public let databaseDirectory: String?

    public init(clamscanPath: String, freshclamPath: String?, databaseDirectory: String? = nil) {
        self.clamscanPath = clamscanPath
        self.freshclamPath = freshclamPath
        self.databaseDirectory = databaseDirectory.map(PathUtilities.normalize)
    }

    /// Halcyon's own freshclam configuration, next to its signature folder.
    public var configurationPath: String? {
        databaseDirectory.map { PathUtilities.join(($0 as NSString).deletingLastPathComponent, "freshclam.conf") }
    }

    /// True when `directory` holds a ClamAV signature database (.cvd / .cld / .cud files).
    public static func hasDatabase(at directory: String) -> Bool {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
        return names.contains { name in [".cvd", ".cld", ".cud"].contains { name.hasSuffix($0) } }
    }

    /// `--database=…` when Halcyon's own folder holds signatures; otherwise ClamAV's default is used.
    var databaseArguments: [String] {
        guard let databaseDirectory, Self.hasDatabase(at: databaseDirectory) else { return [] }
        return ["--database=\(databaseDirectory)"]
    }

    /// Contents of Halcyon's freshclam.conf. Paths are passed on the command line instead,
    /// so the folder name's spaces never need quoting here.
    public static let configurationContents = """
    # Created by Halcyon for its own ClamAV signature folder. Safe to delete; Halcyon recreates it.
    DatabaseMirror database.clamav.net
    LogTime no

    """

    /// Standard install locations (Homebrew on Apple silicon / Intel, MacPorts).
    public static let searchDirectories = ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin"]

    /// Finds an installed ClamAV. `customPath` (from Settings) is tried first.
    public static func locate(customPath: String? = nil, databaseDirectory: String? = nil) -> ClamAVEngine? {
        let fm = FileManager.default
        var candidates: [String] = []
        if let customPath, !customPath.isEmpty { candidates.append(PathUtilities.normalize(customPath)) }
        candidates += searchDirectories.map { $0 + "/clamscan" }
        for candidate in candidates where fm.isExecutableFile(atPath: candidate) {
            let dir = (candidate as NSString).deletingLastPathComponent
            let fresh = dir + "/freshclam"
            return ClamAVEngine(clamscanPath: candidate, freshclamPath: fm.isExecutableFile(atPath: fresh) ? fresh : nil,
                                databaseDirectory: databaseDirectory)
        }
        return nil
    }

    public func info() async throws -> MalwareEngineInfo {
        let (status, output) = try await ProcessRunner.output(executable: clamscanPath, arguments: databaseArguments + ["--version"])
        guard status == 0, let parsed = ClamAVOutputParser.parseVersion(output) else {
            throw MalwareEngineError.scanFailed("Could not read ClamAV version (\(output.prefix(200))).")
        }
        return MalwareEngineInfo(name: "ClamAV", engineVersion: parsed.engine, signatureVersion: parsed.database,
                                 signatureDate: parsed.date, executablePath: clamscanPath)
    }

    public func scan(paths: [String], onEvent: @escaping @Sendable (MalwareScanEvent) -> Void) async throws -> MalwareScanSummary {
        let started = Date()
        let engine = try await info()
        let collector = ScanCollector(engine: engine, onEvent: onEvent)
        // No shell is involved; each path is a separate argument. Paths are absolute (they start
        // with "/"), so they can never be mistaken for options.
        let safePaths = paths.map(PathUtilities.normalize).filter { $0.hasPrefix("/") }
        guard !safePaths.isEmpty else { throw MalwareEngineError.scanFailed("No valid locations were selected.") }
        let arguments = ["--recursive", "--stdout", "--no-summary",
                         "--follow-dir-symlinks=0", "--follow-file-symlinks=0",
                         "--cross-fs=no"] + databaseArguments + safePaths
        let result = try await ProcessRunner.run(executable: clamscanPath, arguments: arguments) { line in
            collector.consume(line)
        }
        if result.wasCancelled || Task.isCancelled {
            return collector.summary(started: started, cancelled: true)
        }
        // Exit codes: 0 = clean, 1 = threats found, 2 = errors (possibly partial).
        if result.status == 2 && collector.scannedCount == 0 {
            let detail = (result.standardError + "\n" + collector.problemText).trimmingCharacters(in: .whitespacesAndNewlines)
            if detail.localizedCaseInsensitiveContains("database") {
                throw MalwareEngineError.signaturesUnavailable(String(detail.prefix(300)))
            }
            throw MalwareEngineError.scanFailed(String(detail.prefix(300)))
        }
        return collector.summary(started: started, cancelled: false)
    }

    public func updateSignatures() async throws -> String {
        guard let freshclamPath else {
            throw MalwareEngineError.updateFailed("freshclam was not found next to clamscan.")
        }
        var arguments = ["--stdout"]
        if let databaseDirectory, let configurationPath {
            do {
                let fm = FileManager.default
                try fm.createDirectory(atPath: databaseDirectory, withIntermediateDirectories: true,
                                       attributes: [.posixPermissions: 0o700])
                try Self.configurationContents.write(toFile: configurationPath, atomically: true, encoding: .utf8)
            } catch {
                throw MalwareEngineError.updateFailed("Halcyon could not prepare its signature folder: \(error.localizedDescription)")
            }
            arguments += ["--config-file=\(configurationPath)", "--datadir=\(databaseDirectory)"]
        }
        let (status, output) = try await ProcessRunner.output(executable: freshclamPath, arguments: arguments)
        guard status == 0 else {
            let tail = String(output.trimmingCharacters(in: .whitespacesAndNewlines).suffix(400))
            if output.localizedCaseInsensitiveContains("cool-down") || output.contains("429") {
                throw MalwareEngineError.updateFailed("The ClamAV download server asked Halcyon to wait before trying again (it limits how often updates are fetched). Please try again later. Details: \(tail)")
            }
            if output.localizedCaseInsensitiveContains("resolve") || output.localizedCaseInsensitiveContains("connect") {
                throw MalwareEngineError.updateFailed("Couldn't reach the ClamAV download server. Check your internet connection and try again. Details: \(tail)")
            }
            throw MalwareEngineError.updateFailed(tail)
        }
        return output
    }
}

/// Thread-safe accumulator for streamed clamscan output.
final class ScanCollector: @unchecked Sendable {
    private let lock = NSLock()
    private let engine: MalwareEngineInfo
    private let onEvent: @Sendable (MalwareScanEvent) -> Void
    private var _scanned = 0
    var scannedCount: Int { lock.lock(); defer { lock.unlock() }; return _scanned }
    private var threats: [ThreatDetection] = []
    private var problems: [String] = []

    init(engine: MalwareEngineInfo, onEvent: @escaping @Sendable (MalwareScanEvent) -> Void) {
        self.engine = engine
        self.onEvent = onEvent
    }

    func consume(_ line: String) {
        guard let parsed = ClamAVOutputParser.parseScanLine(line) else { return }
        let event: MalwareScanEvent
        lock.lock()
        switch parsed {
        case .clean(let path):
            _scanned += 1
            event = .scanned(path: path)
        case .found(let path, let signature):
            _scanned += 1
            let detection = ThreatDetection(path: path, signature: signature, engineVersion: engine.engineVersion, signatureVersion: engine.signatureVersion)
            threats.append(detection)
            event = .threat(detection)
        case .error(let path, let message):
            problems.append("\(path): \(message)")
            event = .problem(path: path, message: message)
        }
        lock.unlock()
        onEvent(event)
    }

    var problemText: String { lock.lock(); defer { lock.unlock() }; return problems.joined(separator: "\n") }

    func summary(started: Date, cancelled: Bool) -> MalwareScanSummary {
        lock.lock(); defer { lock.unlock() }
        return MalwareScanSummary(scannedFiles: _scanned, threats: threats, problems: problems, engine: engine,
                                  startedAt: started, finishedAt: Date(), wasCancelled: cancelled)
    }
}

public enum ClamAVOutputParser {
    public enum Line: Equatable, Sendable {
        case clean(path: String)
        case found(path: String, signature: String)
        case error(path: String, message: String)
    }

    /// Parses one line of `clamscan --stdout --no-summary` output. Paths may contain ": ",
    /// so the status is taken after the *last* separator.
    public static func parseScanLine(_ raw: String) -> Line? {
        let line = raw.trimmingCharacters(in: .newlines)
        guard line.hasPrefix("/"), let separator = line.range(of: ": ", options: .backwards) else { return nil }
        let path = String(line[..<separator.lowerBound])
        let status = String(line[separator.upperBound...])
        if status == "OK" { return .clean(path: path) }
        if status.hasSuffix(" FOUND") {
            return .found(path: path, signature: String(status.dropLast(" FOUND".count)))
        }
        if status.hasSuffix(" ERROR") || status.localizedCaseInsensitiveContains("access denied") {
            return .error(path: path, message: status)
        }
        // "Empty file", "Symbolic link", "Excluded" … count as inspected.
        return .clean(path: path)
    }

    /// "ClamAV 1.4.1/27470/Tue Dec  3 09:34:21 2024" → engine, database version, database date.
    public static func parseVersion(_ output: String) -> (engine: String, database: String?, date: String?)? {
        guard let line = output.split(separator: "\n").first(where: { $0.hasPrefix("ClamAV ") }) else { return nil }
        let parts = line.dropFirst("ClamAV ".count).split(separator: "/", maxSplits: 2).map { String($0).trimmingCharacters(in: .whitespaces) }
        guard let engine = parts.first, !engine.isEmpty else { return nil }
        return (engine, parts.count > 1 ? parts[1] : nil, parts.count > 2 ? parts[2] : nil)
    }
}
