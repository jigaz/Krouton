import DriveKit
import Foundation
import Observation
import OpticalCore
import RescueKit
import os

// MARK: - Rescue Controller

/// Runs a disc rescue and keeps its map on screen and on disk. The image and its mapfile sit side
/// by side (`Name.iso`, `Name.iso.map`); starting again with the same name and the same disc
/// resumes where it stopped. Another disc, or a name whose image is finished, gets the next free
/// name (`Name 2.iso`): nothing already saved is written over (`RescueDestination`).
@Observable
@MainActor
final class RescueController {
    var map: RescueMap?
    var isRunning = false
    var status = "Insert the damaged disc, choose where to save the image, and start."
    var outputFolder: URL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        ?? FileManager.default.temporaryDirectory
    var imageName = "Rescued Disc"
    var retryPasses = 1
    /// Whether the last run copied every sector. False while one runs, and after a failed or
    /// stopped one.
    private(set) var lastRunCopiedEverySector = false
    /// The image the last run wrote: `imageURL`, or the numbered name it got when that was taken.
    /// Nil until a run has found its name.
    private(set) var savedImageURL: URL?
    /// The name of the last disc Duplicate Disc copied from each drive, by drive. A copy that
    /// stops can leave its disc unmounted, and then nothing else tells the name to carry on with.
    @ObservationIgnored var duplicatedDiscNames: [String: String] = [:]

    @ObservationIgnored private var task: Task<Void, Never>?

    var imageURL: URL { outputFolder.appendingPathComponent(imageName.isEmpty ? "Rescued Disc" : imageName).appendingPathExtension("iso") }

    /// Whether an unfinished copy, its image and its mapfile, is waiting at the chosen name or a
    /// numbered one. Whether it is a copy of the disc in the drive is checked when the rescue starts.
    var canResume: Bool { !RescueDestination.unfinishedCopies(named: imageURL).isEmpty }

    /// Starts a rescue. Returns its task, to wait for the end (a Disc Image File card in Copy
    /// does), or nil when one is already running.
    @discardableResult
    func start(driveID: String?, driveController: DriveController) -> Task<Void, Never>? {
        guard !isRunning else { return nil }
        isRunning = true
        lastRunCopiedEverySector = false
        savedImageURL = nil
        status = "Unmounting the disc and opening the drive…"
        let imageURL = imageURL, plan = RescuePlan(retryPasses: retryPasses)
        // Erase and Eject are refused on the drive being read until the rescue ends: the drive
        // `openDriveForRescue` opens, or every drive when it can't be told which.
        let readDriveID = (driveID?.isEmpty == false ? driveID : nil) ?? driveController.selectedDrive?.id
        let driveHold = driveController.holdDrives(readDriveID.map { Set([$0]) }, for: DriveHoldReason.rescue)
        task = Task { @MainActor [self] in
            defer {
                driveController.releaseDrives(driveHold)
                self.isRunning = false
                self.task = nil
            }
            let session: MMCDeviceSession
            do throws(MMCTransportError) {
                session = try await driveController.openDriveForRescue(driveID: driveID)
            } catch {
                self.status = Self.describe(error)
                return
            }
            let destination: RescueDestination
            switch await Self.destination(named: imageURL, session: session) {
            case .success(let found):
                destination = found
            case .failure(let error):
                await session.close()
                self.status = Self.stopStatus(error)
                return
            }
            // What kept the copy from the name asked for: an image, or a map left without one.
            let kept = FreeFileName.isTaken(imageURL.path) ? imageURL : imageURL.appendingPathExtension("map")
            self.savedImageURL = destination.imageURL
            let outcome = await Self.rescue(session: session, destination: destination, plan: plan) { [weak self] map in
                Task { @MainActor in self?.show(map) }
            }
            await session.close()
            let saved = destination.imageURL.lastPathComponent
            let renamed = saved == imageURL.lastPathComponent ? ""
                : destination.resuming != nil ? " This carried on the unfinished \(saved)."
                : " \(kept.lastPathComponent) was already there and was kept, so this copy is \(saved)."
            switch outcome {
            case .success(let map):
                self.show(map)
                let bad = map.bytes(.badSector) / Int64(DataSector.size)
                self.lastRunCopiedEverySector = map.bytes(.finished) == map.totalBytes
                self.status = bad == 0
                    ? "Every sector was copied. The image is \(saved); eject the disc to use it again.\(renamed)"
                    : "Finished with \(bad) unreadable sector\(bad == 1 ? "" : "s"), saved as zeros in \(saved). Clean the disc or try another drive, then start again with the same name to retry only those.\(renamed)"
            case .failure(let error):
                // A new copy that read nothing leaves no image.
                let hasImage = FileManager.default.fileExists(atPath: destination.imageURL.path)
                if !hasImage { self.savedImageURL = nil }
                self.status = Self.stopStatus(error) + (hasImage ? renamed : "")
            }
        }
        return task
    }

    func stop() {
        task?.cancel()
        status = "Stopping after the current read…"
    }

    private func show(_ map: RescueMap) {
        self.map = map
        let size = Int64(DataSector.size)
        let done = ByteCountFormatter.string(fromByteCount: map.bytes(.finished), countStyle: .file)
        let total = ByteCountFormatter.string(fromByteCount: map.totalBytes, countStyle: .file)
        guard isRunning else { return }
        let phase: String = switch map.phase {
        case .copying: "Copying the readable areas"
        case .trimming: "Trimming the edges of damaged areas"
        case .scraping: "Reading damaged areas one sector at a time"
        case .retrying: "Retrying bad sectors"
        case .finished: "Finishing"
        }
        status = "\(phase): \(done) of \(total) copied, \(map.bytes(.badSector) / size) bad sectors so far."
    }

    /// Why a run ended before its last sector, and how to go on.
    private static func stopStatus(_ error: any Error) -> String {
        if case SectorReadError.driveFailed(let reason) = error {
            return "The drive stopped answering: \(reason). Check its cable and power, then start again with the same name to carry on."
        }
        return error is CancellationError
            ? "Stopped. Start again with the same name to carry on where it stopped."
            : "The rescue stopped: \(error.localizedDescription) Start again with the same name to carry on."
    }

    /// Where the disc in `session` is copied to, off the main actor: the image named `imageURL`
    /// to carry on or create, or the next free name.
    nonisolated private static func destination(
        named imageURL: URL, session: MMCDeviceSession
    ) async -> Result<RescueDestination, any Error> {
        let source = MMCSectorSource(transport: session)
        do {
            let totalBytes = try await source.sectorCount() * Int64(DataSector.size)
            return .success(try await RescueDestination.choose(named: imageURL, source: source, totalBytes: totalBytes))
        } catch {
            return .failure(error)
        }
    }

    /// The rescue itself, off the main actor. Saves the mapfile every few seconds, at the end, and
    /// when the rescue stops early, and passes the map on a few times a second rather than per read.
    nonisolated private static func rescue(
        session: MMCDeviceSession, destination: RescueDestination, plan: RescuePlan,
        progress: @escaping @Sendable (RescueMap) -> Void
    ) async -> Result<RescueMap, any Error> {
        let source = MMCSectorSource(transport: session)
        let saver = MapSaver(url: destination.mapURL)
        do {
            let sectors = try await source.sectorCount()
            let totalBytes = sectors * Int64(DataSector.size)
            // A new image is created, and refused if a file has taken its name since.
            let sink: any SectorSink = try ImageFileSink(url: destination.imageURL, totalBytes: totalBytes,
                                                         keepingExistingData: destination.resuming != nil)
            defer { try? sink.close() }
            let rescuer = DiscRescuer(source: source, sink: sink, plan: plan)
            do {
                let map = try await rescuer.run(resuming: destination.resuming) { map in
                    if saver.record(map) { progress(map) }
                }
                saver.save(map)
                return .success(map)
            } catch {
                // Canceled or the drive failed: keep the newest map, not the one from up to 3 s
                // ago. With no map, nothing was read: the blank image this run created goes, since
                // it would look like a copy and take the name.
                if let latest = saver.latest {
                    saver.save(latest)
                    progress(latest)
                } else if destination.resuming == nil {
                    try? FileManager.default.removeItem(at: destination.imageURL)
                }
                return .failure(error)
            }
        } catch {
            return .failure(error)
        }
    }

    static func describe(_ error: MMCTransportError) -> String {
        switch error {
        case .unavailable(let reason): return reason
        case .checkCondition(let sense?): return "The drive refused: \(sense.meaning)."
        case .checkCondition: return "The drive refused the request."
        }
    }
}

/// Writes the mapfile at most every three seconds, so a crash or a pulled cable loses little, and
/// keeps the newest map so a rescue that stops early can save exactly where it got to.
final class MapSaver: Sendable {
    private struct Clock {
        var lastSave = Date.distantPast
        var lastPublish = Date.distantPast
        var latest: RescueMap?
    }

    let url: URL
    private let clock = OSAllocatedUnfairLock(initialState: Clock())

    init(url: URL) { self.url = url }

    /// The newest map passed to `record`.
    var latest: RescueMap? { clock.withLock { $0.latest } }

    /// Remembers `map`, saves it if three seconds have passed since the last save, and returns
    /// whether it is time to show it again (five times a second at most).
    func record(_ map: RescueMap) -> Bool {
        let now = Date()
        let (saveDue, publishDue) = clock.withLock { state -> (Bool, Bool) in
            state.latest = map
            let saveDue = now.timeIntervalSince(state.lastSave) >= 3
            let publishDue = now.timeIntervalSince(state.lastPublish) >= 0.2
            if saveDue { state.lastSave = now }
            if publishDue { state.lastPublish = now }
            return (saveDue, publishDue)
        }
        if saveDue { save(map) }
        return publishDue
    }

    func save(_ map: RescueMap) {
        try? map.mapfile(comment: "Rescue of \(url.deletingPathExtension().lastPathComponent)").write(to: url, atomically: true, encoding: .utf8)
    }
}
