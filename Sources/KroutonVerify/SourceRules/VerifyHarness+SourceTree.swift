import Foundation

// MARK: - VerifyHarness — Source Tree

/// Where the source-rule suites (1 and 2) read the code from.
extension VerifyHarness {
    static let sourcesURL = VerifyHarness.repositoryRoot.appendingPathComponent("Sources")

    /// Every `.swift` file under `Sources/`, sorted by path.
    static func allSwiftSourceFiles() -> [URL] {
        var files: [URL] = []
        if let enumerator = FileManager.default.enumerator(at: sourcesURL, includingPropertiesForKeys: nil) {
            for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
                files.append(fileURL)
            }
        }
        return files.sorted { $0.path < $1.path }
    }
}
