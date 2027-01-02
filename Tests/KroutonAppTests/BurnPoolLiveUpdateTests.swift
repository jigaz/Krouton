import BurnKit
import DriveKit
import Foundation
import OpticalCore
import XCTest
@testable import KroutonApp

/// Adding a faster burner or raising Copies mid-burn keeps active claims and finished tickets, so
/// every disc is written exactly as often as asked (RACK-02).
@MainActor
final class BurnPoolLiveUpdateTests: XCTestCase {
    private let slow = OpticalDriveInfo(
        id: "drive-slow", vendor: "LG", product: "GP65NB60", firmware: "1.00",
        availableWriteSpeeds: ["8x"])
    private let fast = OpticalDriveInfo(
        id: "drive-fast", vendor: "Pioneer", product: "BDR-XD08", firmware: "1.02",
        availableWriteSpeeds: ["24x"])

    private func makeSpannedStore(discCount: Int) -> (StateStore, DriveController) {
        let store = StateStore()
        store.isHydratingPreferences = true
        store.selectedCategory = .burn
        store.selectedTaskID = FormatID.dataHybrid.rawValue
        store.discVolumeTitle = "ARCHIVE"
        store.stagedFiles = (1...discCount).map { idx in
            StagedFileEntry(
                url: URL(fileURLWithPath: "/tmp/krouton-pool-\(idx).bin"),
                name: "part-\(idx).bin", isDirectory: false,
                byteSize: 100_000_000, itemCount: 1,
                posixPermissions: "0644", modifiedDate: Date(timeIntervalSince1970: 0),
                startsNewDisc: idx > 1)
        }
        store.destinationQueue = [.physicalBurner(driveID: slow.id, driveName: slow.displayName, copies: 1)]
        let controller = DriveController()
        controller.availableDrives = [slow]
        store.syncBurnPoolTickets(driveController: controller)
        return (store, controller)
    }

    func testAddingAFasterBurnerMidBurnWritesEveryDiscOnce() throws {
        let (store, controller) = makeSpannedStore(discCount: 3)
        let slowCardID = try XCTUnwrap(store.destinationQueue.first?.id)

        // Slow burner claims Disc 1 and starts writing.
        guard case .claimed(let firstTicket) = store.withBurnPool({ $0.claim(cardID: slowCardID) }) else {
            return XCTFail("Expected slow burner to claim Disc 1")
        }
        XCTAssertEqual(firstTicket.spannedDiscNumber, 1)
        let startedSlowCard = try XCTUnwrap(store.destinationQueue.first { $0.id == slowCardID })

        // A faster burner connects and joins the pool mid-burn.
        controller.availableDrives = [slow, fast]
        store.poolAllConnectedBurners(driveController: controller)

        let fastCard = try XCTUnwrap(store.destinationQueue.first { $0.targetDriveID == fast.id })
        let slowCardAfterAdd = try XCTUnwrap(store.destinationQueue.first { $0.id == slowCardID })
        XCTAssertTrue(slowCardAfterAdd.isPoolTicketClaimed, "Adding a burner must not drop the burning card's claim")
        XCTAssertEqual(slowCardAfterAdd.assignedPoolTicket?.spannedDiscNumber, 1)
        XCTAssertEqual(fastCard.assignedPoolTicket?.spannedDiscNumber, 2, "The new faster burner should get an unclaimed disc")

        var writtenDiscs: [Int] = []
        // Fast burner claims and finishes Disc 2, then Disc 3.
        for _ in 0..<2 {
            guard case .claimed(let ticket) = store.withBurnPool({ $0.claim(cardID: fastCard.id) }) else {
                return XCTFail("Expected fast burner to claim an unclaimed disc")
            }
            writtenDiscs.append(ticket.spannedDiscNumber)
            let snapshot = try XCTUnwrap(store.destinationQueue.first { $0.id == fastCard.id })
            _ = store.withBurnPool { pool in
                BurnCoordinator.stepAfterBurn(
                    of: snapshot, copiesToBurn: 1, succeeded: true, pool: &pool,
                    mode: .autoAssign, autoLoadNextDisc: false)
            }
        }

        // Slow burner finishes Disc 1.
        writtenDiscs.append(firstTicket.spannedDiscNumber)
        _ = store.withBurnPool { pool in
            BurnCoordinator.stepAfterBurn(
                of: startedSlowCard, copiesToBurn: 1, succeeded: true, pool: &pool,
                mode: .autoAssign, autoLoadNextDisc: false)
        }

        XCTAssertEqual(writtenDiscs.sorted(), [1, 2, 3], "Every disc must be written exactly once")
        XCTAssertEqual(store.completedPoolTicketCount, 3)
        XCTAssertTrue(store.waitingBurnPool.isEmpty)
        XCTAssertTrue(store.destinationQueue.allSatisfy { $0.assignedPoolTicket == nil })
    }

    func testRaisingCopiesMidBurnWritesEveryDiscExactlyAsOftenAsAsked() throws {
        let (store, controller) = makeSpannedStore(discCount: 2)
        let cardID = try XCTUnwrap(store.destinationQueue.first?.id)
        var written: [(disc: Int, copy: Int)] = []

        // Claim and finish Disc 1 (Copy 1).
        guard case .claimed(let disc1) = store.withBurnPool({ $0.claim(cardID: cardID) }) else {
            return XCTFail("Expected claim for Disc 1")
        }
        written.append((disc1.spannedDiscNumber, disc1.copyNumber))
        let started1 = try XCTUnwrap(store.destinationQueue.first { $0.id == cardID })
        _ = store.withBurnPool { pool in
            BurnCoordinator.stepAfterBurn(
                of: started1, copiesToBurn: 1, succeeded: true, pool: &pool,
                mode: .autoAssign, autoLoadNextDisc: false)
        }

        // Claim Disc 2 (Copy 1), then raise Copies from 1 to 2 mid-burn.
        guard case .claimed(let disc2) = store.withBurnPool({ $0.claim(cardID: cardID) }) else {
            return XCTFail("Expected claim for Disc 2")
        }
        XCTAssertEqual(disc2.spannedDiscNumber, 2)
        let started2 = try XCTUnwrap(store.destinationQueue.first { $0.id == cardID })
        store.setPoolTotalCopies(2, driveController: controller)

        let cardAfterRaise = try XCTUnwrap(store.destinationQueue.first { $0.id == cardID })
        XCTAssertTrue(cardAfterRaise.isPoolTicketClaimed, "Raising Copies must keep Disc 2 claimed")
        XCTAssertEqual(cardAfterRaise.assignedPoolTicket?.spannedDiscNumber, 2)
        XCTAssertEqual(store.completedPoolTicketCount, 1, "Raising Copies must keep Disc 1 counted as done")

        // Finish Disc 2 (Copy 1), then drain the rest of the pool.
        written.append((disc2.spannedDiscNumber, disc2.copyNumber))
        _ = store.withBurnPool { pool in
            BurnCoordinator.stepAfterBurn(
                of: started2, copiesToBurn: 2, succeeded: true, pool: &pool,
                mode: .autoAssign, autoLoadNextDisc: false)
        }

        while case .claimed(let ticket) = store.withBurnPool({ $0.claim(cardID: cardID, continuingRun: true) }) {
            written.append((ticket.spannedDiscNumber, ticket.copyNumber))
            let started = try XCTUnwrap(store.destinationQueue.first { $0.id == cardID })
            _ = store.withBurnPool { pool in
                BurnCoordinator.stepAfterBurn(
                    of: started, copiesToBurn: 2, succeeded: true, pool: &pool,
                    mode: .autoAssign, autoLoadNextDisc: false)
            }
            if written.count > 10 { break }
        }

        let disc1Writes = written.filter { $0.disc == 1 }.count
        let disc2Writes = written.filter { $0.disc == 2 }.count
        XCTAssertEqual(disc1Writes, 2, "Disc 1 must be written twice, got \(written)")
        XCTAssertEqual(disc2Writes, 2, "Disc 2 must be written twice, got \(written)")
        XCTAssertEqual(store.completedPoolTicketCount, 4)
        XCTAssertTrue(store.waitingBurnPool.isEmpty)
    }
}
