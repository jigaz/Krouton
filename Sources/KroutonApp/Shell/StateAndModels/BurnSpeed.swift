import Foundation

// MARK: - Burn Speed

/// A burner card's write speed: the drive's own safe maximum, or one of the speeds the drive
/// offers for the disc in it. DriveKit lists those as text, such as "24x (4234 KB/s)"
/// (`OpticalDriveInfo.availableWriteSpeeds`); the card keeps the numbers, so a card that
/// becomes another kind and back can't carry a rip format or a path into the burn.
enum BurnSpeed: Hashable, Sendable {
    case maxSafe
    case fixed(multiplier: Int, kilobytesPerSecond: Int)

    /// DriveKit's label for the drive's own maximum, always first in a drive's list.
    static let maxSafeDriveLabel = "Max Safe (Auto)"

    /// Reads one of DriveKit's labels ("24x (4234 KB/s)"). Anything else, "Max Safe (Auto)"
    /// included, is the maximum.
    init(driveLabel: String) {
        let label = driveLabel.trimmingCharacters(in: .whitespaces)
        guard let times = label.firstIndex(of: "x"),
              let multiplier = Int(label[..<times]),
              let open = label.firstIndex(of: "("),
              let unit = label.range(of: " KB/s"), open < unit.lowerBound,
              let kilobytes = Int(label[label.index(after: open)..<unit.lowerBound].trimmingCharacters(in: .whitespaces)),
              multiplier > 0, kilobytes > 0
        else {
            self = .maxSafe
            return
        }
        self = .fixed(multiplier: multiplier, kilobytesPerSecond: kilobytes)
    }

    /// The label DriveKit lists and reads back (`DriveController.requestedSpeedKBs(from:)`).
    var driveLabel: String {
        switch self {
        case .maxSafe: return Self.maxSafeDriveLabel
        case .fixed(let multiplier, let kilobytes): return "\(multiplier)x (\(kilobytes) KB/s)"
        }
    }

    /// What the speed menu lists.
    var title: String {
        switch self {
        case .maxSafe: return KroutonL10n.tr("Max Safe (Auto)")
        case .fixed: return driveLabel
        }
    }

    /// What the card's speed button shows: "Max" or "24x".
    var shortTitle: String {
        switch self {
        case .maxSafe: return KroutonL10n.tr("Max")
        case .fixed(let multiplier, _): return "\(multiplier)x"
        }
    }

    /// The speeds a drive offers for the disc in it, the maximum first, from DriveKit's labels.
    static func offered(byDriveLabels labels: [String]) -> [BurnSpeed] {
        var speeds: [BurnSpeed] = [.maxSafe]
        for speed in labels.map(BurnSpeed.init(driveLabel:)) where !speeds.contains(speed) {
            speeds.append(speed)
        }
        return speeds
    }

    /// This speed when the drive offers it for the disc in it, otherwise the maximum. The card
    /// shows this, and the burn uses it, so the two always agree.
    func offered(byDriveLabels labels: [String]) -> BurnSpeed {
        Self.offered(byDriveLabels: labels).contains(self) ? self : .maxSafe
    }
}

// MARK: - Saving

/// Saved as `{"multiplier": 24, "kilobytesPerSecond": 4234}`, or `{}` for the maximum.
extension BurnSpeed: Codable {
    private enum CodingKeys: String, CodingKey {
        case multiplier, kilobytesPerSecond
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let multiplier = try container.decodeIfPresent(Int.self, forKey: .multiplier),
           let kilobytes = try container.decodeIfPresent(Int.self, forKey: .kilobytesPerSecond),
           multiplier > 0, kilobytes > 0 {
            self = .fixed(multiplier: multiplier, kilobytesPerSecond: kilobytes)
        } else {
            self = .maxSafe
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if case .fixed(let multiplier, let kilobytes) = self {
            try container.encode(multiplier, forKey: .multiplier)
            try container.encode(kilobytes, forKey: .kilobytesPerSecond)
        }
    }
}
