#if canImport(XCTest)
import XCTest
#endif
import Foundation
@testable import BurnKit
@testable import ImageKit
@testable import OpticalCore

/// Stop while a multi-disc set's images are built: staging throws `CancellationError` before
/// it copies another file or runs hdiutil.
final class BurnSetStagingCancelTests: XCTestCase {
    func testAStoppedSetStagesNothingMore() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("BurnSetCancel_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let source = tmp.appendingPathComponent("file.bin")
        try Data(repeating: 0x42, count: 4096).write(to: source)
        let root = tmp.appendingPathComponent("Staging", isDirectory: true)
        let token = ImageBuildCancellation()
        token.cancel()
        XCTAssertThrowsError(try BurnSetStager.freezeAndStageSet(
            title: "STOPPED", discs: [[StagedInputFile(sourceURL: source)]], stagingRootDirectory: root,
            cancellation: token)) {
            XCTAssertTrue($0 is CancellationError, "got \($0)")
        }
        // No file was copied into the set's folder and no image was built.
        let files = (FileManager.default.subpaths(atPath: root.path) ?? []).filter { path in
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path, isDirectory: &isDirectory)
            return exists && !isDirectory.boolValue
        }
        XCTAssertEqual(files, [])
    }

    func testCopyingStopsBetweenChunks() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("BurnSetCopyCancel_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let source = tmp.appendingPathComponent("file.bin")
        try Data(repeating: 0x42, count: 4096).write(to: source)
        XCTAssertThrowsError(try BurnSetStager.copyAndHashSinglePass(
            from: source, to: tmp.appendingPathComponent("copy.bin"), isCancelled: { true })) {
            XCTAssertTrue($0 is CancellationError)
        }
    }
}
