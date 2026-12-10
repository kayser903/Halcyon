import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Incremental SHA-256. Uses CryptoKit on Apple platforms and a portable
/// implementation elsewhere (only used to run the test-suite on Linux CI).
public struct StreamingSHA256: Sendable {
    #if canImport(CryptoKit)
    private var hasher = CryptoKit.SHA256()
    #else
    private var hasher = PortableSHA256()
    #endif

    public init() {}

    public mutating func update(_ data: Data) {
        #if canImport(CryptoKit)
        hasher.update(data: data)
        #else
        hasher.update(data)
        #endif
    }

    public mutating func finalizeHex() -> String {
        #if canImport(CryptoKit)
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
        #else
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
        #endif
    }
}

public enum FileHasher {
    static let chunkSize = 1 << 20

    /// SHA-256 of the whole file, streamed in 1 MiB chunks.
    public static func sha256(ofFileAt path: String) throws -> String {
        guard let handle = FileHandle(forReadingAtPath: path) else {
            throw FileSystemError.posix(code: EACCES, path: path)
        }
        defer { try? handle.close() }
        var hasher = StreamingSHA256()
        var chunks = 0
        while let data = try handle.read(upToCount: chunkSize), !data.isEmpty {
            hasher.update(data)
            chunks += 1
            if chunks % 16 == 0 { try Task.checkCancellation() }
        }
        return hasher.finalizeHex()
    }

    /// Cheap pre-filter: hash of the first and last 64 KiB plus the length.
    public static func edgeSignature(ofFileAt path: String, size: Int64) throws -> String {
        guard let handle = FileHandle(forReadingAtPath: path) else {
            throw FileSystemError.posix(code: EACCES, path: path)
        }
        defer { try? handle.close() }
        let edge = 64 * 1024
        var hasher = StreamingSHA256()
        hasher.update(Data(String(size).utf8))
        if let head = try handle.read(upToCount: edge) { hasher.update(head) }
        if size > Int64(edge * 2) {
            try handle.seek(toOffset: UInt64(size - Int64(edge)))
            if let tail = try handle.read(upToCount: edge) { hasher.update(tail) }
        }
        return hasher.finalizeHex()
    }

    /// Byte-for-byte comparison, used to confirm duplicates beyond the hash.
    public static func contentsEqual(_ a: String, _ b: String) throws -> Bool {
        guard let ha = FileHandle(forReadingAtPath: a), let hb = FileHandle(forReadingAtPath: b) else {
            throw FileSystemError.posix(code: EACCES, path: a)
        }
        defer { try? ha.close(); try? hb.close() }
        var chunks = 0
        while true {
            let da = try ha.read(upToCount: chunkSize) ?? Data()
            let db = try hb.read(upToCount: chunkSize) ?? Data()
            if da != db { return false }
            if da.isEmpty { return true }
            chunks += 1
            if chunks % 16 == 0 { try Task.checkCancellation() }
        }
    }
}

/// Plain-Swift SHA-256 (FIPS 180-4). Verified against the standard test vectors in `HashingTests`.
public struct PortableSHA256: Sendable {
    private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    private var state: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
    private var buffer: [UInt8] = []
    private var totalLength: UInt64 = 0

    public init() {}

    public mutating func update(_ data: Data) {
        update(bytes: [UInt8](data))
    }

    public mutating func update(bytes: [UInt8]) {
        totalLength &+= UInt64(bytes.count)
        buffer.append(contentsOf: bytes)
        var offset = 0
        while buffer.count - offset >= 64 {
            processBlock(buffer, from: offset)
            offset += 64
        }
        if offset > 0 { buffer.removeFirst(offset) }
    }

    public mutating func finalize() -> [UInt8] {
        var tail = buffer
        let bitLength = totalLength &* 8
        tail.append(0x80)
        while tail.count % 64 != 56 { tail.append(0) }
        for shift in stride(from: 56, through: 0, by: -8) {
            tail.append(UInt8(truncatingIfNeeded: bitLength >> UInt64(shift)))
        }
        var offset = 0
        while offset < tail.count {
            processBlock(tail, from: offset)
            offset += 64
        }
        buffer = []
        var out: [UInt8] = []
        out.reserveCapacity(32)
        for word in state {
            out.append(UInt8(truncatingIfNeeded: word >> 24))
            out.append(UInt8(truncatingIfNeeded: word >> 16))
            out.append(UInt8(truncatingIfNeeded: word >> 8))
            out.append(UInt8(truncatingIfNeeded: word))
        }
        return out
    }

    @inline(__always) private static func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 {
        (x >> n) | (x << (32 - n))
    }

    private mutating func processBlock(_ bytes: [UInt8], from start: Int) {
        var w = [UInt32](repeating: 0, count: 64)
        for i in 0..<16 {
            let b0 = UInt32(bytes[start + 4 * i]) << 24
            let b1 = UInt32(bytes[start + 4 * i + 1]) << 16
            let b2 = UInt32(bytes[start + 4 * i + 2]) << 8
            let b3 = UInt32(bytes[start + 4 * i + 3])
            w[i] = b0 | b1 | b2 | b3
        }
        for i in 16..<64 {
            let x = w[i - 15]
            let y = w[i - 2]
            let s0 = Self.rotr(x, 7) ^ Self.rotr(x, 18) ^ (x >> 3)
            let s1 = Self.rotr(y, 17) ^ Self.rotr(y, 19) ^ (y >> 10)
            w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
        }
        var a = state[0], b = state[1], c = state[2], d = state[3]
        var e = state[4], f = state[5], g = state[6], h = state[7]
        for i in 0..<64 {
            let bigS1 = Self.rotr(e, 6) ^ Self.rotr(e, 11) ^ Self.rotr(e, 25)
            let ch = (e & f) ^ (~e & g)
            let t1 = h &+ bigS1 &+ ch &+ Self.k[i] &+ w[i]
            let bigS0 = Self.rotr(a, 2) ^ Self.rotr(a, 13) ^ Self.rotr(a, 22)
            let maj = (a & b) ^ (a & c) ^ (b & c)
            let t2 = bigS0 &+ maj
            h = g; g = f; f = e
            e = d &+ t1
            d = c; c = b; b = a
            a = t1 &+ t2
        }
        state[0] &+= a; state[1] &+= b; state[2] &+= c; state[3] &+= d
        state[4] &+= e; state[5] &+= f; state[6] &+= g; state[7] &+= h
    }
}
