import Foundation
import os

// MARK: - Render Memory

/// Every label render cache, so they can be emptied together: by the app's memory-pressure
/// handler (`MemoryPressureRelief`) and when the label workspace closes.
enum LabelRenderMemory {
    private static let purges = OSAllocatedUnfairLock<[@Sendable () -> Void]>(initialState: [])

    static func register(_ purge: @escaping @Sendable () -> Void) {
        purges.withLock { $0.append(purge) }
    }

    static func purgeAll() {
        let all = purges.withLock { $0 }
        for purge in all { purge() }
    }
}
