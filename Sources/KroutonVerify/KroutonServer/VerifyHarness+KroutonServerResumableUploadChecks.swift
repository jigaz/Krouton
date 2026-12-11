import Foundation
import NetworkSpool

// MARK: - VerifyHarness — Suite 27 (Krouton Server Client): Manifest, Journal and Resumable Upload

extension VerifyHarness {
    static func verifyKroutonServerManifestAndJournal(_ h: inout VerifyHarness) {
        let image = spoolTestImage()
        guard let manifest = SpoolTransferManifest(image: image, sectorSize: 2352, sectorsPerExtent: 4) else {
            h.check(false, "Test image must produce a manifest")
            return
        }
        h.check(manifest.extentCount == 26 && manifest.byteRange(ofExtent: 25).count == 2 * 2352
                && manifest.firstLBA(ofExtent: 5) == 20,
                "Extents must be whole sectors, LBA-aligned, with a short tail extent")

        var edited = image
        edited[123_456] ^= 0x01
        let editedRoot = SpoolTransferManifest(image: edited, sectorSize: 2352, sectorsPerExtent: 4)?.root
        h.check(editedRoot != nil && editedRoot != manifest.root, "A one-bit change anywhere must change the Merkle root")

        h.check(ExtentBitmap(count: 26, bytes: [0xFF, 0xFF, 0xFF, 0x04]) == nil,
                "A wire bitmap with bits set past the extent count must be refused")
        h.check(ExtentBitmap(count: 26, bytes: [0, 0, 0]) == nil, "A wire bitmap of the wrong length must be refused")

        var journal: [UInt8] = []
        for index in [0, 2, 5] {
            journal += ExtentCommitRecord(extentIndex: UInt32(index), leafDigest: manifest.leafDigests[index]).encoded()
        }
        let torn = journal + ExtentCommitRecord(extentIndex: 7, leafDigest: manifest.leafDigests[7]).encoded().prefix(20)
        let replayed = ExtentCommitRecord.replay(torn, against: manifest)
        h.check(replayed.committedCount == 3 && replayed.contains(5) && !replayed.contains(7),
                "A torn final journal record (power loss mid-append) must be ignored, never half-trusted")

        var corrupt = journal
        corrupt[ExtentCommitRecord.byteCount + 40] ^= 0xFF
        let stopped = ExtentCommitRecord.replay(corrupt, against: manifest)
        h.check(stopped.committedCount == 1 && stopped.contains(0),
                "Replay must stop at the first corrupt record; everything after it is resent")

        let foreign = ExtentCommitRecord(extentIndex: 3, leafDigest: [UInt8](repeating: 9, count: 32)).encoded()
        h.check(!ExtentCommitRecord.replay(foreign, against: manifest).contains(3),
                "A record whose digest disagrees with the manifest (stale journal) must not mark an extent committed")
    }

    static func verifyKroutonServerLoopbackFaults(_ h: inout VerifyHarness) {
        let image = spoolTestImage()
        guard let manifest = SpoolTransferManifest(image: image, sectorSize: 2352, sectorsPerExtent: 4) else { return }
        let frame = SpoolFrameHeader.byteCount + manifest.extentBytes
        let query = SpoolFrameHeader.byteCount + 32

        var guardSender = SpoolUploadSender(manifest: manifest, maxInFlight: 2)
        _ = guardSender.connect()
        let bitmapFrame = SpoolFrame(header: SpoolFrameHeader(kind: .bitmapReply), payload: ExtentBitmap(count: manifest.extentCount).bytes)
        let unsolicitedAck = SpoolFrame.signal(.extentAck, extentIndex: 15)
        _ = try? guardSender.receive(bitmapFrame.encoded() + unsolicitedAck.encoded()) { _ in [] }
        h.check(!guardSender.acknowledged.contains(15), "An unsolicited .extentAck for an extent not in flight must be ignored")

        // Extents go in disc order, a rejected one goes next, and decoded frames fed straight in
        // (`receive(frames:)`, what the connection does) act like the same bytes.
        var orderSender = SpoolUploadSender(manifest: manifest, maxInFlight: 3)
        _ = orderSender.connect()
        let credit3 = SpoolFrame.signal(.credit, extentIndex: 3)
        let firstSent = orderSender.receive(frames: [bitmapFrame, credit3]) { _ in [] }.map { Int($0.header.extentIndex) }
        let afterReject = orderSender.receive(frames: [SpoolFrame.signal(.extentReject, extentIndex: 1),
                                                       SpoolFrame.signal(.credit, extentIndex: 1)]) { _ in [] }
            .map { Int($0.header.extentIndex) }
        h.check(firstSent == [0, 1, 2] && afterReject == [1] && orderSender.retransmissions == 1,
                "The sender must send extents in order and resend a rejected extent before the rest")

        let clean = runSpoolLoopback(image: image, senderManifest: manifest, receiverManifest: manifest, faults: .init())
        h.check(clean.sender.phase == .complete && clean.staged == image && clean.reconnects == 0
                && clean.sender.extentsSent == manifest.extentCount && clean.sender.peakInFlight <= 3,
                "A clean transfer must stage a byte-identical image, send each extent once and never exceed 3 in flight")

        let budget = 32 * 1_048_576
        let bd25 = SpoolTransferManifest(sectorSize: 2048, totalSectors: 12_219_392,
                                         leafDigests: [[UInt8]](repeating: [UInt8](repeating: 0, count: 32), count: 5967))
        let window = SpoolUploadSender.maxInFlight(forMemoryBudget: budget, manifest: bd25)
        h.check(window == 7 && (window + 1) * bd25.extentBytes <= budget,
                "A BD-25 sender must keep in-flight extents plus its read-ahead buffer within 32 MiB")

        let cut = SimulatedFaultyTransport.Faults(disconnectAtByte: query + 5 * frame + 3_000)
        let resumed = runSpoolLoopback(image: image, senderManifest: manifest, receiverManifest: manifest, faults: cut)
        h.check(resumed.sender.phase == .complete && resumed.staged == image && resumed.reconnects == 1,
                "A cable pull mid-extent must reconnect once and finish with a byte-identical image")
        h.check(resumed.resumeLBAs == [20] && resumed.sender.extentsSent == manifest.extentCount + 1,
                "Resume must start at exactly LBA 20 (extent 5, the torn one); extents 0-4 must never be resent")

        let restarted = runSpoolLoopback(image: image, senderManifest: manifest, receiverManifest: manifest,
                                         faults: cut, restartReceiverOnDisconnect: true)
        h.check(restarted.sender.phase == .complete && restarted.staged == image && restarted.resumeLBAs == [20],
                "A node crash rebuilt from the commit journal must resume at the same LBA")

        let flipped = runSpoolLoopback(image: image, senderManifest: manifest, receiverManifest: manifest,
                                       faults: .init(flipBitAtByte: query + SpoolFrameHeader.byteCount + 500))
        h.check(flipped.sender.phase == .complete && flipped.staged == image && flipped.receiver.rejectedExtents == 1
                && flipped.sender.retransmissions == 1 && flipped.reconnects == 0,
                "A flipped bit must be rejected by SHA-256, retransmitted once, and never reach the staged image")

        let gap = query + SpoolFrameHeader.byteCount + 100
        let dropped = runSpoolLoopback(image: image, senderManifest: manifest, receiverManifest: manifest,
                                       faults: .init(dropBytes: gap..<(gap + 10)))
        h.check(dropped.sender.phase == .complete && dropped.staged == image && dropped.reconnects == 1,
                "Missing bytes must desynchronize framing, force a reconnect, and still finish byte-identical")

        var other = image
        other[0] ^= 0xFF
        if let otherManifest = SpoolTransferManifest(image: other, sectorSize: 2352, sectorsPerExtent: 4) {
            let refused = runSpoolLoopback(image: image, senderManifest: manifest, receiverManifest: otherManifest, faults: .init())
            h.check(refused.sender.phase == .manifestMismatch && refused.sender.extentsSent == 0,
                    "A node holding a different manifest must be refused before a single extent is sent")
        }
    }
}
