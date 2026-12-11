import CryptoKit
import Foundation
import OpticalCore

// MARK: - VerifyHarness — Suite 7: SHA-256 Digest and Sector Hex Dump

extension VerifyHarness {
    mutating func runVerifySectorInspectorSuite() {
        self.runSuite("7. SHA-256 Digest & 2048-Byte Sector Hex Dump Inspector") { h in
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("krouton_test_\(UUID().uuidString).iso")
            defer { try? FileManager.default.removeItem(at: tempURL) }

            var payload = Data("KROUTON_OPTICAL_MASTER".utf8)
            payload.append(Data(repeating: 0xAA, count: 2048 - payload.count))
            try payload.write(to: tempURL)

            let sha = SectorInspector.computeSHA256Hex(url: tempURL)
            h.check(sha?.count == 64, "SHA-256 digest must be 64 hex characters")
            h.check(SectorInspector.computeSHA256Hex(url: tempURL.appendingPathExtension("missing")) == nil,
                    "An unreadable file has no SHA-256 (not the empty-input digest)")
            h.check(SectorInspector.readSectorHexDump(url: tempURL, lba: 1, sectorSize: 2048).isEmpty
                    && SectorInspector.sectorDumpUnavailableReason(url: tempURL, lba: 1) != nil,
                    "A sector past the end of the image shows no bytes, and says why")

            let rows = SectorInspector.readSectorHexDump(url: tempURL, lba: 0, sectorSize: 2048)
            h.check(rows.count == 16, "256-byte sector header window at 16 B/row must yield 16 rows")
            h.check(rows.first?.asciiText.hasPrefix("KROUTON_OPTICAL_") == true, "ASCII column must decode header")
        }
    }
}
