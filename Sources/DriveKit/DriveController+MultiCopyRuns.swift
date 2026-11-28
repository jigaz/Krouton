import Foundation
import OpticalCore

// MARK: - Multi-Copy Runs

@MainActor
extension DriveController {
    /// After copy `completedCopy` of `totalCopies`, watches the drive for the disc to be ejected
    /// and a blank inserted, counts down, then calls `onFireNextCopy`. When the countdown ends
    /// while another job has the bank (Run All's next card, an erase), the copy waits for it and
    /// starts once the bank is free, unless Abort is chosen meanwhile. `onCancel` is called
    /// instead of `onFireNextCopy` when the run ends early: Cancel Batch, Abort while waiting,
    /// or another run taking over the drive.
    public func startBatchAutoLoadMonitor(
        for driveID: String,
        completedCopy: Int,
        totalCopies: Int,
        countdownSeconds: Int = 5,
        onFireNextCopy: @escaping @MainActor () -> Void,
        onCancel: @escaping @MainActor () -> Void = {}
    ) {
        let resolved = driveForID(driveID)
        let key = resolved?.id ?? driveID
        guard !key.isEmpty else {
            onCancel()
            return
        }
        let name = resolved?.displayName ?? "Optical Burner"
        // A run already waiting on this drive loses it to this one.
        batchCancelHandlers.removeValue(forKey: key)?()
        batchCancelHandlers[key] = onCancel
        batchWaitAbortCounts.removeValue(forKey: key)
        copyRunDriveIDs.insert(key)

        // 1. Eject the finished copy so the operator can drop in the next blank disc
        ejectDrive(id: key)

        let nextCopy = completedCopy + 1
        batchStates[key] = BatchBurnState(
            id: key,
            driveName: name,
            currentCopyIndex: nextCopy,
            totalCopies: totalCopies,
            isWaitingForBlankDisc: true,
            countdownSecondsRemaining: nil,
            statusMessage: "Copy \(completedCopy)/\(totalCopies) Ejected — Insert Blank Disc #\(nextCopy) to Auto-Start",
            bitsetDVDROMActive: false
        )
        hardwareStatusLog = "[Duplication Station] Copy \(completedCopy)/\(totalCopies) complete on \(name). Waiting for Blank Disc #\(nextCopy)..."

        batchCountdownTimers[key]?.invalidate()

        batchCountdownTimers[key] = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self, var st = self.batchStates[key] else {
                    self?.batchCountdownTimers[key]?.invalidate()
                    self?.batchCountdownTimers.removeValue(forKey: key)
                    return
                }
                self.refreshDrives()
                // Exact match only: never read another drive's tray, and never count a written disc as a blank.
                let currentDrive = self.availableDrives.first { $0.id == key }
                let mediaNowPresent = currentDrive?.isMediaPresent ?? false
                let blankNowPresent = mediaNowPresent && (currentDrive?.isMediaBlank ?? false)

                if !mediaNowPresent {
                    st.hasDetectedDiscEject = true
                    self.batchStates[key] = st
                }

                if let remaining = st.countdownSecondsRemaining {
                    if !blankNowPresent { // disc pulled or swapped during the countdown
                        st.isWaitingForBlankDisc = true
                        st.countdownSecondsRemaining = nil
                        st.statusMessage = "Countdown Cancelled — Insert Blank Disc #\(nextCopy) to Auto-Start"
                        self.batchStates[key] = st
                        self.batchWaitAbortCounts.removeValue(forKey: key)
                    } else if remaining <= 1 {
                        if self.isExecutingQueue {
                            self.holdCopyUntilBankIsFree(key, state: st, nextCopy: nextCopy, totalCopies: totalCopies)
                            return
                        }
                        self.batchCountdownTimers[key]?.invalidate()
                        self.batchCountdownTimers.removeValue(forKey: key)
                        // The wait is over: a state left here kept the card's banner, and its
                        // Use the Disc in the Drive button, up through the burn and after the last copy.
                        self.batchStates.removeValue(forKey: key)
                        self.batchWaitAbortCounts.removeValue(forKey: key)
                        self.batchCancelHandlers.removeValue(forKey: key)
                        onFireNextCopy()
                    } else {
                        st.countdownSecondsRemaining = remaining - 1
                        st.statusMessage = "Blank Disc Locked — Auto-Starting Copy #\(nextCopy)/\(totalCopies) in \(remaining - 1)s..."
                        self.batchStates[key] = st
                    }
                } else if st.hasDetectedDiscEject && mediaNowPresent && !blankNowPresent {
                    st.statusMessage = "Disc in \(name) Is Not Blank — Swap It for Blank Disc #\(nextCopy)"
                    self.batchStates[key] = st
                } else if st.hasDetectedDiscEject && blankNowPresent {
                    let startSec = max(1, countdownSeconds)
                    st.isWaitingForBlankDisc = false
                    st.countdownSecondsRemaining = startSec
                    st.statusMessage = "Blank Disc Locked — Auto-Starting Copy #\(nextCopy)/\(totalCopies) in \(startSec)s..."
                    self.batchStates[key] = st
                }
            }
        }
        // The countdown shows whole seconds; a little slack lets macOS batch the wakeup.
        batchCountdownTimers[key]?.tolerance = 0.1
    }

    /// The card's "Use the Disc in the Drive" button: the operator has already put the next blank
    /// in, so don't wait for the tray to report an eject first. Nothing else is skipped: the
    /// Auto-Load monitor still checks that the disc is blank, counts down, and starts the copy
    /// through the same path, which never overwrites a written disc.
    public func acceptDiscAlreadyInDrive(for driveID: String) {
        let key = driveForID(driveID)?.id ?? driveID
        guard var state = batchStates[key], state.countdownSecondsRemaining == nil else { return }
        state.hasDetectedDiscEject = true
        state.statusMessage = "Checking the Disc in \(state.driveName)..."
        batchStates[key] = state
    }

    // MARK: - Copy Runs and Run All

    /// True while `driveID` has an Auto-Load multi-copy run in progress: a copy waits for a
    /// blank or the bank, or burns. Run All waits for such a drive rather than burn another
    /// card's disc on the blank meant for the next copy.
    public func isInCopyRun(_ driveID: String) -> Bool {
        copyRunDriveIDs.contains(driveForID(driveID)?.id ?? driveID)
    }

    /// Called when an Auto-Load copy has ended. Ends the drive's copy run unless that copy started
    /// waiting for the next blank (`startBatchAutoLoadMonitor`).
    public func endCopyRun(for driveID: String) {
        let key = driveForID(driveID)?.id ?? driveID
        guard batchStates[key] == nil else { return }
        copyRunDriveIDs.remove(key)
    }

    /// Stops a multi-copy run on a drive.
    public func cancelBatchDuplication(for driveID: String) {
        let resolved = driveForID(driveID)
        let key = resolved?.id ?? driveID
        endBatchRun(key)
        hardwareStatusLog = "[Duplication Station] Cancelled multi-copy batch on \(resolved?.displayName ?? driveID)."
    }

    // MARK: - Waiting for the Bank

    /// The countdown is over but another job has the bank: keeps the blank and the card's banner,
    /// and checks again each second. Abort while waiting ends the run, as it ends Run All.
    private func holdCopyUntilBankIsFree(_ key: String, state: BatchBurnState, nextCopy: Int, totalCopies: Int) {
        let abortsWhenWaitStarted = batchWaitAbortCounts[key] ?? abortRequestCount
        batchWaitAbortCounts[key] = abortsWhenWaitStarted
        guard abortRequestCount == abortsWhenWaitStarted else {
            endBatchRun(key)
            hardwareStatusLog = "[Duplication Station] Copy \(nextCopy)/\(totalCopies) on \(state.driveName) was not started: Abort was chosen while it waited for the current job."
            return
        }
        var waiting = state
        waiting.countdownSecondsRemaining = 0
        waiting.statusMessage = "Blank Disc #\(nextCopy) Ready — Copy \(nextCopy)/\(totalCopies) Starts When the Current Job Finishes"
        batchStates[key] = waiting
    }

    /// Ends a drive's multi-copy run without starting its next copy, and tells its owner.
    private func endBatchRun(_ key: String) {
        batchCountdownTimers[key]?.invalidate()
        batchCountdownTimers.removeValue(forKey: key)
        batchStates.removeValue(forKey: key)
        batchWaitAbortCounts.removeValue(forKey: key)
        copyRunDriveIDs.remove(key)
        batchCancelHandlers.removeValue(forKey: key)?()
    }
}
