#if canImport(XCTest)
import XCTest
#endif
import OpticalCore

// MARK: - Audio CD Room on the Blank

/// The audio is compared with the blank the drive reports; the plan's disc size alone let a
/// 78-minute program go to a 74-minute blank.
final class RedBookRoomTests: XCTestCase {
    /// Free blocks of a nominal 74-minute CD-R: lead-out at 74:00:00, less track 1's pregap.
    private let blank74 = Int64(74 * 60 * 75 - 150)

    func testSeventyEightMinutesDoNotFitASeventyFourMinuteBlank() {
        let program = Int64(78 * 60 * 75 + 150)
        XCTAssertEqual(RedBookRoom.overflowFrames(programFrames: program, freeBlocks: blank74), 4 * 60 * 75 + 150)
    }

    func testTrackOnesPregapIsNotCountedAgainstTheFreeBlocks() {
        XCTAssertNil(RedBookRoom.overflowFrames(programFrames: blank74 + 150, freeBlocks: blank74))
        XCTAssertEqual(RedBookRoom.overflowFrames(programFrames: blank74 + 151, freeBlocks: blank74), 1)
    }

    func testThePlannedSeventyFourMinuteSizeFitsANominalBlank() {
        // The plan counts audio after track 1's pregap.
        let planned = SpanningDiscMedium.cd74Min650MB.maxRedBookFrames
        XCTAssertNil(RedBookRoom.overflowFrames(programFrames: planned + RedBookRoom.firstPregapFrames, freeBlocks: blank74))
        XCTAssertNil(RedBookRoom.overflowFrames(programFrames: SpanningDiscMedium.cd80Min700MB.maxRedBookFrames + 150,
                                                freeBlocks: 80 * 60 * 75 - 150))
    }
}
