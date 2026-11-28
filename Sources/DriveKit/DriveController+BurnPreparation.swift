import Foundation
import OpticalCore

// MARK: - Preparing a Burn, and Abort

@MainActor
extension DriveController {
    /// Abort: asks the drive to stop a burn, says that an erase can't be interrupted, or, while
    /// other work holds the bank (`beginBankWork`), says it stops once that work ends. Each call is
    /// counted in `abortRequestCount`, so work that runs in steps (Run All over the destination
    /// queue, a burn whose disc image is still being built, a rip) sees an abort that came between
    /// its steps, when there was nothing for the drive to stop.
    public func abortActiveBurn() {
        abortRequestCount += 1
        stopActiveOperation()
    }

    /// Shows the bank as busy while the app builds what a burn will write (a disc image, an
    /// audio CD's tracks), which can take many minutes: the burn button offers Abort, the Mac
    /// stays awake and a multi-disc set can't take the drives meanwhile. Pair it with
    /// `endPreparingBurn(since:)`.
    /// - Returns: the abort count now. Once `abortRequestCount` differs, Abort was chosen.
    public func beginPreparingBurn(_ phase: String) -> Int {
        beginBankWork(phase)
    }

    /// Ends `beginPreparingBurn`. The bank stays busy while a burn, an erase or other bank work
    /// runs; after an abort the phase says so.
    public func endPreparingBurn(since abortCount: Int) {
        endBankWork(since: abortCount)
    }

    // MARK: - Bank Work

    /// Shows the bank as busy for work that Abort can't stop part-way, such as a rip or an image
    /// being built: the bank stays busy until `endBankWork(since:)`, even after Abort, and the
    /// work checks `abortRequestCount` between its steps.
    /// - Returns: the abort count now. Once `abortRequestCount` differs, Abort was chosen.
    @discardableResult
    public func beginBankWork(_ phase: String) -> Int {
        holdBankWork()
        activeJobPhase = phase
        activeJobDetail = ""
        activeJobProgress = 0
        return abortRequestCount
    }

    /// Ends `beginBankWork`. The bank goes idle once nothing else holds it.
    public func endBankWork(since abortCount: Int) {
        releaseBankWork()
        guard !isExecutingQueue else { return }
        activeJobProgress = 0
        if abortRequestCount == abortCount {
            activeJobPhase = "Idle"
        } else {
            activeJobPhase = "Operation Aborted by User"
            activeJobDetail = ""
        }
    }

    /// Counts one piece of bank work and marks the bank busy, leaving the phase as it is.
    func holdBankWork() {
        bankWorkCount += 1
        isExecutingQueue = true
    }

    /// Drops one piece of bank work. The bank goes idle only when no other work, burn or erase
    /// holds it, so an abort in between never shows a busy drive as idle.
    func releaseBankWork() {
        bankWorkCount = max(0, bankWorkCount - 1)
        isExecutingQueue = bankIsHeld
    }

    /// True while bank work, a burn or an erase holds the bank.
    var bankIsHeld: Bool {
        bankWorkCount > 0 || activeBurnSession != nil || activeEraseSession != nil
    }
}
