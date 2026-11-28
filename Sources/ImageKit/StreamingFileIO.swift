import CryptoKit
import Darwin
import Foundation

// MARK: - Streaming File I/O

/// One-pass reads and writes of large files (disc images, staged payloads) the way the kernel
/// handles best: one reused page-aligned 4 MiB buffer instead of a fresh `Data` per chunk,
/// `F_NOCACHE` so a multi-GB pass doesn't push the user's own files out of memory, and
/// `F_PREALLOCATE` so an image whose size is known gets its blocks in one go.
///
/// Programmer's notes: `F_NOCACHE` still reads pages that are already cached; it only stops the
/// pass from adding its own. It is a hint, so every call here is best effort and the data is the
/// same either way. Use it only for bytes read or written once (hashing, copying, image writing),
/// never for small files read again soon.
public enum StreamingFileIO {
    /// Bytes per read or write: big enough that system-call and hashing overhead disappear, small
    /// enough that a pass never holds more than one chunk.
    public static let chunkSize = 4 << 20
    /// Buffer alignment: a 16 KiB Apple silicon page, so uncached I/O can go straight to the buffer.
    static let bufferAlignment = 16 << 10

    // MARK: - Hints

    /// Stops the file's pages being kept in the buffer cache (`F_NOCACHE`). Best effort.
    public static func disableCaching(fileDescriptor fd: Int32) {
        _ = fcntl(fd, F_NOCACHE, 1)
    }

    /// Reserves `byteCount` bytes for a file about to be written (`F_PREALLOCATE`), contiguous
    /// when the volume can, so writing it doesn't allocate (and fragment) block by block. The
    /// file's size doesn't change. Returns false when the volume refused; nothing else changes.
    @discardableResult
    public static func preallocate(fileDescriptor fd: Int32, byteCount: Int64) -> Bool {
        guard byteCount > 0 else { return true }
        var store = fstore_t(fst_flags: UInt32(F_ALLOCATECONTIG | F_ALLOCATEALL), fst_posmode: F_PEOFPOSMODE,
                             fst_offset: 0, fst_length: off_t(byteCount), fst_bytesalloc: 0)
        if fcntl(fd, F_PREALLOCATE, &store) != -1 { return true }
        store.fst_flags = UInt32(F_ALLOCATEALL)
        return fcntl(fd, F_PREALLOCATE, &store) != -1
    }

    // MARK: - Hashing

    /// The SHA-256 of a whole file, read once without filling the cache.
    /// - Throws: `CancellationError` when `isCancelled` says so between chunks, or the read error.
    public static func sha256(ofFileAt url: URL, isCancelled: () -> Bool = { false }) throws -> (hex: String, byteCount: Int64) {
        let fd = try openForReading(url)
        defer { close(fd) }
        var hasher = SHA256()
        var total: Int64 = 0
        try withBuffer { buffer in
            while true {
                if isCancelled() { throw CancellationError() }
                let count = try readFull(fd, into: buffer)
                if count == 0 { break }
                hasher.update(bufferPointer: UnsafeRawBufferPointer(rebasing: buffer[0..<count]))
                total += Int64(count)
            }
        }
        return (hex(hasher.finalize()), total)
    }

    /// Lowercase hex of a digest.
    public static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Copying

    /// Copies `source` to a new file at `destination` in one pass, hashing the exact bytes written
    /// when `hashing` is true, and flushes the copy to disk. An existing file at `destination` is
    /// replaced. The destination is preallocated to the source's size; neither file fills the cache.
    public static func copy(
        from source: URL, to destination: URL, hashing: Bool, isCancelled: () -> Bool = { false }
    ) throws -> (byteCount: Int64, sha256Hex: String?) {
        let input = try openForReading(source)
        defer { close(input) }
        let output = open(destination.path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0o644)
        guard output >= 0 else { throw posixError(path: destination.path) }
        defer { close(output) }
        disableCaching(fileDescriptor: output)
        var info = stat()
        if fstat(input, &info) == 0 { preallocate(fileDescriptor: output, byteCount: Int64(info.st_size)) }

        var hasher = hashing ? SHA256() : nil
        var total: Int64 = 0
        try withBuffer { buffer in
            while true {
                if isCancelled() { throw CancellationError() }
                let count = try readFull(input, into: buffer)
                if count == 0 { break }
                let chunk = UnsafeRawBufferPointer(rebasing: buffer[0..<count])
                hasher?.update(bufferPointer: chunk)
                try writeAll(output, chunk, at: total, path: destination.path)
                total += Int64(count)
            }
        }
        guard fsync(output) == 0 else { throw posixError(path: destination.path) }
        return (total, hasher.map { hex($0.finalize()) })
    }

    /// Copies up to `length` bytes of the file at `url` into `output` starting at byte `offset`,
    /// with positioned writes (the handle's own offset doesn't move). `progress` gets the byte
    /// count of each chunk. Returns the bytes copied: fewer than `length` when the file is shorter.
    public static func copyRange(
        of url: URL, into output: FileHandle, at offset: UInt64, length: UInt64,
        isCancelled: () -> Bool = { false }, progress: (Int) -> Void = { _ in }
    ) throws -> UInt64 {
        let input = try openForReading(url)
        defer { close(input) }
        let outFD = output.fileDescriptor
        var copied: UInt64 = 0
        try withBuffer { buffer in
            while copied < length {
                if isCancelled() { throw CancellationError() }
                let want = Int(min(UInt64(buffer.count), length - copied))
                let count = try readFull(input, into: UnsafeMutableRawBufferPointer(rebasing: buffer[0..<want]))
                if count == 0 { break }
                try writeAll(outFD, UnsafeRawBufferPointer(rebasing: buffer[0..<count]), at: Int64(offset + copied), path: url.path)
                copied += UInt64(count)
                progress(count)
            }
        }
        return copied
    }

    /// Makes `destination` a copy of `source`: an APFS clone when both are on the same APFS
    /// volume (instant, and no new blocks until one side changes), otherwise a full copy, both by
    /// `copyfile(3)` with `COPYFILE_CLONE`. Copies a folder's whole tree. `destination` must not exist.
    public static func cloneOrCopy(from source: URL, to destination: URL) throws {
        let flags = copyfile_flags_t(COPYFILE_CLONE) | copyfile_flags_t(COPYFILE_RECURSIVE)
        guard copyfile(source.path, destination.path, nil, flags) == 0 else {
            throw posixError(path: source.path)
        }
    }

    /// Rewrites a file sector by sector: each `inputSectorSize` bytes of `source` become
    /// `outputSectorSize` bytes in a new `destination`, made by `transform(index, input, output)`.
    /// A short last sector is padded with zeros. Reads and writes in `chunkSize` pieces through two
    /// reused buffers, preallocates the output, and returns the bytes written.
    public static func transformSectors(
        from source: URL, to destination: URL, inputSectorSize: Int, outputSectorSize: Int,
        isCancelled: () -> Bool = { false },
        transform: (_ index: Int, _ input: UnsafeRawBufferPointer, _ output: UnsafeMutableRawBufferPointer) -> Void
    ) throws -> Int64 {
        precondition(inputSectorSize > 0 && outputSectorSize > 0 && inputSectorSize <= chunkSize)
        let input = try openForReading(source)
        defer { close(input) }
        let output = open(destination.path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0o644)
        guard output >= 0 else { throw posixError(path: destination.path) }
        defer { close(output) }
        disableCaching(fileDescriptor: output)
        var info = stat()
        if fstat(input, &info) == 0 {
            let sectors = (Int64(info.st_size) + Int64(inputSectorSize) - 1) / Int64(inputSectorSize)
            preallocate(fileDescriptor: output, byteCount: sectors * Int64(outputSectorSize))
        }

        let sectorsPerChunk = chunkSize / inputSectorSize
        let outBuffer = UnsafeMutableRawBufferPointer.allocate(byteCount: sectorsPerChunk * outputSectorSize, alignment: bufferAlignment)
        defer { outBuffer.deallocate() }
        var written: Int64 = 0
        var index = 0
        try withBuffer { inBuffer in
            let inChunk = UnsafeMutableRawBufferPointer(rebasing: inBuffer[0..<(sectorsPerChunk * inputSectorSize)])
            while true {
                if isCancelled() { throw CancellationError() }
                let count = try readFull(input, into: inChunk)
                if count == 0 { break }
                let sectors = (count + inputSectorSize - 1) / inputSectorSize
                if count % inputSectorSize != 0 {
                    let padEnd = sectors * inputSectorSize
                    _ = UnsafeMutableRawBufferPointer(rebasing: inChunk[count..<padEnd]).initializeMemory(as: UInt8.self, repeating: 0)
                }
                for s in 0..<sectors {
                    let inSector = UnsafeRawBufferPointer(rebasing: inChunk[(s * inputSectorSize)..<((s + 1) * inputSectorSize)])
                    let outSector = UnsafeMutableRawBufferPointer(rebasing: outBuffer[(s * outputSectorSize)..<((s + 1) * outputSectorSize)])
                    transform(index, inSector, outSector)
                    index += 1
                }
                let bytes = sectors * outputSectorSize
                try writeAll(output, UnsafeRawBufferPointer(rebasing: outBuffer[0..<bytes]), at: written, path: destination.path)
                written += Int64(bytes)
                if count < inChunk.count { break }
            }
        }
        guard fsync(output) == 0 else { throw posixError(path: destination.path) }
        return written
    }

    // MARK: - POSIX Helpers

    /// Opens a file read-only, uncached.
    static func openForReading(_ url: URL) throws -> Int32 {
        let fd = open(url.path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { throw posixError(path: url.path) }
        disableCaching(fileDescriptor: fd)
        return fd
    }

    /// Runs `body` with one page-aligned `chunkSize` buffer.
    static func withBuffer(_ body: (UnsafeMutableRawBufferPointer) throws -> Void) rethrows {
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: chunkSize, alignment: bufferAlignment)
        defer { buffer.deallocate() }
        try body(buffer)
    }

    /// Reads until `buffer` is full or the file ends. Returns the byte count; 0 at the end.
    static func readFull(_ fd: Int32, into buffer: UnsafeMutableRawBufferPointer) throws -> Int {
        var filled = 0
        while filled < buffer.count {
            let n = read(fd, buffer.baseAddress! + filled, buffer.count - filled)
            if n > 0 {
                filled += n
            } else if n == 0 {
                break
            } else if errno != EINTR {
                throw posixError(path: nil)
            }
        }
        return filled
    }

    /// Writes all of `bytes` at `offset`.
    static func writeAll(_ fd: Int32, _ bytes: UnsafeRawBufferPointer, at offset: Int64, path: String) throws {
        var done = 0
        while done < bytes.count {
            let n = pwrite(fd, bytes.baseAddress! + done, bytes.count - done, off_t(offset) + off_t(done))
            if n > 0 {
                done += n
            } else if n < 0 && errno != EINTR {
                throw posixError(path: path)
            }
        }
    }

    static func posixError(path: String?) -> Error {
        let code = POSIXErrorCode(rawValue: errno) ?? .EIO
        guard let path else { return POSIXError(code) }
        return NSError(domain: NSPOSIXErrorDomain, code: Int(code.rawValue), userInfo: [
            NSFilePathErrorKey: path,
            NSLocalizedDescriptionKey: "\(String(cString: strerror(code.rawValue))): \((path as NSString).lastPathComponent)",
        ])
    }
}
