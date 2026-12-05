import Foundation
import ImageKit
import OpticalCore

// MARK: - VerifyHarness — Suite 5: Hybrid Image LBA Planner

extension VerifyHarness {
    mutating func runVerifyHybridImagePlannerSuite() {
        self.runSuite("5. ImageKit Hybrid Data LBA Planner (PVD LBA 16, El Torito LBA 17, UDF LBA 256 & Deduplication)") { h in
            let vol = HybridImagePlanner.sanitizeVolumeIdentifier("Krouton Master 2026! (v1.0)")
            h.check(vol == "KROUTON_MASTER_2026___V1_0", "ECMA-119 d-character volume label sanitization")

            let isoFile = HybridImagePlanner.sanitizeISO9660FileIdentifier("my-super-archive-2026.tar.gz")
            h.check(isoFile.hasSuffix(".GZ;1") && isoFile.count <= 31, "ISO-9660 Level 2 filename + ;1 version")

            let fiveGiB: Int64 = 5 * 1024 * 1024 * 1024
            let entries = [
                StagedFileEntry(
                    url: URL(fileURLWithPath: "/tmp/SharedInstaller.pkg"),
                    name: "SharedInstaller.pkg",
                    isDirectory: false,
                    byteSize: 4096, // 2 sectors
                    itemCount: 1,
                    posixPermissions: "rwxr-xr-x",
                    modifiedDate: Date(),
                    showOnMac: true,
                    showOnPC: true
                ),
                StagedFileEntry(
                    url: URL(fileURLWithPath: "/tmp/Giant4KMaster.mov"),
                    name: "Giant4KMaster.mov",
                    isDirectory: false,
                    byteSize: fiveGiB,
                    itemCount: 1,
                    posixPermissions: "rw-r--r--",
                    modifiedDate: Date(),
                    showOnMac: true,
                    showOnPC: true
                )
            ]

            let plan = HybridImagePlanner.planHybridDataLayout(
                volumeLabel: "Krouton Boot Hybrid",
                entries: entries,
                isElToritoBootable: true
            )

            h.check(plan.pvdSectorLBA == 16, "ISO-9660 PVD must sit at LBA 16")
            h.check(plan.elToritoBootRecordLBA == 17, "El Torito Boot Record must sit at LBA 17")
            h.check(plan.jolietSVDSectorLBA == 18, "Joliet SVD must shift to LBA 18 when El Torito is at LBA 17")
            h.check(plan.udfAnchorAVDPLBA == 256, "ECMA-167 UDF Anchor Volume Descriptor Pointer must sit at LBA 256")
            h.check(plan.sharedHybridExtents.count == 2, "Shared Mac+PC files must deduplicate into single physical LBA extents")
            h.check(plan.sharedHybridExtents[0].startLBA == 288 && plan.sharedHybridExtents[0].sectorCountLBA == 2, "First file starts at LBA 288 (2 sectors)")
            h.check(plan.sharedHybridExtents[1].startLBA == 290 && plan.sharedHybridExtents[1].requiresUDFMultiExtent, "Second file (>4GiB) starts monotonically at LBA 290 and flags UDF multi-extent")
            h.check(!plan.warnings.isEmpty, ">4GiB file must emit UDF multi-extent advisory")
        }
    }
}
