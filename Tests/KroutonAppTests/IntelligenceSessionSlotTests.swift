import Foundation
import XCTest
@testable import KroutonApp

/// Closing a model session leaves nothing open.
final class IntelligenceSessionSlotTests: XCTestCase {
    @MainActor func testClosingLeavesNothingOpen() {
        let slot = IntelligenceSessionSlot(instructions: "Test.")
        XCTAssertFalse(slot.isOpen)
        slot.open(prewarm: false)
        XCTAssertTrue(slot.isOpen)
        slot.close()
        XCTAssertFalse(slot.isOpen)
        // Closing twice, or prewarming while closed, does nothing.
        slot.close()
        slot.prewarm()
        XCTAssertFalse(slot.isOpen)
    }
}
