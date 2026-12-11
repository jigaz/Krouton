import Foundation
import OpticalCore

// MARK: - VerifyHarness — Suite 23: Burn Claim Ledger and Non-Stranding Pool

extension VerifyHarness {
    mutating func runVerifyBurnClaimLedgerSuite() {
        self.runSuite("23. Late-Binding BurnClaimLedger & Non-Stranding Pool") { h in
            let dFast = DriveID("b1-24x")
            let dSlow = DriveID("b2-10x")
            var ledger = BurnClaimLedger(discs: Array(1...7), drivesFastestFirst: [dFast, dSlow])
            _ = ledger.offer(to: dFast)
            _ = ledger.offer(to: dSlow) // Burner 2 peeks Disc 2, but its tray is never touched
            for _ in 1...7 {
                _ = ledger.offer(to: dFast)
                let committed = ledger.commit(drive: dFast)
                h.check(committed != nil, "Burner 1 must always be able to commit the next disc")
                ledger.release(drive: dFast, succeeded: true, requeue: false)
            }
            h.check(ledger.isDrained && ledger.finished.sorted() == Array(1...7),
                    "An untouched Burner 2 tray must never hold Disc 2 hostage: Burner 1 completes all 7 discs")

            var race = BurnClaimLedger(discs: [1, 2], drivesFastestFirst: [dFast, dSlow])
            _ = race.offer(to: dFast)
            _ = race.offer(to: dSlow)
            let c1 = race.commit(drive: dFast)
            let c2 = race.commit(drive: dSlow)
            h.check(c1 != nil && c2 != nil && c1 != c2, "Simultaneous commits across two drives must never receive the same disc")
        }
    }
}
