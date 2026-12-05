import Foundation

// MARK: - Burn telemetry

/// One point of a burn's speed graph.
public struct BurnTelemetrySample: Identifiable, Hashable, Sendable {
    public let id: UUID
    /// How far the burn was, 0 to 1.
    public let progressFraction: Double
    /// Write speed as a multiple of the medium's 1x.
    public let speedMultiplierX: Double
    /// Always 0 today: DiscRecording doesn't report spindle speed.
    public let spindleRPM: Double
    // periphery:ignore - kept with each graph point, next to the multiple it was measured as.
    /// Write speed in KB/s, as DiscRecording reports it.
    public let throughputKBs: Double

    public init(
        id: UUID = UUID(),
        progressFraction: Double,
        speedMultiplierX: Double,
        spindleRPM: Double,
        throughputKBs: Double
    ) {
        self.id = id
        self.progressFraction = progressFraction
        self.speedMultiplierX = speedMultiplierX
        self.spindleRPM = spindleRPM
        self.throughputKBs = throughputKBs
    }
}

/// One drive's progress through a run of copies of the same disc.
public struct BatchBurnState: Identifiable, Hashable, Sendable {
    /// The drive's ID.
    public let id: String
    /// The drive's display name.
    public var driveName: String
    /// The copy being burned, from 1.
    public var currentCopyIndex: Int
    /// How many copies the run makes.
    public var totalCopies: Int
    /// True while the drive waits for the next blank disc.
    public var isWaitingForBlankDisc: Bool
    /// True once the burned disc was ejected.
    public var hasDetectedDiscEject: Bool = false
    /// Seconds until the next copy starts, while counting down.
    public var countdownSecondsRemaining: Int?
    /// One line of status, for display.
    public var statusMessage: String

    public init(
        id: String,
        driveName: String,
        currentCopyIndex: Int = 1,
        totalCopies: Int = 1,
        isWaitingForBlankDisc: Bool = false,
        countdownSecondsRemaining: Int? = nil,
        statusMessage: String = "Ready"
    ) {
        self.id = id
        self.driveName = driveName
        self.currentCopyIndex = currentCopyIndex
        self.totalCopies = totalCopies
        self.isWaitingForBlankDisc = isWaitingForBlankDisc
        self.countdownSecondsRemaining = countdownSecondsRemaining
        self.statusMessage = statusMessage
    }
}

/// Live state of one drive for the burn graph ("phase scope"): progress, speeds and the graph's
/// samples.
public struct DrivePhaseScopeTelemetry: Identifiable, Hashable, Sendable {
    /// The drive's ID.
    public let id: String
    /// The drive's display name.
    public var driveName: String
    /// True while a job runs on the drive.
    public var isActive: Bool
    /// True when the user pinned the graph into the workspace.
    public var isManuallyPinnedInline: Bool
    /// True while the graph is open in its own window.
    public var isFloatingWindowOpen: Bool
    /// What the drive is doing, such as "Writing track 2".
    public var phaseTitle: String
    /// Progress of the current job, 0 to 1.
    public var progressFraction: Double
    /// Write speed now, as a multiple of 1x.
    public var currentSpeedX: Double
    /// Write speed now, in KB/s.
    public var currentSpeedKBs: Double
    /// The highest speed seen in this job.
    public var peakSpeedX: Double
    /// The average of the samples so far.
    public var averageSpeedX: Double
    /// The speed the burn asked for, as a multiple of 1x: 0 for the drive's maximum, nil for a
    /// job with no target speed (an erase, a read).
    public var targetSpeedX: Double?
    /// Always 0 today: DiscRecording doesn't report spindle speed.
    public var currentSpindleRPM: Int
    /// The sector being written, when known.
    public var currentSectorLBA: Int64
    /// Sectors the job writes.
    public var totalSectorsLBA: Int64
    /// The drive's buffer fill, in percent; 0 while DiscRecording doesn't report it.
    public var bufferFillPercent: Double
    /// The laser wavelength for the medium, for display (derived from the media type).
    public var laserWavelengthText: String
    /// The write strategy, for display.
    public var writeStrategyText: String
    /// Seconds since the job started.
    public var elapsedSeconds: Int
    /// The graph's points, in order of progress.
    public var samples: [BurnTelemetrySample]

    public init(
        id: String,
        driveName: String,
        isActive: Bool = false,
        isManuallyPinnedInline: Bool = false,
        isFloatingWindowOpen: Bool = false,
        phaseTitle: String = "Idle",
        progressFraction: Double = 0.0,
        currentSpeedX: Double = 0.0,
        currentSpeedKBs: Double = 0.0,
        peakSpeedX: Double = 0.0,
        averageSpeedX: Double = 0.0,
        targetSpeedX: Double? = nil,
        currentSpindleRPM: Int = 0,
        currentSectorLBA: Int64 = 0,
        totalSectorsLBA: Int64 = 359_847,
        bufferFillPercent: Double = 98.0,
        laserWavelengthText: String = "780 nm IR",
        writeStrategyText: String = "P-CAV",
        elapsedSeconds: Int = 0,
        samples: [BurnTelemetrySample] = []
    ) {
        self.id = id
        self.driveName = driveName
        self.isActive = isActive
        self.isManuallyPinnedInline = isManuallyPinnedInline
        self.isFloatingWindowOpen = isFloatingWindowOpen
        self.phaseTitle = phaseTitle
        self.progressFraction = progressFraction
        self.currentSpeedX = currentSpeedX
        self.currentSpeedKBs = currentSpeedKBs
        self.peakSpeedX = peakSpeedX
        self.averageSpeedX = averageSpeedX
        self.targetSpeedX = targetSpeedX
        self.currentSpindleRPM = currentSpindleRPM
        self.currentSectorLBA = currentSectorLBA
        self.totalSectorsLBA = totalSectorsLBA
        self.bufferFillPercent = bufferFillPercent
        self.laserWavelengthText = laserWavelengthText
        self.writeStrategyText = writeStrategyText
        self.elapsedSeconds = elapsedSeconds
        self.samples = samples
    }

    /// Roughly where the laser is, in mm from the disc's centre: 24 mm at the start of the data
    /// area, 58 mm at the end.
    public var radialMillimeters: Double {
        24.0 + (34.0 * min(1.0, max(0.0, progressFraction)))
    }

    /// Adds a graph point without letting progress go backwards: a point within 0.3 % of the
    /// last one replaces it, a small step back is held at the last progress, and a step back of
    /// more than 8 % (a new pass, such as verify) starts the graph again.
    public mutating func appendMonotonicSample(
        rawFraction: Double,
        speedX: Double,
        rpm: Int,
        kbs: Double
    ) {
        let clamped = min(1.0, max(0.0, rawFraction))
        if let last = samples.last {
            if clamped < last.progressFraction - 0.08 {
                samples.removeAll()
                peakSpeedX = speedX
            } else if abs(clamped - last.progressFraction) < 0.003 {
                samples[samples.count - 1] = BurnTelemetrySample(
                    progressFraction: last.progressFraction,
                    speedMultiplierX: speedX,
                    spindleRPM: Double(rpm),
                    throughputKBs: kbs
                )
                progressFraction = last.progressFraction
                let sumX = samples.reduce(0.0) { $0 + $1.speedMultiplierX }
                averageSpeedX = sumX / Double(max(1, samples.count))
                return
            }
        }
        let monotonicFrac = max(samples.last?.progressFraction ?? 0.0, clamped)
        progressFraction = monotonicFrac
        samples.append(BurnTelemetrySample(
            progressFraction: monotonicFrac,
            speedMultiplierX: speedX,
            spindleRPM: Double(rpm),
            throughputKBs: kbs
        ))
        let sumX = samples.reduce(0.0) { $0 + $1.speedMultiplierX }
        averageSpeedX = sumX / Double(max(1, samples.count))
    }

    /// The most graph points `appendBoundedSample` keeps: the graph is a few hundred points wide.
    public static let maxBoundedSamples = 400

    /// Adds a graph point from a source that reports progress as it is (Krouton Server's
    /// telemetry), keeping the graph a few kilobytes however long the burn runs and however often
    /// it reports: a point within 0.3 % of the last one replaces it, and past `maxBoundedSamples`
    /// every second older point is dropped (the newest is always kept).
    public mutating func appendBoundedSample(_ sample: BurnTelemetrySample) {
        if let last = samples.last, abs(sample.progressFraction - last.progressFraction) < 0.003 {
            samples[samples.count - 1] = sample
            return
        }
        samples.append(sample)
        guard samples.count > Self.maxBoundedSamples else { return }
        let lastIndex = samples.count - 1
        var thinned: [BurnTelemetrySample] = []
        thinned.reserveCapacity(samples.count / 2 + 1)
        for (offset, kept) in samples.enumerated() where offset % 2 == 0 || offset == lastIndex {
            thinned.append(kept)
        }
        samples = thinned
    }
}

// MARK: - Burn reports

/// The summary shown after a burn: what was written, how fast, and what to do if it failed.
public struct BurnSessionReport: Identifiable, Hashable, Sendable {
    public let id: UUID
    /// True when the burn finished without error.
    public let isSuccess: Bool
    public let title: String
    public let summary: String
    public let driveModel: String
    public let firmwareRevision: String
    public let mediaFormattedName: String
    /// What the report is about: the disc's volume label for a burn, the file written for an
    /// image or a conversion, or the operation ("Erase Operation") for an erase.
    public let subject: String
    public let sectorsWrittenLBA: Int64
    public let bytesWritten: Int64
    public let averageSpeedText: String
    public let peakSpeedText: String
    public let elapsedDurationText: String
    /// What to try next, for a failed burn.
    public let diagnosticAdvice: String
    /// Set for a disc image save, whether it worked or not: the files it wrote, in order (empty
    /// when none was finished). Nil for burns and everything else that uses a drive. A report
    /// with files shows them instead of the drive, speed and archival rows.
    public let savedImageFiles: [SavedImageFile]?

    public init(
        id: UUID = UUID(),
        isSuccess: Bool,
        title: String,
        summary: String,
        driveModel: String,
        firmwareRevision: String,
        mediaFormattedName: String,
        subject: String,
        sectorsWrittenLBA: Int64,
        bytesWritten: Int64,
        averageSpeedText: String,
        peakSpeedText: String,
        elapsedDurationText: String,
        diagnosticAdvice: String,
        savedImageFiles: [SavedImageFile]? = nil
    ) {
        self.id = id
        self.isSuccess = isSuccess
        self.title = title
        self.summary = summary
        self.driveModel = driveModel
        self.firmwareRevision = firmwareRevision
        self.mediaFormattedName = mediaFormattedName
        self.subject = subject
        self.sectorsWrittenLBA = sectorsWrittenLBA
        self.bytesWritten = bytesWritten
        self.averageSpeedText = averageSpeedText
        self.peakSpeedText = peakSpeedText
        self.elapsedDurationText = elapsedDurationText
        self.diagnosticAdvice = diagnosticAdvice
        self.savedImageFiles = savedImageFiles
    }
}

/// A file a disc image save wrote: a .cue, its .bin, an .iso or a .dmg.
public struct SavedImageFile: Hashable, Sendable {
    /// Where the file is.
    public let url: URL
    /// Its size in bytes.
    public let bytes: Int64

    public init(url: URL, bytes: Int64) {
        self.url = url
        self.bytes = bytes
    }

    /// The file's name.
    public var name: String { url.lastPathComponent }
}

/// Something that holds live drive telemetry keyed by drive ID (the drive bank).
@MainActor
public protocol DriveTelemetryStore: AnyObject, Sendable {
    /// Telemetry per drive ID.
    var driveTelemetry: [String: DrivePhaseScopeTelemetry] { get set }
}

// MARK: - The Result in One Line

extension BurnSessionReport {
    /// What a finished burn measured, for its notification banner: "24.0x average · 04:12".
    /// Nil when nothing was measured (refusals, burns that never reached the disc).
    public var resultLine: String? {
        // The speed texts read "24.0x (3600 KB/s)"; the banner keeps the "24.0x".
        let speed = averageSpeedText.components(separatedBy: " (").first ?? ""
        let measuredSpeed = speed.hasSuffix("x") && (Double(speed.dropLast()) ?? 0) > 0
        let measuredTime = elapsedDurationText.contains(":") && elapsedDurationText != "00:00"
        switch (measuredSpeed, measuredTime) {
        case (true, true): return "\(speed) average · \(elapsedDurationText)"
        case (true, false): return "\(speed) average"
        case (false, true): return elapsedDurationText
        case (false, false): return nil
        }
    }
}
