import Foundation
import OpticalCore
import XCTest
@testable import DriveKit

/// The names and physics a drive reports for the media in it.
final class DriveMediaNamesTests: XCTestCase {
    @MainActor
    func testMediaTypesGetTheirFamiliarNames() {
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeCDR"), "CD-R")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeCDRW"), "CD-RW")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeDVDRPlusDoubleLayer"), "DVD+R DL")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeDVDRDualLayer"), "DVD-R DL")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeDVDRWPlus"), "DVD+RW")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeDVDRW"), "DVD-RW")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeDVDR"), "DVD-R")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeDVDRAM"), "DVD-RAM")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeBDRE"), "BD-RE")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeBDR"), "BD-R")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeCDROM"), "CD-ROM")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeDVDROM"), "DVD-ROM")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeBDROM"), "BD-ROM")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeHDDVD"), "HDDVD")
        XCTAssertEqual(DriveController.formatHumanMediaType(""), "Optical Media")
    }

    @MainActor
    func testMediaPhysicsSaysWhatIsNotReadFromTheDisc() {
        let bd = DriveController.deduceMediaPhysics(mediaType: "BD-RE", isErasable: true)
        XCTAssertTrue(bd.book.contains("not read from the disc"))
        XCTAssertTrue(bd.laser.hasPrefix("405 nm"))
        XCTAssertTrue(bd.dye.contains("phase-change"))
        XCTAssertTrue(DriveController.deduceMediaPhysics(mediaType: "DVD+R", isErasable: false).laser.hasPrefix("650 nm"))
        XCTAssertTrue(DriveController.deduceMediaPhysics(mediaType: "CD-R", isErasable: false).block.contains("2,352 raw"))
    }
}
