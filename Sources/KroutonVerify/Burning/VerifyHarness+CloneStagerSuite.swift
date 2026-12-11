import BurnKit
import CryptoKit
import Foundation
import OpticalCore

// MARK: - VerifyHarness — Suite 25: APFS Clone Staging and Bus Arbitration

extension VerifyHarness {
    mutating func runVerifyCloneStagerSuite() {
        self.runSuite("25. APFS fclonefileat CoW Staging, In-Place Edit Isolation & BusArbitrationState") { h in
            let cloneTmp = FileManager.default.temporaryDirectory.appendingPathComponent("KroutonCloneVerify_\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: cloneTmp) }
            try? FileManager.default.createDirectory(at: cloneTmp, withIntermediateDirectories: true)
            let cloneSrc = cloneTmp.appendingPathComponent("source.bin")
            let original = Data(repeating: 0xAB, count: 256 * 1024)
            try? original.write(to: cloneSrc)
            let cloneDst = cloneTmp.appendingPathComponent("stage/source.bin")
            if let staged = try? BurnSetStager.stageAndHash(from: cloneSrc, to: cloneDst) {
                let expected = SHA256.hash(data: original).map { String(format: "%02x", $0) }.joined()
                h.check(staged.method == .clonedOnAPFS && staged.sha256Hex == expected && staged.byteCount == Int64(original.count),
                        "Same-volume APFS staging must use fclonefileat and hash the staged clone")
                if let writer = try? FileHandle(forWritingTo: cloneSrc) {
                    try? writer.write(contentsOf: Data([0x00]))
                    try? writer.close()
                }
                let afterEditData = (try? Data(contentsOf: cloneDst)) ?? Data()
                let frozenHash = SHA256.hash(data: afterEditData).map { String(format: "%02x", $0) }.joined()
                h.check(frozenHash == expected, "In-place mutation of source file after staging must not alter the frozen APFS clone")
            } else {
                h.check(false, "BurnSetStager.stageAndHash must succeed in temporary directory")
            }

            let dA = DriveID("usb-24x")
            let dB = DriveID("usb-10x")
            let dC = DriveID("usb-4x")
            var bus = BusArbitrationState()
            bus.request(dA)
            bus.request(dB)
            bus.request(dC)
            h.check(bus.grant(at: .zero) == dA && bus.grant(at: .seconds(1)) == nil,
                    "First burner spins up alone; remaining burners wait during lead-in/OPC")
            bus.reachedSteadyWriting(dA)
            h.check(bus.grant(at: .seconds(5)) == nil && bus.grant(at: .seconds(10)) == dB,
                    "Second burner waits out the 10s stagger window after first burner reaches steady writing")
            h.check(bus.grant(at: .seconds(56)) == dC,
                    "A burner stuck in calibration releases the spin-up token after spinUpTimeout (45s)")

            var starved = BusArbitrationState()
            let dry = DriveBufferSample(drive: dA, driveBufferFill: 0.10, hostFIFOFill: 0.95, effectiveSpeedX: 12.0)
            for i in 0..<3 { starved.record(dry, at: .seconds(i)) }
            starved.request(dB)
            h.check(starved.grant(at: .seconds(20)) == nil,
                    "Arbiter must hold new spin-ups while an active burner's buffer drains with a full host FIFO")
            let healthy = DriveBufferSample(drive: dA, driveBufferFill: 0.90, hostFIFOFill: 0.90, effectiveSpeedX: 16.0)
            for i in 0..<5 { starved.record(healthy, at: .seconds(21 + i)) }
            h.check(starved.grant(at: .seconds(30)) == dB, "Arbiter must resume spin-up grants after 5 healthy buffer samples")
        }
    }
}
