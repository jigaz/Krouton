import Foundation
import OpticalCore

// MARK: - Multi-Copy Runs

@MainActor
extension DriveController {
    /// After copy `completedCopy` of `totalCopies`, watches the drive for the disc to be ejected
    /// and a blank inserted, counts down, then calls `onFireNextCopy`.
    public func startBatchAutoLoadMonitor(
        for driveID: String,
        completedCopy: Int,
        totalCopies: Int,
        countdownSeconds: Int = 5,
        onFireNextCopy: @escaping @MainActor () -> Void
    ) {
        let resolved = driveForID(driveID)
        let key = resolved?.id ?? driveID
        guard !key.isEmpty else { return }
        let name = resolved?.displayName ?? "Optical Burner"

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
                    } else if remaining <= 1 {
                        self.batchCountdownTimers[key]?.invalidate()
                        self.batchCountdownTimers.removeValue(forKey: key)
                        // The wait is over: a state left here kept the card's banner, and its
                        // Use the Disc in the Drive button, up through the burn and after the last copy.
                        self.batchStates.removeValue(forKey: key)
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

    /// Stops a multi-copy run on a drive.
    public func cancelBatchDuplication(for driveID: String) {
        let resolved = driveForID(driveID)
        let key = resolved?.id ?? driveID
        batchCountdownTimers[key]?.invalidate()
        batchCountdownTimers.removeValue(forKey: key)
        batchStates.removeValue(forKey: key)
        hardwareStatusLog = "[Duplication Station] Cancelled multi-copy batch on \(resolved?.displayName ?? driveID)."
    }
}
