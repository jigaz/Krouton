import Foundation
import OpticalCore

// MARK: - VerifyHarness — Suite 4: ISO 9660, Joliet and UDF Limits

extension VerifyHarness {
    mutating func runVerifyDiscFilesystemLimitsSuite() {
        self.runSuite("4. ISO-9660 / Joliet / UDF File Entry Limits & 2048-Byte LBA Math") { h in
            let fiveGiB: Int64 = 5 * 1024 * 1024 * 1024
            let longName = String(repeating: "K", count: 70) + ".iso"
            let entry = StagedFileEntry(
                url: URL(fileURLWithPath: "/tmp/\(longName)"),
                name: longName,
                isDirectory: false,
                byteSize: fiveGiB,
                itemCount: 1,
                posixPermissions: "rwxr-xr-x",
                modifiedDate: Date()
            )
            h.check(entry.exceedsISO9660FourGiBLimit, "5 GiB file must flag ISO-9660 4 GiB limit")
            h.check(entry.exceedsJoliet64CharLimit, "74-char filename must flag Joliet 64-char limit")
            h.check(entry.exceedsISO9660ThirtyOneCharLimit, "74-char filename must flag ISO-9660 31-char limit")
            h.check(entry.isConvertibleBinOrIso, ".iso extension must flag convertible sector image")
            h.check(entry.dataSectorCount == fiveGiB / 2048, "LBA sector math must equal byteSize / 2048")
        }
    }
}
