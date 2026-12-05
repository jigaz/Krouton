import Foundation
import ImageKit
import OpticalCore

// MARK: - Preparing a Burn, and Abort

@MainActor
extension DriveController {
    /// Abort: asks the drive to stop a burn, says that an erase can't be interrupted, or, while
    /// other work holds the drives (`beginDriveWork`), says it stops once that work ends. Each call is
    /// counted in `abortRequestCount`, so work that runs in steps (Run All over the destination
    /// queue, a burn whose disc image is still being built, a rip) sees an abort that came between
    /// its steps, when there was nothing for the drive to stop.
    public func abortActiveBurn() {
        abortRequestCount += 1
        // Drive work that can be stopped part-way (an image tool, an image being built) stops now.
        for handler in Array(abortHandlers.values) { handler() }
        stopActiveOperation()
    }

    // MARK: - Stopping Drive Work Part-Way

    /// Calls `handler` when Abort is chosen, until `removeAbortHandler` is called with the
    /// returned token. Use it for drive work that can stop part-way, such as `hdiutil`
    /// (`ImageBuildCancellation.cancel`).
    public func addAbortHandler(_ handler: @escaping @MainActor () -> Void) -> UUID {
        let token = UUID()
        abortHandlers[token] = handler
        return token
    }

    /// Stops calling the handler `addAbortHandler` returned `token` for.
    public func removeAbortHandler(_ token: UUID) {
        abortHandlers[token] = nil
    }

    /// Runs `work` in a task of its own that Abort cancels, and waits for it. Cancelling that
    /// task stops `hdiutil` run through ImageKit (`HybridImageBuilder.build`,
    /// `ImageToolProcess.runInBackground`) and Krouton's image writers part-way, when their
    /// workers pass the cancellation on. Cancelling the calling task cancels `work` too.
    public func cancelOnAbort<T: Sendable>(_ work: @escaping @MainActor @Sendable () async -> T) async -> T {
        let task = Task { @MainActor in await work() }
        let token = addAbortHandler { task.cancel() }
        defer { removeAbortHandler(token) }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// Runs blocking `work` (an image tool such as `hdiutil convert` or `attach`) on a background
    /// thread as drive work Abort can stop: the drive controller shows `phase` and offers Abort, which cancels
    /// the `ImageBuildCancellation` handed to `work` (SIGTERM, then SIGKILL after 3 s). The drive controller
    /// goes idle again when `work` returns, however it ends.
    /// - Returns: what `work` returned, or what it threw; `CancellationError` after Abort.
    public func runStoppableDriveWork<T: Sendable>(
        _ phase: String,
        _ work: @escaping @Sendable (ImageBuildCancellation) throws -> T
    ) async -> Result<T, any Error> {
        let abortCount = beginDriveWork(phase)
        let cancellation = ImageBuildCancellation()
        let token = addAbortHandler { cancellation.cancel() }
        let result = await Task.detached(priority: .userInitiated) { () -> Result<T, any Error> in
            do { return .success(try work(cancellation)) } catch { return .failure(error) }
        }.value
        removeAbortHandler(token)
        endDriveWork(since: abortCount)
        return result
    }

    /// Shows the drive controller as busy while the app builds what a burn will write (a disc image, an
    /// audio CD's tracks), which can take many minutes: the burn button offers Abort, the Mac
    /// stays awake and a multi-disc set can't take the drives meanwhile. Pair it with
    /// `endPreparingBurn(since:)`.
    /// - Returns: the abort count now. Once `abortRequestCount` differs, Abort was chosen.
    public func beginPreparingBurn(_ phase: String) -> Int {
        beginDriveWork(phase)
    }

    /// Ends `beginPreparingBurn`. The drive controller stays busy while a burn, an erase or other drive work
    /// runs; after an abort the phase says so.
    public func endPreparingBurn(since abortCount: Int) {
        endDriveWork(since: abortCount)
    }

    // MARK: - Drive Work

    /// Shows the drive controller as busy for work that Abort can't stop part-way, such as a rip or an image
    /// being built: the drive controller stays busy until `endDriveWork(since:)`, even after Abort, and the
    /// work checks `abortRequestCount` between its steps.
    /// - Returns: the abort count now. Once `abortRequestCount` differs, Abort was chosen.
    @discardableResult
    public func beginDriveWork(_ phase: String) -> Int {
        holdDriveWork()
        activeJobPhase = phase
        activeJobDetail = ""
        activeJobProgress = 0
        return abortRequestCount
    }

    /// Ends `beginDriveWork`. The drive controller goes idle once nothing else holds it.
    public func endDriveWork(since abortCount: Int) {
        releaseDriveWork()
        guard !isBusy else { return }
        activeJobProgress = 0
        if abortRequestCount == abortCount {
            activeJobPhase = "Idle"
        } else {
            activeJobPhase = "Operation Aborted by User"
            activeJobDetail = ""
        }
    }

    /// Counts one piece of drive work and marks the drive controller busy, leaving the phase as it is.
    func holdDriveWork() {
        driveWorkCount += 1
        isBusy = true
    }

    /// Drops one piece of drive work. The drive controller goes idle only when no other work, burn or erase
    /// holds it, so an abort in between never shows a busy drive as idle.
    func releaseDriveWork() {
        driveWorkCount = max(0, driveWorkCount - 1)
        isBusy = drivesAreHeld
    }

    /// True while drive work, a burn or an erase holds the drives.
    var drivesAreHeld: Bool {
        driveWorkCount > 0 || activeBurnSession != nil || activeEraseSession != nil
    }
}
