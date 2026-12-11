import Foundation

// MARK: - Data Workspace Discs

extension DiscPlanner where Item == StagedFileEntry {
    /// The planner for the data workspace's staged entries on `medium`: each entry costs its
    /// 2048-byte sectors, and a manual break on an entry starts a new disc. Disc 2 and later appear
    /// when the sectors exceed the medium, and disappear again when items are removed.
    ///
    /// The burn-set sheet plans differently (`BurnSetPlanner` in BurnKit): it expands folders to
    /// their files and reserves room for each disc's manifests.
    public init(dataMedium medium: SpanningDiscMedium) {
        let capacity = DiscCapacity(units: max(1, medium.maxDataSectors2048))
        self.init(
            capacity: capacity,
            startsNewDisc: { $0.startsNewDisc }
        ) { entry, _ in
            ItemCost(units: max(1, entry.dataSectorCount), isExact: true)
        }
    }
}
