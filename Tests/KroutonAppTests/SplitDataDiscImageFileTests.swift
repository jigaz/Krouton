import Foundation
import OpticalCore
import XCTest
@testable import KroutonApp

/// A disc image on the deck is burned sector for sector only when it is the whole deck, or an
/// image Krouton built itself. One disc of a split data set whose only item is `Backup.iso`
/// carries that file.
@MainActor
final class SplitDataDiscImageFileTests: XCTestCase {
    private func file(_ name: String) -> StagedFileEntry {
        StagedFileEntry(url: URL(fileURLWithPath: "/tmp/krouton-split-" + name), name: name, isDirectory: false,
                        byteSize: 4_000_000_000, itemCount: 1, posixPermissions: "0644", modifiedDate: Date(timeIntervalSince1970: 0))
    }

    private var dataDisc: BurnFormatChoice { BurnFormatChoice(support: .dataDisc, formatID: .dataHybrid) }

    func testOneDiscOfASplitDataSetCarriesTheImageAsAFile() {
        for name in ["Backup.iso", "Installer.dmg", "Game.cue", "Dreamcast.cdi"] {
            XCTAssertFalse(StateStore.burnsAsImage([file(name)], discTotal: 2, format: dataDisc), name)
        }
    }

    func testADeckThatIsOneImageIsBurnedAsTheImage() {
        XCTAssertTrue(StateStore.burnsAsImage([file("Backup.iso")], discTotal: 1, format: dataDisc))
        let burnImage = BurnFormatChoice(support: .discImage, formatID: nil)
        XCTAssertTrue(StateStore.burnsAsImage([file("Backup.iso")], discTotal: 1, format: burnImage))
        // The Depot and the Copy tasks stage their own images, outside the Burn workspace.
        XCTAssertTrue(StateStore.burnsAsImage([file("Live.iso")], discTotal: 1, format: BurnFormatChoice(support: nil, formatID: nil)))
    }

    func testImagesKroutonBuildsForEachDiscAreBurnedAsImages() {
        let udf = BurnFormatChoice(support: .dataDisc, formatID: .dataUDFModern)
        XCTAssertTrue(StateStore.burnsAsImage([file("disc.iso")], discTotal: 3, format: udf))
        let hfs = BurnFormatChoice(support: .dataDisc, formatID: .macos9HFS)
        XCTAssertTrue(StateStore.burnsAsImage([file("disc.cdr")], discTotal: 2, format: hfs))
    }

    func testALoneGCMIsRenamedOnlyWhenItIsTheDisc() {
        XCTAssertTrue(StateStore.burnsLoneGCMAsISO([file("Game.gcm")], discTotal: 1))
        XCTAssertFalse(StateStore.burnsLoneGCMAsISO([file("Game.gcm")], discTotal: 2))
        XCTAssertFalse(StateStore.burnsLoneGCMAsISO([file("Game.gcm"), file("notes.txt")], discTotal: 1))
        XCTAssertFalse(StateStore.burnsLoneGCMAsISO([file("Game.iso")], discTotal: 1))
    }

    func testAnImageNoBurnerWritesIsTheDiscOnlyWhereALoneImageWouldBe() {
        for name in ["Game.wbfs", "Game.rvz", "Game.chd", "Game.gdi"] {
            // The whole deck: the drive controller refuses it as an image it can't write.
            XCTAssertTrue(StateStore.burnsAsImage([file(name)], discTotal: 1, format: dataDisc), name)
            // One disc of a split set: carried as a file, not refused.
            XCTAssertFalse(StateStore.burnsAsImage([file(name)], discTotal: 2, format: dataDisc), name)
        }
    }

    func testFilesAreNeverAnImage() {
        XCTAssertFalse(StateStore.burnsAsImage([file("a.iso"), file("b.txt")], discTotal: 1, format: dataDisc))
        XCTAssertFalse(StateStore.burnsAsImage([file("notes.txt")], discTotal: 1, format: dataDisc))
    }
}
