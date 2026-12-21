//
//  HashUtility.swift
//  Sorty
//
//  Centralized hashing utilities
//

import Foundation
import CryptoKit
import Darwin

public enum HashUtility {
    package struct ReadFailure: Error, Hashable, Sendable {
        package let domain: String
        package let code: Int
        package let message: String

        package init(_ error: Error) {
            let nsError = error as NSError
            domain = nsError.domain
            code = nsError.code
            message = nsError.localizedDescription
        }

        package init(message: String) {
            domain = NSCocoaErrorDomain
            code = NSFileReadUnknownError
            self.message = message
        }
    }

    package enum ReadResult<Value: Sendable>: Sendable {
        case success(Value)
        case failure(ReadFailure)
        case cancelled

        package var value: Value? {
            guard case .success(let value) = self else { return nil }
            return value
        }
    }

    public struct SampleFingerprint: Sendable {
        public let digest: String
        public let isFullFileHash: Bool

        public init(digest: String, isFullFileHash: Bool) {
            self.digest = digest
            self.isFullFileHash = isFullFileHash
        }
    }

    private static let streamingBufferSize = 256 * 1024
    private static let sampleSize = 64 * 1024
    /// Cooperative yield interval while streaming a file. Hashing runs on
    /// `.utility` tasks (see callers); yielding every 8 MB keeps long hashes
    /// from monopolizing a cooperative thread without awaiting (this type is
    /// intentionally synchronous so tests and single-file scans keep a
    /// non-async entry point).
    private static let bytesPerThreadYield = 8 * 1024 * 1024

    private static func yieldThreadIfNeeded(_ bytesSinceYield: inout Int) {
        guard bytesSinceYield >= bytesPerThreadYield else { return }
        bytesSinceYield = 0
        Thread.sleep(forTimeInterval: 0)
    }

    /// Compute SHA-256 hash for a file at the given URL using streaming to avoid memory issues
    public static func computeSHA256(for url: URL) -> String? {
        computeSHA256Result(for: url).value
    }

    private struct OpenedRegularFile {
        let descriptor: Int32
        let size: UInt64
    }

    /// Opens a path without blocking and rejects anything that is not a regular
    /// file. A FIFO opened for reading would otherwise block in `open(2)`
    /// forever, and devices or directories are never hashable content.
    private static func openRegularFile(at url: URL) -> Result<OpenedRegularFile, ReadFailure> {
        let descriptor = open(url.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            return .failure(posixReadFailure())
        }

        var fileStatus = stat()
        guard fstat(descriptor, &fileStatus) == 0 else {
            let failure = posixReadFailure()
            close(descriptor)
            return .failure(failure)
        }

        guard (fileStatus.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
            close(descriptor)
            return .failure(
                ReadFailure(message: "The file is not a regular file and cannot be hashed safely.")
            )
        }

        // Hash reads touch each byte once. Bypassing the unified buffer cache
        // keeps large scans from evicting the app's own pages on low-memory
        // Macs, which surfaced as main-thread hangs during duplicate scans.
        _ = fcntl(descriptor, F_NOCACHE, 1)

        return .success(OpenedRegularFile(
            descriptor: descriptor,
            size: UInt64(max(0, fileStatus.st_size))
        ))
    }

    private static func posixReadFailure(_ code: Int32 = errno) -> ReadFailure {
        return ReadFailure(
            NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(code),
                userInfo: [NSLocalizedDescriptionKey: String(cString: strerror(code))]
            )
        )
    }

    /// Reads up to `count` bytes from `descriptor` into `baseAddress`, retrying on `EINTR`.
    private static func posixRead(
        descriptor: Int32,
        into baseAddress: UnsafeMutableRawPointer,
        count: Int
    ) -> Result<Int, ReadFailure> {
        while true {
            let bytesRead = Darwin.read(descriptor, baseAddress, count)
            if bytesRead >= 0 {
                return .success(bytesRead)
            }
            if errno == EINTR {
                continue
            }
            return .failure(posixReadFailure())
        }
    }

    /// Reads exactly `count` bytes from `descriptor` starting at `offset`, returning `nil` on EOF/short read.
    private static func posixReadExact(
        descriptor: Int32,
        into baseAddress: UnsafeMutableRawPointer,
        count: Int,
        atOffset offset: off_t
    ) -> Result<Bool, ReadFailure> {
        var totalRead = 0
        while totalRead < count {
            let bytesRead = Darwin.pread(
                descriptor,
                baseAddress.advanced(by: totalRead),
                count - totalRead,
                offset + off_t(totalRead)
            )
            if bytesRead > 0 {
                totalRead += bytesRead
                continue
            }
            if bytesRead == 0 {
                return .success(false)
            }
            if errno == EINTR {
                continue
            }
            return .failure(posixReadFailure())
        }
        return .success(true)
    }

    private static func streamSHA256(
        descriptor: Int32,
        buffer: UnsafeMutableRawBufferPointer
    ) -> ReadResult<String> {
        guard let baseAddress = buffer.baseAddress else {
            return .failure(ReadFailure(message: "Unable to allocate read buffer."))
        }
        var hasher = SHA256()
        var bytesSinceYield = 0

        while true {
            if Task.isCancelled {
                return .cancelled
            }

            switch posixRead(descriptor: descriptor, into: baseAddress, count: buffer.count) {
            case .success(let bytesRead):
                if bytesRead == 0 {
                    return .success(hexDigest(hasher.finalize()))
                }
                hasher.update(bufferPointer: UnsafeRawBufferPointer(start: baseAddress, count: bytesRead))
                bytesSinceYield += bytesRead
                yieldThreadIfNeeded(&bytesSinceYield)
            case .failure(let failure):
                return .failure(failure)
            }
        }
    }

    package static func computeSHA256Result(for url: URL) -> ReadResult<String> {
        let opened: OpenedRegularFile
        switch openRegularFile(at: url) {
        case .success(let file):
            opened = file
        case .failure(let failure):
            return .failure(failure)
        }

        defer {
            close(opened.descriptor)
        }

        let bufferSize = opened.size > 0
            ? min(streamingBufferSize, Int(min(opened.size, UInt64(streamingBufferSize))))
            : 1
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: max(1, bufferSize), alignment: 4096)
        defer { buffer.deallocate() }

        return streamSHA256(descriptor: opened.descriptor, buffer: buffer)
    }

    package static func computeSampleFingerprintResult(for url: URL) -> ReadResult<SampleFingerprint> {
        let opened: OpenedRegularFile
        switch openRegularFile(at: url) {
        case .success(let file):
            opened = file
        case .failure(let failure):
            return .failure(failure)
        }

        defer {
            close(opened.descriptor)
        }

        let fileSize = opened.size
        if fileSize <= UInt64(sampleSize * 2) {
            let bufferSize = fileSize > 0 ? Int(fileSize) : 1
            let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: bufferSize, alignment: 4096)
            defer { buffer.deallocate() }

            switch streamSHA256(descriptor: opened.descriptor, buffer: buffer) {
            case .success(let digest):
                return .success(SampleFingerprint(digest: digest, isFullFileHash: true))
            case .failure(let failure):
                return .failure(failure)
            case .cancelled:
                return .cancelled
            }
        }

        guard !Task.isCancelled else { return .cancelled }

        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: sampleSize, alignment: 4096)
        defer { buffer.deallocate() }
        guard let baseAddress = buffer.baseAddress else {
            return .failure(ReadFailure(message: "Unable to allocate read buffer."))
        }

        var hasher = SHA256()
        var bigEndianFileSize = fileSize.bigEndian
        withUnsafeBytes(of: &bigEndianFileSize) { bytes in
            hasher.update(bufferPointer: bytes)
        }

        switch posixReadExact(descriptor: opened.descriptor, into: baseAddress, count: sampleSize, atOffset: 0) {
        case .success(true):
            hasher.update(bufferPointer: UnsafeRawBufferPointer(start: baseAddress, count: sampleSize))
        case .success(false):
            return .failure(ReadFailure(message: "The file changed while it was being read."))
        case .failure(let failure):
            return .failure(failure)
        }

        guard !Task.isCancelled else { return .cancelled }

        let suffixOffset = off_t(fileSize - UInt64(sampleSize))
        switch posixReadExact(descriptor: opened.descriptor, into: baseAddress, count: sampleSize, atOffset: suffixOffset) {
        case .success(true):
            hasher.update(bufferPointer: UnsafeRawBufferPointer(start: baseAddress, count: sampleSize))
        case .success(false):
            return .failure(ReadFailure(message: "The file changed while it was being read."))
        case .failure(let failure):
            return .failure(failure)
        }

        return .success(
            SampleFingerprint(
                digest: hexDigest(hasher.finalize()),
                isFullFileHash: false
            )
        )
    }

    private static let hexCharacters: [UInt8] = Array("0123456789abcdef".utf8)

    private static func hexDigest<D: Digest>(_ digest: D) -> String {
        let byteCount = D.byteCount
        return String(unsafeUninitializedCapacity: byteCount * 2) { destination in
            var index = 0
            for byte in digest {
                destination[index] = hexCharacters[Int(byte >> 4)]
                destination[index + 1] = hexCharacters[Int(byte & 0x0F)]
                index += 2
            }
            return index
        }
    }
}
