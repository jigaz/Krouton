#if canImport(XCTest)
import XCTest
#endif
import BurnKit
import Foundation
import OpticalCore

/// Auto-Load's banner after a pool ticket counts the pool's discs (every disc of the set, every
/// copy), not one ticket's copies: a 2-disc set with 2 copies is 4 discs.
final class AutoLoadPoolCountTests: XCTestCase {
    @MainActor func testOneBurnerCountsEveryDiscOfTheSet() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 2, copies: 2))
        var steps: [AfterBurnStep] = []
        for _ in 0..<4 {
            steps.append(BurnCoordinator.stepAfterBurn(of: pool.cards[0], copiesToBurn: 2, succeeded: true, pool: &pool,
                                                       mode: .autoAssign, autoLoadNextDisc: true))
        }
        XCTAssertEqual(steps, [.waitForNextBlank(completedCopy: 1, totalCopies: 4),
                               .waitForNextBlank(completedCopy: 2, totalCopies: 4),
                               .waitForNextBlank(completedCopy: 3, totalCopies: 4),
                               .finished])
    }

    @MainActor func testTwoBurnersShareTheCount() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a"), Card(targetDriveID: "b")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 2, copies: 3))
        let first = BurnCoordinator.stepAfterBurn(of: pool.cards[0], copiesToBurn: 3, succeeded: true, pool: &pool,
                                                  mode: .autoAssign, autoLoadNextDisc: true)
        let second = BurnCoordinator.stepAfterBurn(of: pool.cards[1], copiesToBurn: 3, succeeded: true, pool: &pool,
                                                   mode: .autoAssign, autoLoadNextDisc: true)
        let third = BurnCoordinator.stepAfterBurn(of: pool.cards[0], copiesToBurn: 3, succeeded: true, pool: &pool,
                                                  mode: .autoAssign, autoLoadNextDisc: true)
        XCTAssertEqual([first, second, third], [.waitForNextBlank(completedCopy: 1, totalCopies: 6),
                                                .waitForNextBlank(completedCopy: 2, totalCopies: 6),
                                                .waitForNextBlank(completedCopy: 3, totalCopies: 6)])
    }
}
