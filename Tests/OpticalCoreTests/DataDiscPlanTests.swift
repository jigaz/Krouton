#if canImport(XCTest)
import XCTest
#endif
import Foundation
import OpticalCore

/// Pins the data workspace's disc plan (`DiscPlanner(dataMedium:)`, formerly
/// `ManualDiscBreaks.planDataDiscs`), its manual-break helpers and its per-disc labels.
final class DataDiscPlanTests: XCTestCase {
    private func entry(_ name: String, _ bytes: Int64) -> StagedFileEntry {
        StagedFileEntry(url: URL(fileURLWithPath: "/tmp/" + name), name: name, isDirectory: false,
                        byteSize: bytes, itemCount: 1, posixPermissions: "0644", modifiedDate: Date(timeIntervalSince1970: 0))
    }

    private func names(_ plan: DiscPlan<StagedFileEntry>) -> [[String]] {
        plan.discs.map { $0.items.map(\.name) }
    }

    func testEntriesCostTheirSectorsAndSpillOntoTheNextDisc() {
        let a = entry("a.bin", 450_000_000), b = entry("b.bin", 450_000_000)
        let plan = DiscPlanner<StagedFileEntry>(dataMedium: .cd80Min700MB).plan([a, b])
        XCTAssertEqual(names(plan), [["a.bin"], ["b.bin"]])
        XCTAssertEqual(plan.discs.map(\.usedUnits), [219_727, 219_727])
        XCTAssertEqual(plan.discs.map(\.capacityUnits), [358_800, 358_800])
        XCTAssertEqual(plan.discs[1].startedBecause, .capacity)
        XCTAssertTrue(plan.isBurnable)
    }

    func testAFullDiscTakesExactlyItsSectorsAndAnEmptyFileCostsOne() {
        let full = entry("full.bin", 358_800 * 2048), empty = entry("empty.txt", 0)
        let plan = DiscPlanner<StagedFileEntry>(dataMedium: .cd80Min700MB).plan([full, empty])
        XCTAssertEqual(names(plan), [["full.bin"], ["empty.txt"]])
        XCTAssertEqual(plan.discs.map(\.usedUnits), [358_800, 1])
    }

    func testSmallEntriesShareADiscOnDVD() {
        let plan = DiscPlanner<StagedFileEntry>(dataMedium: .dvd5Single)
            .plan([entry("a", 4096), entry("b", 4097), entry("c", 1)])
        XCTAssertEqual(names(plan), [["a", "b", "c"]])
        XCTAssertEqual(plan.discs[0].usedUnits, 2 + 3 + 1)
    }

    func testAnEntryLargerThanTheDiscIsReported() {
        let big = entry("big.iso", 800_000_000)
        let plan = DiscPlanner<StagedFileEntry>(dataMedium: .cd80Min700MB).plan([big])
        XCTAssertEqual(plan.issues, [.itemExceedsDisc(id: big.id, units: 390_625, capacity: 358_800)])
        XCTAssertFalse(plan.isBurnable)
    }

    func testAManualBreakStartsADiscAndTogglesOff() {
        var entries = [entry("a.txt", 4096), entry("b.txt", 4096)]
        let firstID = entries[0].id, secondID = entries[1].id
        XCTAssertFalse(entries.canToggleManualDiscBreak(before: firstID))
        let firstToggled = entries.toggleManualDiscBreak(before: firstID)
        XCTAssertFalse(firstToggled)
        XCTAssertTrue(entries.canToggleManualDiscBreak(before: secondID))

        let breakAdded = entries.toggleManualDiscBreak(before: secondID)
        XCTAssertTrue(breakAdded)
        let split = DiscPlanner<StagedFileEntry>(dataMedium: .dvd5Single).plan(entries)
        XCTAssertEqual(names(split), [["a.txt"], ["b.txt"]])
        XCTAssertEqual(split.discs[1].startedBecause, .manual)

        let breakKept = entries.toggleManualDiscBreak(before: secondID)
        XCTAssertFalse(breakKept)
        XCTAssertEqual(names(DiscPlanner<StagedFileEntry>(dataMedium: .dvd5Single).plan(entries)), [["a.txt", "b.txt"]])
    }

    func testAnUnknownItemCannotTakeABreak() {
        var entries = [entry("a.txt", 1)]
        XCTAssertFalse(entries.canToggleManualDiscBreak(before: UUID()))
        let toggled = entries.toggleManualDiscBreak(before: UUID())
        XCTAssertFalse(toggled)
    }

    func testWorkspaceVolumeLabels() {
        func label(_ base: String, _ custom: String?, _ number: Int, _ total: Int) -> String {
            DiscVolumeMetadata.resolvedVolumeLabel(baseTitle: base, customTitle: custom, discNumber: number, totalDiscs: total)
        }
        XCTAssertEqual(label("Summer Mix", nil, 1, 1), "Summer Mix")
        XCTAssertEqual(label("Summer Mix", nil, 2, 3), "Summer Mix_D02")
        XCTAssertEqual(label("  ", nil, 1, 2), "KROUTON_DISC_D01")
        XCTAssertEqual(label("Summer Mix", "  Bonus ", 2, 2), "Bonus")
        XCTAssertEqual(label("Summer Mix", "   ", 2, 2), "Summer Mix_D02")
        XCTAssertEqual(DiscVolumeMetadata.resolvedVolumeLabel(baseTitle: "", customTitle: nil, discNumber: 1,
                                                             totalDiscs: 1, fallback: "AUDIO_CD"), "AUDIO_CD")
    }
}
