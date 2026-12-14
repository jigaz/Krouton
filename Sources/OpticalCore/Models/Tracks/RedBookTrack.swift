import Foundation

// MARK: - Audio CD Tracks

/// How a track starts on an audio CD. The raw values are display names and are saved in projects.
public enum TrackPregapStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case standard2s = "2.0s Standard Pre-Gap"
    case gapless0s = "0.0s Gapless (Live)"
    case customPause = "Custom INDEX 00 Pause"
    case jamCrossfade = "Equal-Power Crossfade"
    public var id: String { rawValue }
}

/// One track of an audio CD as the burn and CUE code see it, flattened from the Audio CD editor's
/// project.
public struct RedBookTrack: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    /// The source audio file.
    public let url: URL
    /// CD-Text title.
    public var title: String
    /// CD-Text performer.
    public var performer: String
    /// CD-Text songwriter.
    public var songWriter: String
    /// ISO 3901 ISRC, 12 characters without hyphens (written US-KRO-26-00001 for display).
    public var isrcCode: String
    /// The track's length in seconds.
    public var durationSeconds: Double
    /// The pause before the track (INDEX 00), in seconds.
    public var pregapSeconds: Double
    /// How long the track overlaps the one before it, for `.jamCrossfade`.
    public var crossfadeSeconds: Double
    /// How the track starts.
    public var transitionStyle: TrackPregapStyle
    /// Sets the pre-emphasis flag in the track's subcode.
    public var preEmphasisEnabled: Bool
    /// Sets the digital copy permitted flag (SCMS).
    public var copyPermittedSCMS: Bool
    /// The source's sample rate.
    public var sampleRateHz: Int
    /// The source's bits per sample.
    public var bitDepth: Int

    /// The saved keys. Projects keep the names these properties had when they were first saved.
    enum CodingKeys: String, CodingKey {
        case id, url, title, performer, songWriter, isrcCode, durationSeconds
        case pregapSeconds = "preGapSeconds"
        case crossfadeSeconds, transitionStyle, preEmphasisEnabled, copyPermittedSCMS, sampleRateHz, bitDepth
    }

    public init(
        id: UUID = UUID(),
        url: URL,
        title: String,
        performer: String = "Artist",
        songWriter: String = "",
        isrcCode: String = "",
        durationSeconds: Double = 215.0,
        pregapSeconds: Double = 2.0,
        crossfadeSeconds: Double = 0.0,
        transitionStyle: TrackPregapStyle = .standard2s,
        preEmphasisEnabled: Bool = false,
        copyPermittedSCMS: Bool = true,
        sampleRateHz: Int = 44100,
        bitDepth: Int = 16
    ) {
        self.id = id
        self.url = url
        self.title = title
        self.performer = performer
        self.songWriter = songWriter
        self.isrcCode = isrcCode
        self.durationSeconds = durationSeconds
        self.pregapSeconds = pregapSeconds
        self.crossfadeSeconds = crossfadeSeconds
        self.transitionStyle = transitionStyle
        self.preEmphasisEnabled = preEmphasisEnabled
        self.copyPermittedSCMS = copyPermittedSCMS
        self.sampleRateHz = sampleRateHz
        self.bitDepth = bitDepth
    }

    /// Frames the track takes on the disc, including its pause unless it is gapless or crossfaded;
    /// at least one second.
    public var totalRedBookFrames: Int64 {
        let activeGap = (transitionStyle == .gapless0s || transitionStyle == .jamCrossfade) ? 0.0 : pregapSeconds
        return max(75, Int64(round((durationSeconds + activeGap) * 75.0)))
    }

    /// `totalRedBookFrames` in bytes (2,352 per frame).
    public var redBookByteSize: Int64 {
        totalRedBookFrames * 2352
    }

    /// The length as minutes:seconds:frames.
    public var formattedDurationMMSSFF: String {
        let framesTotal = Int(round(durationSeconds * 75.0))
        let secsTotal = framesTotal / 75
        let mins = secsTotal / 60
        let secs = secsTotal % 60
        let ff = framesTotal % 75
        return String(format: "%02d:%02d:%02d", mins, secs, ff)
    }
}

// MARK: - CD-Text Cleanup

// Many players and car stereos show only ASCII in CD-Text, so Krouton writes plain ASCII.

/// Cleans text for CD-Text and the disc's subcode fields.
public enum CDTextSanitizer {
    /// A CD-Text field's text as it is burned: the burn's CD-Text block, both cue writers and the
    /// CD-Text counter all go through it. Plain ASCII, at most 60 characters: curly quotes and
    /// dashes become their ASCII forms, accents are dropped, control characters are dropped, and
    /// anything else outside ASCII is replaced.
    public static func sanitize(_ input: String) -> String {
        // Control characters (a line break from a file name or a saved session) are dropped:
        // one would split the TITLE line of a saved .cue and reach the burner.
        let printable = input.unicodeScalars.filter { scalar in
            let v = scalar.value
            return v >= 0x20 && !(0x7F...0x9F).contains(v)
        }
        var s = String(String.UnicodeScalarView(printable))
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{201C}", with: "\"")
            .replacingOccurrences(of: "\u{201D}", with: "\"")
            .replacingOccurrences(of: "\u{2013}", with: "-")
            .replacingOccurrences(of: "\u{2014}", with: "--")
            .replacingOccurrences(of: "\u{2026}", with: "...")
        if let asciiData = s.applyingTransform(.stripCombiningMarks, reverse: false)?.data(using: .ascii, allowLossyConversion: true),
           let clean = String(data: asciiData, encoding: .ascii) {
            s = clean
        }
        return String(s.prefix(60))
    }

    /// Letters and digits only, upper case, at most 12 (the ISRC's length without hyphens).
    public static func sanitizeISRC(_ raw: String) -> String {
        let alnum = raw.uppercased().filter { $0.isLetter || $0.isNumber }
        return String(alnum.prefix(12))
    }

    /// Digits only, at most 13 (the UPC/EAN catalog number).
    public static func sanitizeMCN(_ raw: String) -> String {
        let digits = raw.filter { $0.isNumber }
        return String(digits.prefix(13))
    }
}
