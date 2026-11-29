import Foundation

// MARK: - Title VOB Files as One Run of Sectors

/// One title VOB file and its size in whole sectors.
struct DVDVideoVOBFile: Sendable, Equatable {
    let url: URL
    let sectors: UInt32
}

/// The bytes of one VOB file that hold part of a sector range (`end` exclusive).
struct DVDVideoVOBPiece: Sendable, Equatable {
    let url: URL
    let start: Int64
    let end: Int64
}

/// How many packs of each kind a sector range holds.
struct DVDVideoPackCounts: Sendable, Equatable {
    var navigation: Int64 = 0
    var video: Int64 = 0
    var padding: Int64 = 0
    /// Audio and subpictures: what the shrink copies unchanged.
    var other: Int64 = 0

    mutating func add(_ kind: DVDVideoPackKind) {
        switch kind {
        case .navigation: navigation += 1
        case .video: video += 1
        case .padding, .notAPack: padding += 1
        case .other: other += 1
        }
    }
}

/// The title VOBs (`VTS_xx_1…9.VOB`) of one title set, read as the one run of sectors the IFO
/// addresses. Everything is read in pieces of `chunkSectors`, never a whole file at once.
struct DVDVideoVOBSet: Sendable, Equatable {
    static let chunkSectors = 512
    let files: [DVDVideoVOBFile]

    // periphery:ignore - used by tests to build a set without files on disk.
    init(files: [DVDVideoVOBFile]) {
        self.files = files
    }

    /// The files at `urls`, in that order.
    init(urls: [URL]) throws {
        files = try urls.map { url in
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            return DVDVideoVOBFile(url: url, sectors: UInt32(size / DVDVideoIFORelinker.sectorBytes))
        }
    }

    var sectorCount: UInt32 { files.reduce(0) { $0 + $1.sectors } }

    /// The pieces of each file that hold sectors `first...last`.
    func pieces(first: UInt32, last: UInt32) -> [DVDVideoVOBPiece] {
        var result: [DVDVideoVOBPiece] = []
        var fileStart: UInt32 = 0
        let sector = Int64(DVDVideoIFORelinker.sectorBytes)
        for file in files {
            let fileEnd = fileStart + file.sectors
            let from = max(first, fileStart)
            let to = min(last + 1, fileEnd)
            if from < to {
                result.append(DVDVideoVOBPiece(url: file.url, start: Int64(from - fileStart) * sector,
                                               end: Int64(to - fileStart) * sector))
            }
            fileStart = fileEnd
        }
        return result
    }

    /// An ffmpeg input that reads exactly sectors `first...last`: ffmpeg's `subfile` protocol
    /// for each piece, joined with `concat` when the range crosses files. Nil when a path has a
    /// character those protocols use as a separator.
    func ffmpegInput(first: UInt32, last: UInt32) -> String? {
        let parts = pieces(first: first, last: last)
        guard !parts.isEmpty, parts.allSatisfy({ !$0.url.path.contains("|") && !$0.url.path.contains(",,") }) else {
            return nil
        }
        let inputs = parts.map { "subfile,,start,\($0.start),end,\($0.end),,:\($0.url.path)" }
        return inputs.count == 1 ? inputs[0] : "concat:" + inputs.joined(separator: "|")
    }

    /// Counts the packs in sectors `first...last` by kind.
    func countPacks(first: UInt32, last: UInt32) throws -> DVDVideoPackCounts {
        var counts = DVDVideoPackCounts()
        for piece in pieces(first: first, last: last) {
            try Self.forEachChunk(of: piece.url, from: piece.start, to: piece.end) { bytes in
                var offset = 0
                while offset + DVDVideoIFORelinker.sectorBytes <= bytes.count {
                    counts.add(DVDVideoIFORelinker.packKind(bytes, at: offset))
                    offset += DVDVideoIFORelinker.sectorBytes
                }
            }
        }
        return counts
    }

    // MARK: - Reading in Pieces

    /// Calls `body` with bytes `start..<end` of the file at `url`, in whole sectors of at most
    /// `chunkSectors` at a time.
    static func forEachChunk(of url: URL, from start: Int64, to end: Int64, _ body: ([UInt8]) throws -> Void) throws {
        guard end > start else { return }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(start))
        let sector = DVDVideoIFORelinker.sectorBytes
        var remaining = end - start
        var pending: [UInt8] = []
        while remaining > 0 {
            let want = Int(min(remaining, Int64(chunkSectors * sector)))
            // The pool frees each read's buffer before the next one (threads without a pool of
            // their own would keep every chunk until the whole cell is read).
            let data: Data = try autoreleasepool {
                guard let data = try handle.read(upToCount: want), !data.isEmpty else {
                    throw CocoaError(.fileReadUnknown, userInfo: [NSFilePathErrorKey: url.path])
                }
                return data
            }
            remaining -= Int64(data.count)
            pending.append(contentsOf: data)
            let whole = pending.count - pending.count % sector
            guard whole > 0 else { continue }
            if whole == pending.count {
                try body(pending)
                pending.removeAll(keepingCapacity: true)
            } else {
                try body(Array(pending[0..<whole]))
                pending.removeFirst(whole)
            }
        }
    }
}

// MARK: - Writing Title VOBs

/// Writes a title set's new title VOBs, `VTS_xx_1.VOB` first, starting the next file when one
/// reaches the 1 GiB - 32 KiB a VOB file may hold.
final class DVDVideoVOBSetWriter {
    private let directory: URL
    private let prefix: String
    private let vts: Int
    private let maxFileBytes: Int
    private var handle: FileHandle?
    private var fileIndex = 0
    private var bytesInFile = 0
    /// Sectors written so far: where the next cell starts.
    private(set) var sectorsWritten: UInt32 = 0

    init(directory: URL, prefix: String, vts: Int, maxFileBytes: Int = DVDVideoIFORelinker.maxSingleVOBBytes) {
        self.directory = directory
        self.prefix = prefix
        self.vts = vts
        self.maxFileBytes = maxFileBytes
    }

    /// Appends whole sectors.
    func append(_ bytes: [UInt8]) throws {
        var offset = 0
        while offset < bytes.count {
            if handle == nil || bytesInFile >= maxFileBytes { try openNextFile() }
            let count = min(bytes.count - offset, maxFileBytes - bytesInFile)
            try handle?.write(contentsOf: Data(bytes[offset..<offset + count]))
            bytesInFile += count
            offset += count
        }
        sectorsWritten += UInt32(bytes.count / DVDVideoIFORelinker.sectorBytes)
    }

    func close() throws {
        try handle?.close()
        handle = nil
    }

    private func openNextFile() throws {
        try handle?.close()
        fileIndex += 1
        guard fileIndex <= 9 else {
            throw VideoShrinkError.unsupportedTitleSet(vts: vts, reason: "its video needs more than nine VOB files")
        }
        let url = directory.appendingPathComponent("\(prefix)_\(fileIndex).VOB")
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
        handle = try FileHandle(forWritingTo: url)
        bytesInFile = 0
    }
}
