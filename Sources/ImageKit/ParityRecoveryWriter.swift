import Foundation

// MARK: - PAR2 Recovery Files

/// Why recovery files couldn't be written. The descriptions are for the user.
enum ParityError: Error, LocalizedError, Sendable, Equatable {
    case par2Missing
    case failed(Int32)

    var errorDescription: String? {
        switch self {
        case .par2Missing:
            return "Recovery files need par2 (Homebrew: brew install par2). Or set PAR2 to Off to burn without them. Nothing was written."
        case .failed(let status):
            return "par2 stopped with status \(status) while writing the recovery files. Nothing was written."
        }
    }
}

/// Writes PAR2 recovery files for a folder that is about to be burned, so a scratched M-DISC
/// can be repaired from the disc itself (`par2 repair KROUTON_RECOVERY.par2`).
///
/// Programmer's notes: par2cmdline runs with an explicit argument array (no shell). `-R` takes
/// the folder recursively and `-B` makes the stored names relative to it, so the set still
/// matches when the disc mounts elsewhere. `-n1` keeps one recovery file beside the index.
public enum ParityRecoveryWriter {
    /// The first par2 found in Homebrew's or the system's bin folders, or nil.
    public static func locatePar2() -> URL? {
        for candidate in ["/opt/homebrew/bin/par2", "/usr/local/bin/par2", "/usr/bin/par2"]
        where FileManager.default.isExecutableFile(atPath: candidate) {
            return URL(fileURLWithPath: candidate)
        }
        return nil
    }

    /// The par2 arguments for `percent` % redundancy over `folder`.
    public static func arguments(folder: URL, percent: Int) -> [String] {
        ["create", "-q", "-q", "-R", "-r\(percent)", "-n1", "-B", folder.path,
         folder.appendingPathComponent("KROUTON_RECOVERY.par2").path, folder.path]
    }

    /// Adds the recovery files to `folder`. Blocking: call it off the main actor.
    /// - Throws: `CancellationError` once `cancellation` stops par2 (Abort: SIGTERM, then
    ///   SIGKILL); the recovery files it had started are deleted first.
    public static func addRecovery(
        to folder: URL, percent: Int, par2: URL?, cancellation: ImageBuildCancellation = ImageBuildCancellation()
    ) throws {
        guard percent > 0 else { return }
        guard let par2 else { throw ParityError.par2Missing }
        // Through ImageToolProcess: `.userInitiated` set on the process (the burn waits for these
        // files), output discarded so nothing can fill a pipe.
        let status: Int32
        do {
            status = try ImageToolProcess.run(
                executableURL: par2, arguments: arguments(folder: folder, percent: percent),
                cancellation: cancellation)
        } catch is CancellationError {
            removeRecoveryFiles(in: folder)
            throw CancellationError()
        }
        guard status == 0 else { throw ParityError.failed(status) }
    }

    /// Deletes the `KROUTON_RECOVERY*.par2` files at the top of `folder`.
    static func removeRecoveryFiles(in folder: URL) {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where name.hasPrefix("KROUTON_RECOVERY") && name.lowercased().hasSuffix(".par2") {
            try? fm.removeItem(at: folder.appendingPathComponent(name))
        }
    }
}
