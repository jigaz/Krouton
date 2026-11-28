import Foundation

/// Shared protocol for sequential optical items (Audio tracks or Data staged entries)
/// that support manual disc breaks and automatic capacity-based multi-disc spanning.
public protocol DiscBreakableItem: Identifiable, Sendable {
    /// True when the user put a manual disc break before this item.
    var startsNewDisc: Bool { get set }
}

extension StagedFileEntry: DiscBreakableItem {}

// MARK: - Manual Disc Breaks

extension Array where Element: Identifiable {
    /// Returns true when `itemID` is a non-first item eligible for a manual disc break.
    public func canToggleManualDiscBreak(before itemID: Element.ID) -> Bool {
        guard let idx = firstIndex(where: { $0.id == itemID }) else { return false }
        return idx > 0
    }
}

extension Array where Element: DiscBreakableItem {
    /// Toggles a manual disc break before `itemID` (no-op for index 0). Returns whether a break is
    /// now there.
    @discardableResult
    public mutating func toggleManualDiscBreak(before itemID: Element.ID) -> Bool {
        guard canToggleManualDiscBreak(before: itemID),
              let idx = firstIndex(where: { $0.id == itemID }) else { return false }
        self[idx].startsNewDisc.toggle()
        return self[idx].startsNewDisc
    }
}
