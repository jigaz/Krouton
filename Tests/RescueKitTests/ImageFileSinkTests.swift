#if canImport(XCTest)
import XCTest
#endif
import Foundation
import RescueKit

final class ImageFileSinkTests: XCTestCase {
    private func scratchURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("krouton-sink-\(UUID().uuidString).iso")
    }

    /// A new copy never writes over a file: it is refused, and the file keeps its bytes.
    func testANewCopyIsRefusedWhereAFileIs() throws {
        let url = scratchURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let older = Data(repeating: 0xAB, count: 8192)
        try older.write(to: url)

        XCTAssertThrowsError(try ImageFileSink(url: url, totalBytes: 4096, keepingExistingData: false))
        XCTAssertEqual(try Data(contentsOf: url), older)
    }

    /// Sectors a new copy never reads come out as zeros.
    func testANewCopyStartsAsZeros() throws {
        let url = scratchURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let sink = try ImageFileSink(url: url, totalBytes: 8192, keepingExistingData: false)
        try sink.write([UInt8](repeating: 0x11, count: 2048), atByte: 0)
        try sink.close()

        let bytes = try Data(contentsOf: url)
        XCTAssertEqual(bytes.count, 8192)
        XCTAssertTrue(bytes.prefix(2048).allSatisfy { $0 == 0x11 })
        XCTAssertTrue(bytes.dropFirst(2048).allSatisfy { $0 == 0 })
    }

    /// Resuming keeps what the earlier attempt copied.
    func testResumedRescueKeepsTheImage() throws {
        let url = scratchURL()
        defer { try? FileManager.default.removeItem(at: url) }
        try Data(repeating: 0xAB, count: 8192).write(to: url)

        let sink = try ImageFileSink(url: url, totalBytes: 8192)
        try sink.write([UInt8](repeating: 0x11, count: 2048), atByte: 2048)
        try sink.close()

        let bytes = try Data(contentsOf: url)
        XCTAssertEqual(bytes.count, 8192)
        XCTAssertTrue(bytes.prefix(2048).allSatisfy { $0 == 0xAB })
        XCTAssertTrue(bytes.dropFirst(2048).prefix(2048).allSatisfy { $0 == 0x11 })
    }
}
