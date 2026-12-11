import Foundation
import XCTest
@testable import KroutonApp

/// What Settings › Storage & Reset goes back to: the default notifications and the default destination queue.
final class DefaultStateTests: XCTestCase {
    func testDefaultNotificationsCoverEveryEventOnce() {
        let rows = StateStore.defaultNotificationMatrix
        XCTAssertEqual(rows.map(\.id), ["start", "done", "err", "swap", "depot"])
        XCTAssertTrue(rows.allSatisfy(\.bannerEnabled))
        // Every default sound is one of Krouton's own voices.
        let voiceIDs = Set(NotificationSound.voices.map(\.id))
        XCTAssertTrue(rows.allSatisfy { voiceIDs.contains($0.sound.source) })
    }

    func testDefaultQueueIsOneDiscBurner() {
        let queue = StateStore.defaultDestinationQueue
        XCTAssertEqual(queue.count, 1)
        XCTAssertEqual(queue.first?.kind, .physicalBurner)
        XCTAssertEqual(queue.first?.verifyAfterBurn, true)
        XCTAssertEqual(queue.first?.simulationMode, false)
    }
}
