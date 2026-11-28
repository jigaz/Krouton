#if canImport(XCTest)
import XCTest
#else
import Foundation
open class XCTestCase { public init() {} }
public func XCTAssertEqual<T: Equatable>(_ a: T, _ b: T) { precondition(a == b) }
public func XCTAssertNotEqual<T: Equatable>(_ a: T, _ b: T) { precondition(a != b) }
public func XCTAssertTrue(_ cond: Bool) { precondition(cond) }
public func XCTAssertFalse(_ cond: Bool) { precondition(!cond) }
public func XCTAssertGreaterThan<T: Comparable>(_ a: T, _ b: T) { precondition(a > b) }
public func XCTAssertGreaterThanOrEqual<T: Comparable>(_ a: T, _ b: T) { precondition(a >= b) }
public func XCTAssertLessThan<T: Comparable>(_ a: T, _ b: T) { precondition(a < b) }
#endif
@testable import OpticalCore

final class OpticalCoreTests: XCTestCase {
    func testCDExtraLayoutCountsTheSecondSession() {
        XCTAssertEqual(CDExtraLayout.sessionOverheadFrames, 13_650)
        // 70 minutes of audio and 50 MB of data fit an 80-minute blank; 79 minutes and 50 MB don't.
        XCTAssertTrue(CDExtraLayout.overflowMessage(audioFrames: 70 * 60 * 75, dataBytes: 50_000_000, capacityFrames: 360_000) == nil)
        XCTAssertFalse(CDExtraLayout.overflowMessage(audioFrames: 79 * 60 * 75, dataBytes: 50_000_000, capacityFrames: 360_000) == nil)
        XCTAssertEqual(CDExtraLayout.dataSectors(forBytes: 0), 512)
    }

    func testSpanManifestVolumeLabelSuffixes() {
        let longTitle = "THE_COMPLETE_LIVE_RECORDINGS_AT_OAKLAND_AUDITORIUM_1976"
        let d1 = SpanManifest.volumeLabel(base: longTitle, discIndex: 1, discCount: 3, limit: 32)
        let d2 = SpanManifest.volumeLabel(base: longTitle, discIndex: 2, discCount: 3, limit: 32)
        XCTAssertEqual(d1.count, 32)
        XCTAssertNotEqual(d1, d2)
        XCTAssertTrue(d1.hasSuffix("_D01"))
        XCTAssertTrue(d2.hasSuffix("_D02"))
    }

    func testDomainIdentitySubsystemsAndUTIs() {
        XCTAssertEqual(KroutonDomainIdentity.domainName, "krouton.app")
        XCTAssertEqual(KroutonDomainIdentity.reverseDNSPrefix, "app.krouton")
        XCTAssertEqual(KroutonDomainIdentity.Module.allCases.count, 11)
        XCTAssertEqual(KroutonDomainIdentity.Module.driveKit.subsystem, "app.krouton.drivekit")
        XCTAssertEqual(KroutonDomainIdentity.UTI.burnSet.rawValue, "app.krouton.burnset")
        XCTAssertTrue(KroutonDomainIdentity.sessionVaultDirectory().path.contains("app.krouton"))
    }
}

/// Format names describe only what Krouton writes: no Rock Ridge tree, no UDF 2.60 (the writer
/// does 2.50), and no lifetime promises.
final class WorkflowCatalogClaimsTests: XCTestCase {
    func testDisplayTextClaimsNothingTheWritersDontDo() {
        for spec in OpticalWorkflowCatalog.defaultFormats {
            let text = "\(spec.technicalName) \(spec.colloquialName) \(spec.bookOrFileSystem)"
            XCTAssertFalse(text.contains("Rock Ridge"))
            XCTAssertFalse(text.contains("UDF 2.60"))
            XCTAssertFalse(text.contains("1,000-Year"))
        }
    }
}

final class ISO9660SizeLimitTests: XCTestCase {
    private func entry(bytes: Int64) -> StagedFileEntry {
        StagedFileEntry(url: URL(fileURLWithPath: "/tmp/big.bin"), name: "big.bin", isDirectory: false,
                               byteSize: bytes, itemCount: 1, posixPermissions: "rw-r--r--", modifiedDate: Date())
    }

    func testOneExtentHoldsUpToTwoToTheThirtySecondMinusOneBytes() {
        XCTAssertFalse(entry(bytes: 4_294_967_294).exceedsISO9660FourGiBLimit)
        XCTAssertFalse(entry(bytes: 4_294_967_295).exceedsISO9660FourGiBLimit)
        XCTAssertTrue(entry(bytes: 4_294_967_296).exceedsISO9660FourGiBLimit)
    }
}

/// A folder's sectors round each file up on its own, not the folder's total.
final class StagedFolderSectorTests: XCTestCase {
    private func folder(bytes: Int64, items: Int, measured: Int64? = nil) -> StagedFileEntry {
        StagedFileEntry(url: URL(fileURLWithPath: "/tmp/folder"), name: "folder", isDirectory: true,
                        byteSize: bytes, itemCount: items, posixPermissions: "0755", modifiedDate: Date(),
                        measuredSectors: measured)
    }

    func testEachFileIsRoundedUpOnItsOwn() {
        // Ten 100-byte files and one folder: ten sectors of data and one directory record,
        // not the one sector their 1,000 bytes would round to.
        let measured = StagedFileEntry.sectors(forFileSizes: Array(repeating: Int64(100), count: 10), directoryCount: 1)
        XCTAssertEqual(measured, 11)
        XCTAssertEqual(folder(bytes: 1_000, items: 10, measured: measured).sectorsLBA, 11)
    }

    func testEmptyFilesTakeNoDataSectorsAndExactSectorsDontRoundUp() {
        XCTAssertEqual(StagedFileEntry.sectors(forFileSizes: [0, 2_048, 2_049], directoryCount: 2), 2 + 1 + 2)
    }

    func testAFolderKnownOnlyByItsTotalIsNeverUnderestimated() {
        // 10 files, 1,000 bytes: at most one part-full sector each plus the directory.
        XCTAssertEqual(folder(bytes: 1_000, items: 10).sectorsLBA, 11)
        // A folder read from an older project with no item count still rounds its total up.
        XCTAssertEqual(folder(bytes: 4_097, items: 0).sectorsLBA, 3)
    }

    func testAFileStillRoundsItsOwnSize() {
        let file = StagedFileEntry(url: URL(fileURLWithPath: "/tmp/a.bin"), name: "a.bin", isDirectory: false,
                                   byteSize: 2_049, itemCount: 1, posixPermissions: "0644", modifiedDate: Date())
        XCTAssertEqual(file.sectorsLBA, 2)
    }
}
