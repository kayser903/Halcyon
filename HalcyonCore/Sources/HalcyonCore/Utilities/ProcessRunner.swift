import Foundation

public struct ProcessResult: Sendable {
    public let status: Int32
    public let standardError: String
    public let wasCancelled: Bool
}

/// Runs a command-line tool *without a shell* (arguments are passed as an array, so nothing is
/// interpreted), streams its standard output line by line and supports cancellation.
public enum ProcessRunner {
    private final class Box: @unchecked Sendable {
        let process: Process
        private let lock = NSLock()
        private var _cancelled = false
        init(_ process: Process) { self.process = process }
        var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return _cancelled }
        func cancel() {
            lock.lock(); _cancelled = true; lock.unlock()
            if process.isRunning { process.terminate() }
        }
    }

    private final class DataBox: @unchecked Sendable {
        var data = Data()
    }

    public static func run(executable: String, arguments: [String], onLine: @escaping @Sendable (String) -> Void = { _ in }) async throws -> ProcessResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        let box = Box(process)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<ProcessResult, any Error>) in
                DispatchQueue.global(qos: .utility).async {
                    do {
                        try process.run()
                    } catch {
                        continuation.resume(throwing: error)
                        return
                    }
                    if box.cancelled, process.isRunning { process.terminate() }

                    let stderrBox = DataBox()
                    let group = DispatchGroup()
                    group.enter()
                    DispatchQueue.global(qos: .utility).async {
                        stderrBox.data = err.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }

                    let handle = out.fileHandleForReading
                    var pending = Data()
                    while true {
                        let chunk = handle.availableData
                        if chunk.isEmpty { break }
                        pending.append(chunk)
                        while let newline = pending.firstIndex(of: 0x0A) {
                            let line = pending[pending.startIndex..<newline]
                            onLine(String(decoding: line, as: UTF8.self))
                            pending.removeSubrange(pending.startIndex...newline)
                        }
                    }
                    if !pending.isEmpty { onLine(String(decoding: pending, as: UTF8.self)) }
                    process.waitUntilExit()
                    group.wait()
                    continuation.resume(returning: ProcessResult(status: process.terminationStatus,
                                                                 standardError: String(decoding: stderrBox.data, as: UTF8.self),
                                                                 wasCancelled: box.cancelled))
                }
            }
        } onCancel: {
            box.cancel()
        }
    }

    /// Convenience: run and collect all output.
    public static func output(executable: String, arguments: [String]) async throws -> (status: Int32, output: String) {
        let collector = LineCollector()
        let result = try await run(executable: executable, arguments: arguments) { collector.append($0) }
        let combined = collector.joined + (result.standardError.isEmpty ? "" : "\n" + result.standardError)
        return (result.status, combined.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

final class LineCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    func append(_ line: String) { lock.lock(); lines.append(line); lock.unlock() }
    var joined: String { lock.lock(); defer { lock.unlock() }; return lines.joined(separator: "\n") }
}
