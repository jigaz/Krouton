import Foundation
import NetworkSpool

// MARK: - VerifyHarness — Suite 27 (Krouton Server Client): Framing

/// Every single header split point 1..<64, hostile lengths and misaligned streams.
extension VerifyHarness {
    static func verifyKroutonServerFraming(_ h: inout VerifyHarness) {
        let extent = SpoolFrame(
            header: SpoolFrameHeader(kind: .extentData, extentIndex: 7, firstLBA: 28, sectorSize: 2352,
                                     digest: [UInt8](repeating: 0xAB, count: 32)),
            payload: [UInt8](repeating: 0x5A, count: 2352 * 2)
        )
        let frames = [SpoolFrame.signal(.credit, extentIndex: 4), extent, .signal(.extentAck, extentIndex: 7)]
        let wire = frames.flatMap { $0.encoded() }

        var whole = SpoolFrameDecoder()
        h.check((try? whole.push(wire)) == frames, "Frames must round-trip through the 64-byte big-endian header")

        let singleWire = extent.encoded()
        var allHeaderSplitsPass = true
        for split in 1..<SpoolFrameHeader.byteCount {
            var splitDecoder = SpoolFrameDecoder()
            let firstHalf = (try? splitDecoder.push(Array(singleWire.prefix(split)))) ?? []
            let secondHalf = (try? splitDecoder.push(Array(singleWire.dropFirst(split)))) ?? []
            if !firstHalf.isEmpty || secondHalf != [extent] || splitDecoder.bufferedByteCount != 0 {
                allHeaderSplitsPass = false
            }
        }
        h.check(allHeaderSplitsPass, "Every single header split point (1..<64) must reassemble the frame cleanly")

        var byteAtATime = SpoolFrameDecoder()
        var reassembled: [SpoolFrame] = []
        for byte in wire { reassembled += (try? byteAtATime.push([byte])) ?? [] }
        h.check(reassembled == frames && byteAtATime.bufferedByteCount == 0,
                "1-byte fragmentation must reassemble identical frames with nothing left buffered")

        var link = SimulatedFaultyTransport(seed: 27, maxFragment: 97)
        var randomCuts = SpoolFrameDecoder()
        var fromLink: [SpoolFrame] = []
        for piece in link.carry(wire) { fromLink += (try? randomCuts.push(piece)) ?? [] }
        h.check(fromLink == frames, "Seeded random fragmentation must reassemble identical frames")

        var hostile = SpoolFrameHeader(kind: .control).encoded()
        hostile.replaceSubrange(24..<28, with: [0xFF, 0xFF, 0xFF, 0xFF])
        var guardDecoder = SpoolFrameDecoder()
        h.check(Self.wireError { try guardDecoder.push(hostile) } == .payloadTooLarge(UInt32.max),
                "A hostile length field must be refused before any allocation")

        var badMagic = SpoolFrame.signal(.credit).encoded()
        badMagic[0] ^= 0xFF
        var magicDecoder = SpoolFrameDecoder()
        h.check(Self.wireError { try magicDecoder.push(badMagic) } == .badMagic, "A misaligned stream must surface as badMagic")

        let ragged = SpoolFrame(header: SpoolFrameHeader(kind: .extentData, sectorSize: 2048), payload: [1, 2, 3])
        var raggedDecoder = SpoolFrameDecoder()
        h.check(Self.wireError { try raggedDecoder.push(ragged.encoded()) } == .malformedExtentFrame,
                "An extent payload that is not whole 2048/2336/2352/2448-byte sectors must be refused")
    }

    static func wireError(_ body: () throws -> [SpoolFrame]) -> SpoolWireError? {
        do {
            _ = try body()
            return nil
        } catch {
            return error as? SpoolWireError
        }
    }
}
