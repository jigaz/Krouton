import DriveKit
import Foundation
import OpticalCore
import XCTest
@testable import KroutonApp

/// A burner card renders an Audio CD for a minute or more. What it then burns (a plain audio CD
/// or a CD-Extra, and which data files) is what was on screen when Burn was pressed, not what the
/// sidebar shows once the render is done.
@MainActor
final class CDExtraBurnKeepsItsFormatTests: XCTestCase {
    private func makeStore(taskID: FormatID) -> StateStore {
        let store = StateStore()
        store.isHydratingPreferences = true
        store.selectedCategory = .burn
        store.selectedTaskID = taskID.rawValue
        store.cdExtraDataFiles = []
        return store
    }

    private func entry(_ name: String) -> StagedFileEntry {
        StagedFileEntry(url: URL(fileURLWithPath: "/tmp/krouton-cdextra-" + name), name: name, isDirectory: false,
                        byteSize: 10, itemCount: 1, posixPermissions: "0644", modifiedDate: Date(timeIntervalSince1970: 0))
    }

    private func plannedDisc(_ store: StateStore) throws -> PlannedBurnDisc {
        try XCTUnwrap(try? store.plannedBurnDisc(for: nil).get(), "the disc should be planned")
    }

    func testTheDataSessionStaysWhenTheLabelTaskIsOpenedDuringTheRender() throws {
        let store = makeStore(taskID: .cdExtra)
        let extras = entry("Extras")
        store.cdExtraDataFiles = [extras]
        let disc = try plannedDisc(store)
        XCTAssertEqual(disc.format.formatID, .cdExtra)

        // While "Preparing…" shows, the person opens the label designer and changes the data files.
        store.selectedCategory = .label
        store.selectedTaskID = "label-manual"
        store.cdExtraDataFiles = [entry("Other")]

        let burned = store.audioBurnDisc([], for: disc)
        XCTAssertEqual(burned.dataSessionFiles, [extras.url])
        XCTAssertEqual(burned.dataVolumeLabel, disc.volumeLabel)
    }

    func testAnAudioCDStaysAnAudioCDWhenADataFormatIsOpenedDuringTheRender() throws {
        let store = makeStore(taskID: .cdDA)
        let disc = try plannedDisc(store)
        store.selectedTaskID = FormatID.dataHybrid.rawValue
        XCTAssertTrue(StateStore.burnsAsAudioCD(disc))

        let data = makeStore(taskID: .dataHybrid)
        let dataDisc = try plannedDisc(data)
        data.selectedTaskID = FormatID.cdDA.rawValue
        XCTAssertFalse(StateStore.burnsAsAudioCD(dataDisc))
    }

    func testAnAudioCDGetsNoDataSessionWhenCDExtraIsChosenDuringTheRender() throws {
        let store = makeStore(taskID: .cdDA)
        let disc = try plannedDisc(store)
        XCTAssertEqual(disc.format.support, .audioCD)
        XCTAssertTrue(disc.cdExtraDataFiles.isEmpty)

        store.selectedTaskID = FormatID.cdExtra.rawValue
        store.cdExtraDataFiles = [entry("Extras")]

        XCTAssertTrue(store.audioBurnDisc([], for: disc).dataSessionFiles.isEmpty)
    }
}
