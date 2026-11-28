import Foundation

/// Builds drive identifiers that stay unique when two identical drives are attached.
public enum DriveIdentity {
    static func baseID(vendor: String, product: String, firmware: String) -> String {
        "\(vendor)-\(product)-\(firmware)"
    }

    /// Returns one identifier per input, in the same order.
    ///
    /// A drive whose base identifier is unique keeps it unchanged, so identifiers
    /// already saved in sessions and queue items stay valid. Drives that share a
    /// base identifier are ordered by IORegistry path (which follows the port they
    /// are plugged into); the first keeps the base identifier and the rest get
    /// "#2", "#3", ... appended.
    public static func uniqueIDs(baseIDs: [String], registryPaths: [String]) -> [String] {
        var result = baseIDs
        var indicesByBase: [String: [Int]] = [:]
        for (index, base) in baseIDs.enumerated() {
            indicesByBase[base, default: []].append(index)
        }
        for (base, indices) in indicesByBase where indices.count > 1 {
            let ordered = indices.sorted { lhs, rhs in
                let lhsPath = lhs < registryPaths.count ? registryPaths[lhs] : ""
                let rhsPath = rhs < registryPaths.count ? registryPaths[rhs] : ""
                return lhsPath == rhsPath ? lhs < rhs : lhsPath < rhsPath
            }
            for (rank, index) in ordered.enumerated() where rank > 0 {
                result[index] = "\(base)#\(rank + 1)"
            }
        }
        return result
    }
}
