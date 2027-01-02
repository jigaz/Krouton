import Foundation
import ImageKit
import Observation
import OpticalCore
import VideoKit
import os

// MARK: - AVCHD Controller

/// Makes a high-definition disc image from video files: ffmpeg converts each file to Blu-ray
/// H.264 + AC-3, Krouton writes the BDMV navigation files from the converted streams, then
/// puts the folder on a UDF 2.50 image, ready for Burn Disc Image.
@Observable
@MainActor
final class AVCHDController {
    var isRunning = false
    var fraction = 0.0
    var status = "Add video files, then make the disc image. Blu-ray players and PlayStation 3, 4 and 5 play it from a DVD."
    var dualLayer = false
    var lastImage: URL?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let canceled = OSAllocatedUnfairLock(initialState: false)

    var capacityBytes: Int64 { dualLayer ? 8_500_000_000 : 4_700_000_000 }

    var ffmpegInstalled: Bool { OpticalDiscVolumeScanner.locateFFmpeg() != nil }

    /// Where finished images go: ~/Movies/Krouton.
    nonisolated static var outputFolder: URL {
        (FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("Krouton")
    }

    func start(sources: [URL], label: String, onImage: @escaping @MainActor (URL) -> Void) {
        guard !isRunning else { return }
        isRunning = true
        fraction = 0
        canceled.withLock { $0 = false }
        let capacity = capacityBytes
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "HD Video" : label
        let asked = Self.fileName(for: name)
        let flag = canceled
        task = Task { @MainActor in
            defer {
                self.isRunning = false
                self.task = nil
            }
            let outcome = await Task.detached(priority: .userInitiated) {
                Self.make(sources: sources, name: name, capacity: capacity, isCancelled: { flag.withLock { $0 } }) { f, text in
                    Task { @MainActor in
                        self.fraction = f
                        self.status = text
                    }
                }
            }.value
            switch outcome {
            case .success(let image):
                self.fraction = 1
                self.lastImage = image
                let kept = image.lastPathComponent == asked ? "" : " \(asked) was already there and was kept."
                self.status = "\(image.lastPathComponent) is ready in Movies › Krouton.\(kept) It's open in Burn Disc Image: put in a blank DVD and burn."
                onImage(image)
            case .failure(let error as AVCHDError) where error == .canceled:
                self.status = "Stopped. Nothing was kept."
            case .failure(let error):
                self.status = error.localizedDescription
            }
        }
    }

    func stop() {
        canceled.withLock { $0 = true }
        status = "Stopping…"
    }

    /// Authors into a temporary folder, images it, and removes the folder.
    nonisolated private static func make(
        sources: [URL], name: String, capacity: Int64,
        isCancelled: @escaping @Sendable () -> Bool,
        progress: @escaping AVCHDAuthoring.Progress
    ) -> Result<URL, any Error> {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("Krouton-AVCHD-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: work) }
        do {
            let disc: AVCHDDisc = try AVCHDAuthoring.author(
                sources: sources, into: work, capacityBytes: capacity,
                progress: { f, text in progress(f * 0.9, text) }, isCancelled: isCancelled)
            progress(0.9, "Writing the UDF 2.50 disc image (\(disc.clips.count) clip\(disc.clips.count == 1 ? "" : "s") at \(disc.videoKbps / 1000) Mbit/s)")
            guard let image = try saveImage(
                of: disc.root, label: name, in: outputFolder, capacity: capacity,
                progress: { progress(0.9 + 0.1 * $0, "Writing the disc image") }, isCancelled: isCancelled) else {
                throw AVCHDError.tooLong(minutes: Int((disc.clips.map(\.analysis.duration).reduce(0, +) / 60).rounded(.up)))
            }
            return .success(image)
        } catch is CancellationError {
            return .failure(AVCHDError.canceled)
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Saving the Image

    /// The image's file name for the disc title `name`.
    nonisolated static func fileName(for name: String) -> String {
        name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") + ".iso"
    }

    /// Writes the image of `root` in `folder`, named after the disc title, or with a number when
    /// that name is taken ("HD Video 2.iso"): nothing already there is replaced. The image is built
    /// beside its final name and moved there only once it is known to fit, so one of more than
    /// `capacity` bytes leaves no file. Returns the image, or nil when it doesn't fit.
    nonisolated static func saveImage(
        of root: URL, label: String, in folder: URL, capacity: Int64,
        progress: (Double) -> Void = { _ in }, isCancelled: () -> Bool = { false }
    ) throws -> URL? {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let free = FreeFileName.first(for: folder.appendingPathComponent(fileName(for: label)).path)
        let image = URL(fileURLWithPath: free)
        let output = try OutputFileReplacement.begin(replacing: [image])
        do {
            let built = try UDFImageWriter.build(folder: root, output: output.stagedURL(for: image), label: label,
                                                 progress: progress, isCancelled: isCancelled)
            guard Int64(built.sectors) * 2048 <= capacity else {
                output.discard()
                return nil
            }
            return try output.commitReplacingNothing().first
        } catch {
            output.discard()
            throw error
        }
    }
}
