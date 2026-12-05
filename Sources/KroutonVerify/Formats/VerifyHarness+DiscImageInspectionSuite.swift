import Foundation
import ImageKit
import OpticalCore

// MARK: - VerifyHarness — Suite 6: Disc Image Inspection (.cue, BIN Extraction, Boot Classifier)

extension VerifyHarness {
    mutating func runVerifyDiscImageInspectionSuite() {
        self.runSuite("6. ImageKit Disc Image Depot (.cue Parser, 2352B->2048B BIN Extractor & Boot Classifier)") { h in
            // Multi-track Mixed-Mode .cue sheet parsing
            let sampleCue = """
            FILE "KROUTON_MIXED_MASTER.BIN" BINARY
              TRACK 01 MODE1/2352
                TITLE "Data Track"
                INDEX 01 00:00:00
              TRACK 02 AUDIO
                TITLE "Red Book Theme"
                INDEX 00 02:00:00
                INDEX 01 02:02:00
            """
            let parsedTracks = DiscImageClassifier.parseCueSheet(sampleCue)
            h.check(parsedTracks.count == 2, "Mixed-mode CUE sheet must parse 2 tracks")
            h.check(parsedTracks[0].mode == .mode1_2352 && parsedTracks[0].index01LBA == 0, "Track 1 Mode1/2352 @ LBA 0")
            h.check(parsedTracks[1].mode == .audio2352 && parsedTracks[1].index00LBA == 9000 && parsedTracks[1].index01LBA == 9150,
                    "Track 2 Audio INDEX 00 @ 02:00:00 (9000 LBA) and INDEX 01 @ 02:02:00 (9150 LBA)")

            // Raw 2352-byte Mode 1 & Mode 2 Form 1 -> 2048-byte ISO payload extraction
            var mode1Raw = Data(DiscImageClassifier.cdRomSyncPattern) // 12 bytes
            mode1Raw.append(contentsOf: [0x00, 0x02, 0x00, 0x01])      // 4B header (00:02:00, Mode 1 = 0x01)
            let expectedPayload = Data(repeating: 0x5A, count: 2048)
            mode1Raw.append(expectedPayload)                           // 2048B user payload
            mode1Raw.append(Data(repeating: 0xEE, count: 288))         // 288B EDC/ECC parity
            h.check(mode1Raw.count == 2352, "Synthetic Mode 1 raw sector must be 2352 bytes")

            let extractedISO = DiscImageClassifier.extractISO2048SectorFromRaw2352(mode1Raw)
            h.check(extractedISO == expectedPayload && extractedISO?.count == 2048,
                    "Mode 1 2352B sector extractor must strip 16B header and 288B ECC to yield exact 2048B ISO payload")

            // Depot Boot & Media Badge classification
            let depotClass = DiscImageClassifier.classifyDepotImage(
                byteSize: 4_100_000_000,
                signatureSampleASCII: "CD001 EL TORITO SPECIFICATION UDF NSR03"
            )
            h.check(depotClass.isBootable && depotClass.bootStandard == "El Torito x86/EFI", "El Torito boot detection")
            h.check(depotClass.detectedFilesystems.contains("ISO-9660") && depotClass.detectedFilesystems.contains("UDF"), "ISO+UDF bridge detection")
            h.check(depotClass.recommendedMediaBadge == "DVD-5 (4.7 GB SL)", "4.1 GB image must recommend DVD-5")

            // Verify real on-disk 2352B .BIN -> 2048B .ISO extraction and file inspection
            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("KroutonDepotVerify_\(UUID().uuidString)")
            try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }
            let binURL = tmpDir.appendingPathComponent("test_disc.bin")
            let isoURL = tmpDir.appendingPathComponent("test_disc.iso")
            var raw2352 = Data(DiscImageClassifier.cdRomSyncPattern)
            raw2352.append(contentsOf: [0x00, 0x02, 0x00, 0x01])
            var payload2048 = Data(repeating: 0x00, count: 2048)
            let sig = Array("CD001_EL TORITO".utf8)
            for (idx, b) in sig.enumerated() { payload2048[idx] = b }
            raw2352.append(payload2048)
            raw2352.append(Data(repeating: 0x00, count: 2352 - raw2352.count))
            try? raw2352.write(to: binURL)

            let extractedBytes = (try? DiscImageInspector.extractRawBinToISO(sourceURL: binURL, outputISOURL: isoURL)) ?? 0
            let inspected = DiscImageInspector.inspectImageFile(at: isoURL)
            h.check(extractedBytes == 2048 && inspected.classification.isBootable && inspected.classification.detectedFilesystems.contains("ISO-9660"),
                    "DiscImageInspector must extract 2048B sectors from 2352B .BIN and classify ISO-9660/El Torito bootability")

            // Verify 36-sector (73,728-byte) ISO-9660 + El Torito Bootable Depot Master synthesis in ImageKit
            let depotISOURL = tmpDir.appendingPathComponent("depot_boot_master.iso")
            try? DiscImageInspector.writeBootableDepotISO(
                volumeID: "systemrescue-11",
                manifestText: "KROUTON DEPOT TEST MANIFEST",
                destinationURL: depotISOURL
            )
            let depotInspect = DiscImageInspector.inspectImageFile(at: depotISOURL)
            let pvdDump = SectorInspector.readSectorHexDump(url: depotISOURL, lba: 16, sectorSize: 2048)
            h.check(depotInspect.byteSize == 36 * 2048
                    && depotInspect.classification.isBootable
                    && depotInspect.classification.bootStandard == "El Torito x86/EFI"
                    && depotInspect.classification.detectedFilesystems.contains("ISO-9660")
                    && (pvdDump.first?.asciiText.contains("CD001") == true),
                    "DiscImageInspector.writeBootableDepotISO must synthesize valid 36-sector ISO-9660 + El Torito bootable master")
        }
    }
}
