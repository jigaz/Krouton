import Foundation
import VideoKit

// MARK: - VerifyHarness — Suite 13: DVD-9 to DVD-5 Shrink

extension VerifyHarness {
    mutating func runVerifyDVDShrinkSuite() {
        self.runSuite("13. VideoKit DVD-9 -> DVD-5 Menu-Preserving Shrink, .IFO Relinking & Layer-Break Removal") { h in
            // Simulate a 7.85 GB Dual-Layer DVD-9 (450 MB interactive motion menus + 3 main feature cells across Layer 0 & Layer 1)
            let dvd9Cells = [
                DVD9CellDescriptor(cellID: 1, originalStartSectorLBA: 0,         originalSectorCountLBA: 1_200_000, hadDualLayerBreakPause: false),
                DVD9CellDescriptor(cellID: 2, originalStartSectorLBA: 1_200_000, originalSectorCountLBA: 1_100_000, hadDualLayerBreakPause: true), // Layer 0 -> Layer 1 break cell!
                DVD9CellDescriptor(cellID: 3, originalStartSectorLBA: 2_300_000, originalSectorCountLBA: 1_100_000, hadDualLayerBreakPause: false)
            ]
            let blueprint = VideoDiscPlanner.buildDVD9ToDVD5MenuShrinkBlueprint(
                ifoTableBytes: 65_536,
                menuVobBytes: 450_000_000,
                preserveMenus: true,
                sourceCells: dvd9Cells
            )

            h.check(blueprint.originalTotalBytes > VideoTargetMedium.dvd5SingleLayer.capacityBytes,
                    "Source DVD-9 (7.4 GB) must exceed DVD-5 single-layer capacity before shrink")
            h.check(blueprint.fitsStrictlyOnDVD5 && blueprint.shrunkTotalBytes <= VideoTargetMedium.dvd5SingleLayer.capacityBytes,
                    "Shrunk DVD-9 -> DVD-5 output (\(blueprint.shrunkTotalBytes) B) must fit strictly inside 4,700,372,992 B DVD-5 ceiling")
            h.check(blueprint.navPacksAndButtonHighlightsIntact && blueprint.menuVobRetentionRatio == 0.90,
                    "Menu NV_PCK & SPU button highlight overlays must remain intact with 90% motion-menu video retention")
            h.check(blueprint.layerBreakPauseRemoved,
                    "Old DVD-9 OTP layer-break pause on Cell 2 must be cleared for seamless single-layer DVD-5 playback")

            // Verify contiguous, gapless IFO cell sector relinking (Cell N+1 startLBA == Cell N endLBA + 1)
            h.check(blueprint.relinkedCells.count == 3, "All 3 PGC cells must be relinked in VTS_01_0.IFO / .BUP")
            h.check(blueprint.relinkedCells[0].relinkedStartSectorLBA == 0, "Cell 1 starts at relative VOB sector 0")
            h.check(blueprint.relinkedCells[1].relinkedStartSectorLBA == blueprint.relinkedCells[0].relinkedEndSectorLBA + 1,
                    "Cell 2 relinked start LBA must immediately follow Cell 1 shrunk end LBA")
            h.check(blueprint.relinkedCells[2].relinkedStartSectorLBA == blueprint.relinkedCells[1].relinkedEndSectorLBA + 1,
                    "Cell 3 relinked start LBA must immediately follow Cell 2 shrunk end LBA")
            h.check(blueprint.relinkedCells.allSatisfy { $0.seamlessPlaybackFlagSet },
                    "All relinked cells on DVD-5 must have seamlessPlaybackFlagSet = true")

            // VOBU_SRI search pointers stay inside their cell: VOBUs at sectors 0, 2 and 5.
            let pointers = DVDVideoIFORelinker.searchPointers(vobuStarts: [0, 2, 5], index: 1)
            h.check(pointers.count == 42 && pointers[0] == 0x8000_0003 && pointers[21] == 0x8000_0002 && pointers[1] == 0x3FFF_FFFF,
                    "VOBU_SRI: FWDI Video, BWDI Prev and the end-of-cell marker for the middle VOBU")

            // A title set IFO with one program chain of two cells (VOB 1, cells 1 and 2) and its cell
            // address table at sector 2: both cells are relinked by number, so chapters keep their cells.
            var synthIFO = [UInt8](repeating: 0, count: 3 * 2048)
            synthIFO.replaceSubrange(0..<12, with: Array("DVDVIDEO-VTS".utf8))
            DVDVideoIFORelinker.writeUInt32BE(1, into: &synthIFO, at: 0x00CC)   // VTS_PGCITI at sector 1
            DVDVideoIFORelinker.writeUInt32BE(2, into: &synthIFO, at: 0x00E0)   // VTS_C_ADT at sector 2
            let pgcTable = 2048, pgc = pgcTable + 16
            DVDVideoIFORelinker.writeUInt16BE(1, into: &synthIFO, at: pgcTable)
            DVDVideoIFORelinker.writeUInt32BE(16, into: &synthIFO, at: pgcTable + 12)
            synthIFO[pgc + 3] = 2
            DVDVideoIFORelinker.writeUInt16BE(0xEC, into: &synthIFO, at: pgc + 0xE8)
            DVDVideoIFORelinker.writeUInt16BE(0xEC + 48, into: &synthIFO, at: pgc + 0xEA)
            for cell in 0..<2 {
                DVDVideoIFORelinker.writeUInt16BE(1, into: &synthIFO, at: pgc + 0xEC + 48 + cell * 4)
                synthIFO[pgc + 0xEC + 48 + cell * 4 + 3] = UInt8(cell + 1)
                DVDVideoIFORelinker.writeUInt16BE(1, into: &synthIFO, at: 4096 + 8 + cell * 12)
                synthIFO[4096 + 8 + cell * 12 + 2] = UInt8(cell + 1)
            }
            DVDVideoIFORelinker.writeUInt32BE(8 + 24 - 1, into: &synthIFO, at: 4096 + 4)
            let shrunkCells = [
                DVDVideoRelinkedCellRange(vobID: 1, cellID: 1, startSector: 0, endSector: 9, vobuStarts: [0, 5], vobuSeconds: [0, 0.5], seconds: 1),
                DVDVideoRelinkedCellRange(vobID: 1, cellID: 2, startSector: 10, endSector: 13, vobuStarts: [10], vobuSeconds: [0], seconds: 0.5)
            ]
            let relinkedIFOBytes = DVDVideoIFORelinker.relinkVTSIFO(synthIFO, cells: shrunkCells, menuVobSectors: 50, titleVobSectors: 14)
            let newIfoSecs = DVDVideoIFORelinker.readUInt32BE(relinkedIFOBytes, at: 0x001C) + 1
            let newTitleStart = DVDVideoIFORelinker.readUInt32BE(relinkedIFOBytes, at: 0x00C4)
            h.check(newTitleStart == newIfoSecs + 50,
                    "relinkVTSIFO must place VTSTT_VOBS immediately after VTS_01_0.IFO + VTS_01_0.VOB menu sectors")
            let secondCell = pgc + 0xEC + 24
            h.check(DVDVideoIFORelinker.readUInt32BE(relinkedIFOBytes, at: secondCell + 0x08) == 10
                    && DVDVideoIFORelinker.readUInt32BE(relinkedIFOBytes, at: secondCell + 0x14) == 13
                    && DVDVideoIFORelinker.readUInt32BE(relinkedIFOBytes, at: 4096 + 8 + 12 + 4) == 10,
                    "Cell 2 keeps its number and gets its new sectors in the cell playback and address tables")

            // AVCHD / BD-on-DVD is covered by Suite 36.
        }
    }
}
