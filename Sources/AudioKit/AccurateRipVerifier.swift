import AudioToolbox
import Foundation
import os

// MARK: - AccurateRip Disc Identity

/// A disc's AccurateRip identity, worked out from its table of contents, and where its
/// database entry lives.
///
/// Programmer's notes: `trackStarts` are the audio tracks' start sectors as the TOC gives
/// them (track 1 normally at 0) and `leadout` is the lead-out sector. id1 sums the starts and
/// the lead-out; id2 weights each by its track number (sector 0 counts as 1); the third part
/// is the old freedb/CDDB disc ID. The database is served over plain HTTP only.
public struct AccurateRipDiscID: Sendable, Equatable {
    /// Audio tracks on the disc.
    public let trackCount: Int
    /// The sum of the track starts and the lead-out.
    public let id1: UInt32
    /// The track-number-weighted sum (see the notes above).
    public let id2: UInt32
    /// The freedb/CDDB disc ID.
    public let cddb: UInt32

    /// Works out the identity from the audio tracks' start sectors and the lead-out sector.
    public init(trackStarts: [Int], leadout: Int) {
        trackCount = trackStarts.count
        var a: UInt32 = 0, b: UInt32 = 0
        for (i, start) in trackStarts.enumerated() {
            a &+= UInt32(truncatingIfNeeded: start)
            b &+= UInt32(truncatingIfNeeded: max(start, 1)) &* UInt32(i + 1)
        }
        a &+= UInt32(truncatingIfNeeded: leadout)
        b &+= UInt32(truncatingIfNeeded: max(leadout, 1)) &* UInt32(trackStarts.count + 1)
        id1 = a
        id2 = b
        func digitSum(_ n: Int) -> Int { var n = n, s = 0; while n > 0 { s += n % 10; n /= 10 }; return s }
        let n = trackStarts.reduce(0) { $0 + digitSum(($1 + 150) / 75) }
        let seconds = (leadout + 150) / 75 - ((trackStarts.first ?? 0) + 150) / 75
        cddb = UInt32((n % 255) << 24 | seconds << 8 | trackStarts.count)
    }

    /// The disc's entry in the AccurateRip database.
    public var url: URL {
        func hex(_ v: UInt32) -> String { String(v & 0xF, radix: 16) }
        let name = String(format: "dBAR-%03d-%08x-%08x-%08x.bin", trackCount, id1, id2, cddb)
        return URL(string: "http://www.accuraterip.com/accuraterip/\(hex(id1))/\(hex(id1 >> 4))/\(hex(id1 >> 8))/\(name)")!
    }
}

// MARK: - Results

/// How one track compared with the database.
public struct AccurateRipTrackResult: Sendable, Equatable {
    /// The track number.
    public let number: Int
    /// The track's AccurateRip v1 checksum at the drive offset found.
    public let crc: UInt32
    /// How many submitted rips have this checksum; 0 means none match.
    public let confidence: Int
    /// The highest confidence of any checksum submitted for this track.
    public let bestConfidence: Int
}

/// How a whole rip compared with AccurateRip.
public struct AccurateRipReport: Sendable, Equatable {
    /// Samples by which this drive's reads are shifted, as found by matching the database.
    public let driveOffset: Int
    /// Each track's result, in order.
    public let tracks: [AccurateRipTrackResult]
    /// True when every track matched at least one submitted rip.
    public var allAccurate: Bool { !tracks.isEmpty && tracks.allSatisfy { $0.confidence > 0 } }
}

// MARK: - Verifier

/// Checks a rip against AccurateRip.
///
/// Programmer's notes: macOS reads audio CDs without offset correction, so a track's checksum
/// is computed at every read offset within ±`offsetRange` samples and the offset where most
/// tracks match the database wins: that is the drive's read offset. For each track the samples
/// just outside it are taken from its neighbours (and are silence before the first track and
/// after the last), as a corrected rip would hold them. AccurateRip v1 sums each 32-bit stereo
/// sample times its 1-based position, leaving out the first five frames of the first track and
/// the last five of the last; that sum slides one sample in constant time, so all offsets cost
/// one pass, streamed through a small ring buffer (`SlidingCRCAccumulator`). Only v1 is
/// compared: v2 sums can't slide, and most database entries carry v1.
public enum AccurateRipVerifier {
    /// The widest drive read offset searched, in samples (five CD frames).
    public static let offsetRange = 2_940
    static let skip = 5 * 588

    /// Fetches the disc's entry; nil when the disc isn't in the database.
    public static func fetch(_ disc: AccurateRipDiscID) async throws -> Data? {
        let (data, response) = try await URLSession.shared.data(from: disc.url)
        if let http = response as? HTTPURLResponse, http.statusCode == 404 { return nil }
        return data
    }

    /// Each track's submitted checksums with their confidence, from all of the entry's chunks.
    static func parse(_ data: Data, trackCount: Int) -> [[(confidence: Int, crc: UInt32)]] {
        var result = Array(repeating: [(confidence: Int, crc: UInt32)](), count: trackCount)
        let bytes = [UInt8](data)
        func le32(_ at: Int) -> UInt32 {
            UInt32(bytes[at]) | UInt32(bytes[at + 1]) << 8 | UInt32(bytes[at + 2]) << 16 | UInt32(bytes[at + 3]) << 24
        }
        var at = 0
        while at + 13 <= bytes.count {
            let count = Int(bytes[at])
            at += 13
            guard count == trackCount, at + count * 9 <= bytes.count else { break }
            for t in 0..<count {
                result[t].append((Int(bytes[at]), le32(at + 1)))
                at += 9
            }
        }
        return result
    }

    /// Compares ripped tracks (in disc order, every track of the disc) with an entry.
    public static func verify(files: [URL], database: Data) throws -> AccurateRipReport {
        let range = offsetRange
        let entries = parse(database, trackCount: files.count)
        // Each track is streamed once, between the end of the one before and the start of the
        // one after; nothing holds a whole track.
        var crcs: [[UInt32]] = []
        var before: [UInt32] = []
        for t in 0..<files.count {
            var sums = SlidingCRCAccumulator(isFirst: t == 0, isLast: t == files.count - 1, range: range)
            for _ in 0..<(range - before.count) { sums.push(0) }
            for sample in before { sums.push(sample) }
            try forEachSampleChunk(files[t]) { chunk in
                for sample in chunk { sums.push(sample) }
            }
            before = sums.lastPushed(min(range, sums.position - range))
            let after = t + 1 < files.count ? try readSamples(files[t + 1], limit: range) : []
            for sample in after { sums.push(sample) }
            for _ in 0..<(range - after.count) { sums.push(0) }
            crcs.append(sums.finish())
        }
        // The offset where most tracks match wins; offset 0 wins ties.
        var bestOffset = 0, bestScore = -1
        for index in 0...(2 * range) {
            let score = (0..<files.count).filter { t in entries[t].contains { $0.crc == crcs[t][index] && $0.confidence > 0 } }.count
            let offset = index - range
            if score > bestScore || (score == bestScore && abs(offset) < abs(bestOffset)) {
                bestScore = score
                bestOffset = offset
            }
        }
        let index = bestOffset + range
        let tracks = (0..<files.count).map { t -> AccurateRipTrackResult in
            let crc = crcs[t][index]
            return AccurateRipTrackResult(
                number: t + 1, crc: crc,
                confidence: entries[t].filter { $0.crc == crc }.map(\.confidence).max() ?? 0,
                bestConfidence: entries[t].map(\.confidence).max() ?? 0)
        }
        return AccurateRipReport(driveOffset: bestOffset, tracks: tracks)
    }

    // MARK: - Checking a Finished Rip

    /// What checking a rip found.
    public enum Outcome: Sendable, Equatable {
        /// The rip was compared; see the report.
        case checked(AccurateRipReport)
        /// The disc has no AccurateRip entry.
        case notInDatabase
        /// The check couldn't run; the message says why.
        case failed(String)
    }

    /// Fetches the entry and compares the rip, for the ripper's own queue. Never call it on the
    /// main thread or from inside a task.
    public static func checkBlocking(files: [URL], disc: AccurateRipDiscID) -> Outcome {
        let done = DispatchSemaphore(value: 0)
        let box = OutcomeBox()
        Task {
            do {
                if let data = try await fetch(disc) {
                    box.set(.checked(try verify(files: files, database: data)))
                } else {
                    box.set(.notInDatabase)
                }
            } catch {
                box.set(.failed(error.localizedDescription))
            }
            done.signal()
        }
        done.wait()
        return box.value
    }
}

/// Carries `checkBlocking`'s outcome out of its task.
final class OutcomeBox: Sendable {
    private let state = OSAllocatedUnfairLock<AccurateRipVerifier.Outcome>(initialState: .failed("No result"))
    func set(_ value: AccurateRipVerifier.Outcome) { state.withLock { $0 = value } }
    var value: AccurateRipVerifier.Outcome { state.withLock { $0 } }
}
