import BurnKit
import Foundation
import OpticalCore

// MARK: - VerifyHarness — Suite 17: Burn Set State Machine, Stager and Pool

extension VerifyHarness {
    mutating func runVerifyBurnSetStateMachineSuite() {
        self.runSuite("17. Frozen BurnSet State Machine, Single-Read Stager & Replay Verification") { h in
            let stageTmp = FileManager.default.temporaryDirectory.appendingPathComponent("KroutonStageVerify_\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: stageTmp) }
            try? FileManager.default.createDirectory(at: stageTmp, withIntermediateDirectories: true)
            let srcFile1 = stageTmp.appendingPathComponent("Doc 100%.txt")
            let srcFile2 = stageTmp.appendingPathComponent("Archive_Part2.bin")
            try Data("ALPHA_100_PERCENT_PAYLOAD".utf8).write(to: srcFile1)
            try Data(repeating: 0x5A, count: 8192).write(to: srcFile2)

            let stagedResult = try BurnSetStager.freezeAndStageSet(
                title: "THE_FORTY_CHARACTER_LONG_ARCHIVAL_VAULT_TITLE_2026",
                discs: [
                    [StagedInputFile(sourceURL: srcFile1, relativePathOnDisc: "Docs/Doc 100%.txt")],
                    [StagedInputFile(sourceURL: srcFile2, relativePathOnDisc: "Bins/Archive_Part2.bin")]
                ],
                stagingRootDirectory: stageTmp,
                manifestMode: .bagItRFC8493
            )
            h.check(stagedResult.burnSet.discs.count == 2, "BurnSetStager must freeze and stage 2 FrozenDisc images")
            h.check(stagedResult.burnSet.discs[0].volumeLabel.hasSuffix("_D01") &&
                    stagedResult.burnSet.discs[1].volumeLabel.hasSuffix("_D02") &&
                    stagedResult.burnSet.discs[0].volumeLabel.count <= 32,
                    "SpanManifest.volumeLabel must produce unique <=32-char labels ending in _D01 and _D02")
            let d1Tags = try SpanManifest.tagFiles(for: 1, in: stagedResult.setIndex)
            let d1ManifestStr = String(data: d1Tags["manifest-sha256.txt"] ?? Data(), encoding: .utf8) ?? ""
            h.check(d1ManifestStr.contains("data/Docs/Doc 100%25.txt"),
                    "SpanManifest must percent-encode '%' as '%25' in manifest-sha256.txt paths")
            let d1InfoStr = String(data: d1Tags["bag-info.txt"] ?? Data(), encoding: .utf8) ?? ""
            h.check(d1InfoStr.contains("Bag-Count: 1 of 2") && d1InfoStr.contains("Bag-Group-Identifier:"),
                    "RFC 8493 BagIt bag-info.txt must include Bag-Group-Identifier and Bag-Count")

            let bSet = stagedResult.burnSet
            let drv = DriveID("PIONEER-BDR-XS07")
            let validLog: [BurnEvent] = [
                .setCreated(bSet),
                .attemptStarted(set: bSet.id, disc: 1, attempt: 1, drive: drv, mediaID: "MID-1", at: .now),
                .phaseChanged(set: bSet.id, disc: 1, attempt: 1, phase: .verifying, at: .now),
                .attemptSucceeded(set: bSet.id, disc: 1, attempt: 1, at: .now),
                .attemptSucceeded(set: bSet.id, disc: 1, attempt: 1, at: .now),
                .attemptStarted(set: bSet.id, disc: 2, attempt: 1, drive: drv, mediaID: "MID-2A", at: .now),
                .attemptFailed(set: bSet.id, disc: 2, attempt: 1, failure: .writeError(sense: "3/0C/00"), at: .now),
                .attemptStarted(set: bSet.id, disc: 2, attempt: 2, drive: drv, mediaID: "MID-2B", at: .now),
                .attemptSucceeded(set: bSet.id, disc: 2, attempt: 2, at: .now)
            ]
            let (replayedSets, rejectedEvents) = BurnSetProgress.replay(validLog)
            h.check(replayedSets.count == 1 && rejectedEvents.count == 1,
                    "BurnSetProgress.replay must reject duplicate attemptSucceeded while replaying valid events")
            if let prog = replayedSets.first {
                h.check(prog.isComplete && prog.jobs[0].attempts == 1 && prog.jobs[1].attempts == 2,
                        "After Disc 2 succeeds on attempt 2, BurnSetProgress.isComplete must be true with attempts == 2")
            }

            // Multi-Burner Asymmetric Speed Pool (24x, 10x, 4x) with 20 Copies:
            //      Fastest-first initial dispatch (3 active slots + 17 waiting tasks) & proportional work-stealing completion
            let drives3 = [
                PoolDriveDescriptor(id: "usb-4x", displayName: "Vintage 4x Burner", maxWriteSpeedX: 4.0),
                PoolDriveDescriptor(id: "usb-24x", displayName: "Pioneer 24x Burner", maxWriteSpeedX: 24.0),
                PoolDriveDescriptor(id: "usb-10x", displayName: "Slim 10x Burner", maxWriteSpeedX: 10.0)
            ]
            let tickets20 = DrivePoolState.buildTickets(
                spannedVolumeLabels: ["MASTER_ISO"],
                perDiscBytes: [700_000_000],
                totalCopies: 20
            )
            var pool20 = DrivePoolState()
            pool20.populateAndAssignInitialSlots(tickets: tickets20, activeDrives: drives3)
            h.check(pool20.assignedByDriveID["usb-24x"]?.copyNumber == 1
                    && pool20.assignedByDriveID["usb-10x"]?.copyNumber == 2
                    && pool20.assignedByDriveID["usb-4x"]?.copyNumber == 3
                    && pool20.waitingTasks.count == 17,
                    "3 burners (24x, 10x, 4x) with 20 copies must assign Copy 1->24x, Copy 2->10x, Copy 3->4x and hold Copies 4..20 (17) in waitingTasks")

            // Simulate proportional completion: 24x completes 12 more, 10x completes 5 more, 4x completes 0 more
            for _ in 0..<12 { _ = pool20.completeActiveAndAdvance(driveID: "usb-24x", dispatchMode: .autoAssign) }
            for _ in 0..<5  { _ = pool20.completeActiveAndAdvance(driveID: "usb-10x", dispatchMode: .autoAssign) }
            // Finish the final active copy on each of the 3 drives
            _ = pool20.completeActiveAndAdvance(driveID: "usb-24x", dispatchMode: .autoAssign)
            _ = pool20.completeActiveAndAdvance(driveID: "usb-10x", dispatchMode: .autoAssign)
            _ = pool20.completeActiveAndAdvance(driveID: "usb-4x", dispatchMode: .autoAssign)
            h.check(pool20.isComplete && pool20.completedTickets.count == 20
                    && pool20.completedCountByDriveID["usb-24x"] == 13
                    && pool20.completedCountByDriveID["usb-10x"] == 6
                    && pool20.completedCountByDriveID["usb-4x"] == 1,
                    "Asymmetric 24x/10x/4x pool must complete all 20 copies with fastest burner claiming the most tasks (13 + 6 + 1 == 20)")

            // 7-Disc Spanned Set on 1 Burner vs 2 Burners (Auto-Assign & Ask/Manual Promotion)
            let span7Labels = (1...7).map { String(format: "ARCHIVE_D0%d", $0) }
            let span7Tickets = DrivePoolState.buildTickets(
                spannedVolumeLabels: span7Labels,
                perDiscBytes: Array(repeating: 4_500_000_000, count: 7),
                totalCopies: 1
            )
            var singleBurnerPool = DrivePoolState()
            singleBurnerPool.populateAndAssignInitialSlots(
                tickets: span7Tickets,
                activeDrives: [PoolDriveDescriptor(id: "solo-24x", displayName: "Solo Burner", maxWriteSpeedX: 24.0)]
            )
            h.check(singleBurnerPool.assignedByDriveID["solo-24x"]?.spannedDiscNumber == 1 && singleBurnerPool.waitingTasks.count == 6,
                    "7-disc spanned set on 1 burner must assign Disc 1 to active slot and queue Discs 2..7 (6) in waiting pool")
            for _ in 1...7 { _ = singleBurnerPool.completeActiveAndAdvance(driveID: "solo-24x", dispatchMode: .autoAssign) }
            h.check(singleBurnerPool.isComplete && singleBurnerPool.completedTickets.map(\.spannedDiscNumber) == Array(1...7),
                    "Single burner must pull and complete all 7 spanned discs in exact 1..7 order")

            // 2 Burners in Ask/Manual mode + manual promotion across the divider
            var dualBurnerPool = DrivePoolState()
            dualBurnerPool.populateAndAssignInitialSlots(
                tickets: span7Tickets,
                activeDrives: [
                    PoolDriveDescriptor(id: "b1-24x", displayName: "Burner 1", maxWriteSpeedX: 24.0),
                    PoolDriveDescriptor(id: "b2-10x", displayName: "Burner 2", maxWriteSpeedX: 10.0)
                ]
            )
            _ = dualBurnerPool.completeActiveAndAdvance(driveID: "b1-24x", dispatchMode: .askOperator)
            h.check(dualBurnerPool.pendingApprovalByDriveID["b1-24x"]?.spannedDiscNumber == 3 && dualBurnerPool.assignedByDriveID["b1-24x"] == nil,
                    "In .askOperator mode, finishing Disc 1 on Burner 1 must stage Disc 3 in pendingApprovalByDriveID until approved")
            _ = dualBurnerPool.approvePendingTicket(forDriveID: "b1-24x")
            h.check(dualBurnerPool.assignedByDriveID["b1-24x"]?.spannedDiscNumber == 3,
                    "Approving pending ticket on Burner 1 must promote Disc 3 into active assignedByDriveID")
            if let disc7 = dualBurnerPool.waitingTasks.last {
                _ = dualBurnerPool.manuallyPromoteWaitingTicket(disc7.id, toDriveID: "b2-10x")
                h.check(dualBurnerPool.assignedByDriveID["b2-10x"]?.spannedDiscNumber == 7
                        && dualBurnerPool.waitingTasks.contains(where: { $0.spannedDiscNumber == 2 }),
                        "Manually promoting Disc 7 to Burner 2 must assign Disc 7 to Burner 2 and return unstarted Disc 2 to waitingTasks")
            }
        }
    }
}
