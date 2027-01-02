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
        let copies = unfinished(named: imageURL).filter { $0.map.totalBytes == totalBytes }
        // A blank image is used again only when no copy with something in it is this disc's.
        for copy in copies.filter({ $0.map.bytes(.finished) > 0 }) + copies.filter({ $0.map.bytes(.finished) == 0 }) {
            try Task.checkCancellation()
            if try await isCopy(of: source, image: copy.image, map: copy.map) {
                return RescueDestination(imageURL: copy.image, resuming: copy.map)
            }
        }
        let path = FreeFileName.first(for: imageURL.path) { path in
            FreeFileName.isTaken(path) || FreeFileName.isTaken(mapURL(of: URL(fileURLWithPath: path)).path)
        }
        return RescueDestination(imageURL: URL(fileURLWithPath: path), resuming: nil)
    }

    /// The unfinished copies under the name `imageURL`, with or without a number, lowest number
    /// first. Which disc each came from isn't checked.
    public static func unfinishedCopies(named imageURL: URL) -> [URL] {
        unfinished(named: imageURL).map(\.image)
    }

    private static func mapURL(of image: URL) -> URL { image.appendingPathExtension("map") }

    /// Every image and map under the name `imageURL`, or a numbered one, with sectors left to read.
    /// All the numbers in the folder are looked at, since an earlier name may have become free.
    private static func unfinished(named imageURL: URL) -> [(image: URL, map: RescueMap)] {
        let folder = imageURL.deletingLastPathComponent()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let numbers = names.filter { $0.hasSuffix(".map") }
            .compactMap { FreeFileName.number(of: String($0.dropLast(4)), in: imageURL.lastPathComponent) }
        return Set(numbers).sorted()
            .compactMap { number in
                let image = URL(fileURLWithPath: FreeFileName.numbered(imageURL.path, number))
                return unfinishedMap(of: image).map { (image, $0) }
            }
    }

    /// The map beside `image`, when sectors are left to read and the image holds all it lists as
    /// copied. ddrescue makes the image only as long as what it has copied.
    private static func unfinishedMap(of image: URL) -> RescueMap? {
        guard let text = try? String(contentsOf: mapURL(of: image), encoding: .utf8),
              let map = RescueMap.parse(mapfile: text), map.bytes(.finished) < map.totalBytes,
              let attributes = try? FileManager.default.attributesOfItem(atPath: image.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let size = (attributes[.size] as? NSNumber)?.int64Value,
              size >= map.blocks(.finished).last?.end ?? 0, size <= map.totalBytes else { return nil }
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
        // Whole sectors only: ddrescue can stop in the middle of one.
        let copied = map.blocks(.finished).compactMap { block -> Range<Int64>? in
            let first = (block.position + sectorSize - 1) / sectorSize, end = block.end / sectorSize
            return first < end ? first..<end : nil
        }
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
