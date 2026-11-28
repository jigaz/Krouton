import CoreGraphics
import Dispatch
import Foundation
import os

// MARK: - Render Cache

/// The last few rendered label backgrounds, least recently used first, within a byte budget.
/// An image bigger than the whole budget (a 1,200 dpi print render) isn't kept at all, and
/// every cache empties when macOS reports memory pressure or the label workspace closes.
final class LabelRenderCache<Key: Hashable & Sendable>: Sendable {
    private struct Entry: Sendable {
        let key: Key
        let image: CGImage
        let bytes: Int
    }

    private let entries = OSAllocatedUnfairLock<[Entry]>(initialState: [])
    private let maxEntries: Int
    private let maxBytes: Int

    init(maxEntries: Int, maxBytes: Int) {
        self.maxEntries = maxEntries
        self.maxBytes = maxBytes
        LabelRenderMemory.register { [weak self] in self?.removeAll() }
    }

    /// The image for `key`, now the most recently used, or nil.
    func image(for key: Key) -> CGImage? {
        entries.withLock { list in
            guard let index = list.firstIndex(where: { $0.key == key }) else { return nil }
            let entry = list.remove(at: index)
            list.append(entry)
            return entry.image
        }
    }

    /// Keeps `image` for `key`, dropping the least recently used beyond the limits.
    func insert(_ image: CGImage, for key: Key) {
        let bytes = image.bytesPerRow * image.height
        let maxEntries = self.maxEntries, maxBytes = self.maxBytes
        guard bytes <= maxBytes else { return }
        entries.withLock { list in
            list.removeAll { $0.key == key }
            list.append(Entry(key: key, image: image, bytes: bytes))
            var total = list.reduce(0) { $0 + $1.bytes }
            while list.count > maxEntries || total > maxBytes {
                total -= list.removeFirst().bytes
            }
        }
    }

    func removeAll() {
        entries.withLock { $0.removeAll() }
    }

    /// How many images are kept, and their bytes.
    var usage: (count: Int, bytes: Int) {
        entries.withLock { list in (list.count, list.reduce(0) { $0 + $1.bytes }) }
    }
}

// MARK: - Memory Pressure

/// Empties every label render cache on request, or when the system asks for memory back
/// (a dispatch memory-pressure source, warning or critical).
enum LabelRenderMemory {
    private static let purges = OSAllocatedUnfairLock<[@Sendable () -> Void]>(initialState: [])
    /// The memory-pressure source, held for the life of the process. Dispatch sources aren't
    /// marked `Sendable`; the lock (as for the Core Image contexts) only keeps it alive.
    private static let watcher = OSAllocatedUnfairLock(uncheckedState: makeWatcher())

    static func register(_ purge: @escaping @Sendable () -> Void) {
        _ = watcher
        purges.withLock { $0.append(purge) }
    }

    static func purgeAll() {
        let all = purges.withLock { $0 }
        for purge in all { purge() }
    }

    private static func makeWatcher() -> any DispatchSourceMemoryPressure {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .global(qos: .utility))
        source.setEventHandler { LabelRenderMemory.purgeAll() }
        source.activate()
        return source
    }
}

// MARK: - Giving Memory Back

extension LabelGeometry {
    /// Drops every cached background render (kaleidoscope, gradients, Panorama Planet). The
    /// label workspace calls this when it closes; the next preview renders again.
    public static func purgeRenderCaches() {
        LabelRenderMemory.purgeAll()
    }
}
