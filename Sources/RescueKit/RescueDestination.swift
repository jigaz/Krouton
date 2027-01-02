import Foundation
import OpticalCore

// MARK: - Where a Disc Copy Goes

/// The image a disc copy writes, chosen so that nothing already saved is written over:
///
/// - A name with no image and no mapfile is used for a new copy.
/// - An unfinished copy is carried on only when the disc in the drive is the one it came from:
///   sectors the map lists as copied are read again and compared with the image.
/// - Anything else there is left alone (a finished image, another disc's, an image without a
///   map), and the next name is tried: "Name.iso", "Name 2.iso", "Name 3.iso"…
public struct RescueDestination: Sendable, Equatable {
    /// The image to write.
    public let imageURL: URL
    /// The map of the unfinished copy to carry on, or nil for a new copy.
    public let resuming: RescueMap?

    /// The image's mapfile, beside it.
    public var mapURL: URL { Self.mapURL(of: imageURL) }

    // MARK: - Choosing

    /// Where to copy the disc in `source`, of `totalBytes`, when `imageURL` is the name asked for.
    /// Throws `SectorReadError.driveFailed` when the drive stops answering, and
    /// `CancellationError` when the task is canceled. Writes nothing.
    public static func choose(named imageURL: URL, source: any SectorSource, totalBytes: Int64) async throws -> RescueDestination {
        var number = 1
        while true {
            try Task.checkCancellation()
            let image = URL(fileURLWithPath: FreeFileName.numbered(imageURL.path, number))
            if !FreeFileName.isTaken(image.path), !FreeFileName.isTaken(mapURL(of: image).path) {
                return RescueDestination(imageURL: image, resuming: nil)
            }
            if let map = unfinishedMap(of: image, totalBytes: totalBytes),
               try await isCopy(of: source, image: image, map: map) {
                return RescueDestination(imageURL: image, resuming: map)
            }
            number += 1
        }
    }

    private static func mapURL(of image: URL) -> URL { image.appendingPathExtension("map") }

    /// The map beside `image`, when both are of a disc of `totalBytes` with something left to read.
    private static func unfinishedMap(of image: URL, totalBytes: Int64) -> RescueMap? {
        guard let text = try? String(contentsOf: mapURL(of: image), encoding: .utf8),
              let map = RescueMap.parse(mapfile: text),
              map.totalBytes == totalBytes, map.bytes(.finished) < totalBytes,
              let attributes = try? FileManager.default.attributesOfItem(atPath: image.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              (attributes[.size] as? NSNumber)?.int64Value == totalBytes else { return nil }
        return map
    }

    // MARK: - Is It the Same Disc?

    /// The start of a disc, in sectors, where its name, dates and folders usually are.
    private static let headSectors: Int64 = 320
    /// Sectors per read while comparing the start.
    private static let clusterSectors: Int64 = 32
    /// How many places further in are looked at in the image, and how many of those that aren't
    /// blank are compared with the disc.
    private static let placesLookedAt: Int64 = 256, placesCompared = 16
    /// Failed reads, in the start and again further in, after which that part is given up: on a
    /// damaged disc each can take many seconds.
    private static let failedReadLimit = 5

    /// Whether `image` is an unfinished copy of the disc in `source`. One sector that differs
    /// means another disc, and at least one that isn't blank has to match.
    private static func isCopy(of source: any SectorSource, image: URL, map: RescueMap) async throws -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: image) else { return false }
        defer { try? handle.close() }
        guard map.bytes(.finished) > 0 else { return try isBlank(handle, sectors: map.totalBytes / sectorSize) }

        var matched = false
        for part in try partsToCompare(handle, map: map) {
            var failedReads = 0
            for range in part where failedReads < failedReadLimit {
                try Task.checkCancellation()
                let saved = try bytes(handle, range)
                guard saved.contains(where: { $0 != 0 }) else { continue }
                do {
                    guard try await source.read(lba: range.lowerBound, count: range.count) == saved else { return false }
                    matched = true
                } catch SectorReadError.unreadable {
                    failedReads += 1
                }
            }
        }
        return matched
    }

    /// What to compare: the copied part of the disc's start, then single copied sectors spread
    /// over the rest that aren't blank in the image.
    private static func partsToCompare(_ handle: FileHandle, map: RescueMap) throws -> [[Range<Int64>]] {
        let copied = map.blocks(.finished).map { ($0.position / sectorSize)..<($0.end / sectorSize) }
        var head: [Range<Int64>] = []
        for range in copied {
            let end = min(range.upperBound, headSectors)
            for lba in stride(from: range.lowerBound, to: end, by: Int(clusterSectors)) {
                head.append(lba..<min(lba + clusterSectors, end))
            }
        }
        let rest = copied.map { $0.clamped(to: headSectors..<max(headSectors, $0.upperBound)) }.filter { !$0.isEmpty }
        let count = rest.reduce(Int64(0)) { $0 + Int64($1.count) }
        var written: [Range<Int64>] = []
        for place in 0..<min(placesLookedAt, count) {
            var offset = place * count / min(placesLookedAt, count)
            guard let range = rest.first(where: { range in
                if offset < Int64(range.count) { return true }
                offset -= Int64(range.count)
                return false
            }) else { continue }
            let lba = range.lowerBound + offset
            if try bytes(handle, lba..<(lba + 1)).contains(where: { $0 != 0 }) { written.append(lba..<(lba + 1)) }
        }
        let step = max(1, (written.count + placesCompared - 1) / placesCompared)
        return [head, stride(from: 0, to: written.count, by: step).map { written[$0] }]
    }

    /// Whether an image whose map lists nothing as copied is blank where it was looked at, so
    /// using it again loses nothing.
    private static func isBlank(_ handle: FileHandle, sectors: Int64) throws -> Bool {
        let head = min(headSectors, sectors)
        if try bytes(handle, 0..<head).contains(where: { $0 != 0 }) { return false }
        for place in 0..<placesLookedAt {
            let lba = place * sectors / placesLookedAt
            if try bytes(handle, lba..<min(lba + 1, sectors)).contains(where: { $0 != 0 }) { return false }
        }
        return true
    }

    private static let sectorSize = Int64(DataSector.size)

    /// The image's bytes for `range`, a range of sectors.
    private static func bytes(_ handle: FileHandle, _ range: Range<Int64>) throws -> [UInt8] {
        try handle.seek(toOffset: UInt64(range.lowerBound * sectorSize))
        return [UInt8](try handle.read(upToCount: range.count * DataSector.size) ?? Data())
    }
}
