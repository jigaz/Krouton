import Foundation

// MARK: - DiscImageInspector — Archives

extension DiscImageInspector {
    /// macOS's bsdtar (libarchive) reads zip, 7z and compressed tar archives.
    static let tarURL = URL(fileURLWithPath: "/usr/bin/tar")

    /// Extracts the named members of a zip, 7z or tar archive into `folder`, keeping their paths.
    /// Members are passed after `--` as separate arguments, so no name is ever read as an option,
    /// and no shell is involved. libarchive refuses absolute paths and `..` unless told otherwise.
    public static func extractArchiveMembers(_ members: [String], from archive: URL, into folder: URL) throws {
        guard !members.isEmpty else { return }
        let run = try ImageToolProcess.runCapturing(
            executableURL: tarURL, arguments: ["-x", "-f", archive.path, "-C", folder.path, "--"] + members)
        guard run.status == 0 else {
            let text = run.errorText
            throw NSError(domain: "DiscImageInspector", code: Int(run.status), userInfo: [
                NSLocalizedDescriptionKey: text.isEmpty ? "Could not unpack \(archive.lastPathComponent)." : text,
            ])
        }
    }
}
