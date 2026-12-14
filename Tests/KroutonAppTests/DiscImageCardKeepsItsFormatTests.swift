import Foundation
import OpticalCore
import XCTest
@testable import KroutonApp

/// A Disc Image File card builds a large-file UDF image for minutes. Whether the finished file is
/// saved as it is, or put inside another image, follows the format planned when the card's turn
/// started, not the one the sidebar shows once the build is done.
@MainActor
final class DiscImageCardKeepsItsFormatTests: XCTestCase {
    func testTheFormatIsPlannedWhenTheCardsTurnStarts() throws {
        let store = StateStore()
        store.isHydratingPreferences = true
        store.selectedCategory = .burn
        store.selectedTaskID = FormatID.dataUDFModern.rawValue
        let jobs = DiscImageSet.jobs(cardPath: "/tmp/krouton-image-card.iso", volumeLabels: [])

        let planned = store.plannedImageDiscs(for: jobs)
        XCTAssertNil(planned.failure)
        let disc = try XCTUnwrap(planned.discs.first)

        // While the image is built, the person opens another data format.
        store.selectedTaskID = FormatID.dataHybrid.rawValue

        XCTAssertEqual(disc.format.formatID, .dataUDFModern)
        XCTAssertTrue(StateStore.arrivesAsFinishedImage(disc.format))
        XCTAssertFalse(StateStore.arrivesAsFinishedImage(store.currentBurnFormat))
    }

    func testOnlyKroutonsOwnImageWritersArriveFinished() {
        XCTAssertTrue(StateStore.arrivesAsFinishedImage(BurnFormatChoice(support: .dataDisc, formatID: .macos9HFS)))
        XCTAssertTrue(StateStore.arrivesAsFinishedImage(BurnFormatChoice(support: .dataDisc, formatID: .dvdVideo)))
        XCTAssertFalse(StateStore.arrivesAsFinishedImage(BurnFormatChoice(support: .dataDisc, formatID: .dataHybrid)))
        XCTAssertFalse(StateStore.arrivesAsFinishedImage(BurnFormatChoice(support: nil, formatID: nil)))
    }
}
