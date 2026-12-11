import Foundation
import NetworkSpool

// MARK: - Loopback Run Result

struct SpoolLoopbackRun {
    var sender: SpoolUploadSender
    var receiver: SpoolStagingReceiver
    var staged: [UInt8]
    var journal: [UInt8]
    var reconnects: Int
    var resumeLBAs: [UInt64]
}

// MARK: - VerifyHarness — Suite 27 and 29: Fixtures for the Krouton Server Checks

/// A test image and a loopback run (sender and reference receiver over a faulty link) shared by Suites 27 and 29.
extension VerifyHarness {
    static func spoolTestImage(sectors: Int = 102, sectorSize: Int = 2352) -> [UInt8] {
        (0..<(sectors * sectorSize)).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ ($0 >> 9)) }
    }

    static func runSpoolLoopback(
        image: [UInt8],
        senderManifest: SpoolTransferManifest,
        receiverManifest: SpoolTransferManifest,
        faults: SimulatedFaultyTransport.Faults,
        restartReceiverOnDisconnect: Bool = false
    ) -> SpoolLoopbackRun {
        var sender = SpoolUploadSender(manifest: senderManifest, maxInFlight: 3)
        var receiver = SpoolStagingReceiver(manifest: receiverManifest, committed: ExtentBitmap(count: receiverManifest.extentCount))
        var staged = [UInt8](repeating: 0, count: receiverManifest.imageBytes)
        var journal: [UInt8] = []
        var link = SimulatedFaultyTransport(seed: 0x4B52_5350, maxFragment: 1_500, faults: faults)
        var reconnects = 0
        var resumeLBAs: [UInt64] = []
        var awaitingResume = false
        var toNode = sender.connect()

        for _ in 0..<400 {
            if sender.phase == .complete || sender.phase == .manifestMismatch { break }
            if awaitingResume, let first = toNode.first(where: { $0.header.kind == .extentData }) {
                resumeLBAs.append(first.header.firstLBA)
                awaitingResume = false
            }
            var toWorkstation: [SpoolFrame] = []
            var broken = false
            for piece in link.carry(toNode.flatMap { $0.encoded() }) {
                do {
                    toWorkstation += try receiver.receive(piece) { index, bytes in
                        staged.replaceSubrange(receiverManifest.byteRange(ofExtent: index), with: bytes)
                        journal += ExtentCommitRecord(extentIndex: UInt32(index),
                                                      leafDigest: receiverManifest.leafDigests[index]).encoded()
                        return true
                    }
                } catch {
                    broken = true
                    break
                }
            }
            toNode = []
            if !broken, link.isConnected {
                for piece in link.carryBack(toWorkstation.flatMap { $0.encoded() }) {
                    toNode += (try? sender.receive(piece) { Array(image[senderManifest.byteRange(ofExtent: $0)]) }) ?? []
                }
                if !toNode.isEmpty || sender.phase == .complete || sender.phase == .manifestMismatch { continue }
            }
            sender.disconnected()
            if restartReceiverOnDisconnect {
                receiver = SpoolStagingReceiver(manifest: receiverManifest,
                                                committed: ExtentCommitRecord.replay(journal, against: receiverManifest))
            } else {
                receiver.connectionReset()
            }
            link.reconnect()
            reconnects += 1
            awaitingResume = true
            toNode = sender.connect()
        }
        return SpoolLoopbackRun(sender: sender, receiver: receiver, staged: staged, journal: journal,
                                reconnects: reconnects, resumeLBAs: resumeLBAs)
    }
}
