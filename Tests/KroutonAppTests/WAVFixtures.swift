import Foundation

// MARK: - WAV Fixtures

/// Small audio files for tests that run a real analysis.
enum WAVFixtures {
    /// Writes a 16-bit stereo 44.1 kHz WAV of a quiet 440 Hz tone, `seconds` long.
    static func writeTone(to url: URL, seconds: Int) throws {
        let frames = 44_100 * seconds
        var data = Data()
        func text(_ s: String) { data.append(contentsOf: Array(s.utf8)) }
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        let dataBytes = UInt32(frames * 4)
        text("RIFF"); u32(36 + dataBytes); text("WAVE")
        text("fmt "); u32(16); u16(1); u16(2); u32(44_100); u32(44_100 * 4); u16(4); u16(16)
        text("data"); u32(dataBytes)
        for i in 0..<frames {
            let value = UInt16(bitPattern: Int16(sin(2 * Double.pi * 440 * Double(i) / 44_100) * 8_000))
            u16(value)
            u16(value)
        }
        try data.write(to: url)
    }
}
