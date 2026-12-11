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
        XCTAssertEqual(folder(bytes: 1_000, items: 10, measured: measured).dataSectorCount, 11)
    }

    func testEmptyFilesTakeNoDataSectorsAndExactSectorsDontRoundUp() {
        XCTAssertEqual(StagedFileEntry.sectors(forFileSizes: [0, 2_048, 2_049], directoryCount: 2), 2 + 1 + 2)
    }

    func testAFolderKnownOnlyByItsTotalIsNeverUnderestimated() {
        // 10 files, 1,000 bytes: at most one part-full sector each plus the directory.
        XCTAssertEqual(folder(bytes: 1_000, items: 10).dataSectorCount, 11)
        // A folder with no item count still rounds its total up.
        XCTAssertEqual(folder(bytes: 4_097, items: 0).dataSectorCount, 3)
    }

    func testAFileStillRoundsItsOwnSize() {
        let file = StagedFileEntry(url: URL(fileURLWithPath: "/tmp/a.bin"), name: "a.bin", isDirectory: false,
                                   byteSize: 2_049, itemCount: 1, posixPermissions: "0644", modifiedDate: Date())
        XCTAssertEqual(file.dataSectorCount, 2)
    }
}
