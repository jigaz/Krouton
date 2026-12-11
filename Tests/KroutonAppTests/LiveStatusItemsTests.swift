import Foundation
import XCTest
@testable import KroutonApp

/// The tasks the live status lists, with their phase and progress.
@MainActor
final class LiveStatusItemsTests: XCTestCase {
    func testNothingRunningListsNothing() {
        XCTAssertEqual(LiveStatus.items(LiveStatus.Inputs()), [])
    }

    func testABurnShowsItsPhaseAndProgress() {
        let items = LiveStatus.items(LiveStatus.Inputs(burn: .init(phase: "Writing track 2", detail: "8x", progress: 0.4)))
        XCTAssertEqual(items, [LiveStatus.Item(id: "burn", title: "Writing track 2", detail: "8x", fraction: 0.4, symbol: "opticaldisc")])
    }

    func testABurnWithNoPhaseOrProgressYet() {
        let item = LiveStatus.items(LiveStatus.Inputs(burn: .init(phase: "", detail: "", progress: 0)))[0]
        XCTAssertEqual(item.title, KroutonL10n.tr("Burning"))
        XCTAssertNil(item.fraction)
        XCTAssertEqual(LiveStatus.items(LiveStatus.Inputs(burn: .init(phase: "", detail: "", progress: 1.7)))[0].fraction, 1)
    }

    func testARescueShowsHowFarItHasRead() {
        let items = LiveStatus.items(LiveStatus.Inputs(rescue: .init(status: "Pass 1", position: 250, totalBytes: 1_000)))
        XCTAssertEqual(items.map(\.id), ["rescue"])
        XCTAssertEqual(items[0].detail, "Pass 1")
        XCTAssertEqual(items[0].fraction, 0.25)
        XCTAssertNil(LiveStatus.items(LiveStatus.Inputs(rescue: .init(status: "", position: 0, totalBytes: 0)))[0].fraction)
    }

    func testEveryTaskIsListedInOrderWithDownloadsByID() {
        let inputs = LiveStatus.Inputs(burn: .init(phase: "Burning", detail: "", progress: 0.5),
                                       rescue: .init(status: "", position: 1, totalBytes: 2),
                                       avchd: .init(status: "Muxing", fraction: 0),
                                       downloads: ["b": 0.2, "a": 0.9], downloadTitles: ["a": "Debian"])
        let items = LiveStatus.items(inputs)
        XCTAssertEqual(items.map(\.id), ["burn", "rescue", "avchd", "depot-a", "depot-b"])
        XCTAssertNil(items[2].fraction, "an AVCHD build that hasn't started has no length")
        XCTAssertEqual(items[3].title, String(format: KroutonL10n.tr("Downloading %@"), "Debian"))
        XCTAssertEqual(items[4].title, String(format: KroutonL10n.tr("Downloading %@"), "b"), "an item not in the catalog shows its id")
        XCTAssertEqual(LiveStatus.labelText(items), "20%")
    }
}
