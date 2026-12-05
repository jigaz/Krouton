import Foundation

// MARK: - BurnJournal

/// One phase change of one burn, as a line of `burn-journal.jsonl`.
public struct BurnJournalRecord: Codable, Sendable, Equatable {
    /// The burn's phase. `succeeded`, `failed` and `canceled` end a job.
    public enum Phase: String, Codable, Sendable {
        case started, writingLeadIn, writingData, closing, verifying
        case succeeded, failed
        /// Saved as "cancelled", the spelling existing journals hold.
        case canceled = "cancelled"

        public var isTerminal: Bool { self == .succeeded || self == .failed || self == .canceled }
    }
    /// The burn this record belongs to; every phase of one burn has the same ID.
    public var jobID: UUID
    /// When the phase started.
    public var at: Date
    /// The phase.
    public var phase: Phase
    /// The drive, such as "ASUS SBW-06D5H-U".
    public var deviceName: String
    /// The disc, such as "CD-R, 97m15s05f".
    public var mediaDescription: String
    /// The project being burned (for a queue burn, the volume label).
    public var projectTitle: String
    /// On failure, what went wrong (for example the decoded sense code).
    public var detail: String?
    /// True for a disc that can be erased and reused.
    public var isRewritable: Bool

    public init(jobID: UUID, at: Date = Date(), phase: Phase, deviceName: String,
                mediaDescription: String, projectTitle: String, detail: String? = nil,
                isRewritable: Bool = false) {
        self.jobID = jobID
        self.at = at
        self.phase = phase
        self.deviceName = deviceName
        self.mediaDescription = mediaDescription
        self.projectTitle = projectTitle
        self.detail = detail
        self.isRewritable = isRewritable
    }
}

// MARK: - Journal File

/// An append-only, fsynced record of burn phases. After an unclean exit it tells which disc was
/// mid-burn.
public actor BurnJournal {
    private let url: URL

    /// Keeps the journal in `directory`.
    public init(directory: URL) {
        url = directory.appendingPathComponent("burn-journal.jsonl")
    }

    /// One JSON object per line, flushed to disk before returning. Phase changes
    /// are rare (a handful per burn), so the fsync cost does not matter.
    public func append(_ record: BurnJournalRecord) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var line = try encoder.encode(record)
        line.append(0x0A)
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        let end = try handle.seekToEnd()
        // A crash mid-write leaves a last line without its newline; this record must not join
        // it, or both fail to decode and the record is lost (as in BurnKit's BurnEventJournal).
        if end > 0 {
            try handle.seek(toOffset: end - 1)
            if try handle.read(upToCount: 1) != Data([0x0A]) { line.insert(0x0A, at: 0) }
            try handle.seekToEnd()
        }
        try handle.write(contentsOf: line)
        try handle.synchronize()
    }

    /// Jobs whose last record is not terminal: the app died mid-burn. Show these at
    /// launch ("The disc in <device> for <project> was not finished and is
    /// probably unusable"), then call `acknowledge`.
    public func interruptedJobs() -> [BurnJournalRecord] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var last: [UUID: BurnJournalRecord] = [:]
        // A torn final line (power loss mid-write) fails to decode and is skipped.
        for line in text.split(separator: "\n") {
            if let record = try? decoder.decode(BurnJournalRecord.self, from: Data(line.utf8)) {
                last[record.jobID] = record
            }
        }
        return last.values.filter { !$0.phase.isTerminal }.sorted { $0.at < $1.at }
    }

    /// Deletes the journal (Settings › Storage & Reset). Only call it while nothing is burning.
    public func clear() throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }

    /// The journal's size on disk.
    public func bytesOnDisk() -> Int64 {
        // Not `url.resourceValues`: a URL caches those, so a size read before `clear()` would stay.
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }

    /// Records each job as failed ("Krouton exited before this burn finished"), so it isn't
    /// reported again.
    public func acknowledge(_ jobs: [BurnJournalRecord]) throws {
        for job in jobs {
            var closed = job
            closed.at = Date()
            closed.phase = .failed
            closed.detail = "Krouton exited before this burn finished"
            try append(closed)
        }
    }
}
