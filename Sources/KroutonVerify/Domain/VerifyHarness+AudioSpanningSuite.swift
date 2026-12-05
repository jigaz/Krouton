import AudioKit
import Foundation
import OpticalCore

// MARK: - VerifyHarness — Suite 14: Audio Project Spanning

extension VerifyHarness {
    mutating func runVerifyAudioSpanningSuite() {
        self.runSuite("14. Multi-Disc Spanning (DiscPlanner, AudioDiscPlan & SpanManifest)") { h in
            var spanProj = AudioProject(albumTitle: "LIVE AT THE FILLMORE", albumPerformer: "THE KROUTONS")
            spanProj.targetDiscMedium = .cd80Min700MB // 359,775 frames (79:57:00)
            let _ = spanProj.append((1...16).map { URL(fileURLWithPath: String(format: "/tmp/trk_%02d.wav", $0)) })

            for i in 0..<16 {
                let tid = spanProj.tracks[i].id
                spanProj.update(tid) {
                    $0.title = String(format: "Song %02d", i + 1)
                    $0.frameCount = (i == 15) ? 30_000 : 22_500
                    $0.transitionToNext = (i == 14)
                        ? TrackTransitionSpec(overlapSeconds: 4.0, preGapSeconds: 0.0)
                        : TrackTransitionSpec(overlapSeconds: 0.0, preGapSeconds: 0.0)
                }
            }

            let twoDiscs = spanProj.discPlan()
            h.check(twoDiscs.discs.count == 2, "15x5min + 1x6m40s tracks on 80-min CD-R must span into 2 discs")
            if twoDiscs.discs.count == 2 {
                h.check(twoDiscs.discs[0].tracks.count == 15 && twoDiscs.discs[1].tracks.count == 1,
                        "Disc 1 must hold Tracks 01..15 and Disc 2 must hold spilled Track 16")
                h.check(twoDiscs.discs[1].layout?.first?.number == 1 && twoDiscs.discs[1].layout?.first?.audioStart == 0,
                        "Spilled Track 16 must restart at Track 01 (frame 0) on Disc 2")
            }

            let hasSplitWarning = twoDiscs.warnings.contains {
                if case .breakSplitsContinuousRun(discNumber: 1, _, _) = $0 { return true }
                return false
            }
            h.check(hasSplitWarning, "Automatic disc break across a crossfaded boundary must emit .breakSplitsContinuousRun warning")

            spanProj.setMetadata(
                DiscVolumeMetadata(discNumber: 2, title: "FILLMORE ENCORE (DISC II)", performer: "THE KROUTONS LIVE", upc: "0123456789012"),
                forDisc: 2
            )
            h.check(spanProj.metadata(forDisc: 2).title == "FILLMORE ENCORE (DISC II)", "Disc 2 custom title must be stored")

            let id04 = spanProj.tracks[3].id
            let id05 = spanProj.tracks[4].id
            spanProj.remove(id04)
            spanProj.remove(id05)
            let oneDisc = spanProj.discPlan()
            h.check(oneDisc.discs.count == 1 && oneDisc.discs[0].tracks.count == 14,
                    "Removing Tracks 04 and 05 must collapse project back to 1 disc with 14 tracks")
            h.check(oneDisc.discs[0].layout?.last?.overlapWithPrevious == 300,
                    "Suppressed 4.0s (300-frame) crossfade between Track 15 and Track 16 must restore when Track 16 pulls back onto Disc 1")

            let newAdded = spanProj.append([URL(fileURLWithPath: "/tmp/trk_17.wav"), URL(fileURLWithPath: "/tmp/trk_18.wav")])
            for trk in newAdded {
                spanProj.update(trk.id) { $0.frameCount = 25_000 }
            }
            let reSpanned = spanProj.discPlan()
            h.check(reSpanned.discs.count == 2 && reSpanned.discs[1].metadata.title == "FILLMORE ENCORE (DISC II)" && reSpanned.discs[1].metadata.performer == "THE KROUTONS LIVE",
                    "When Disc 2 is needed again, it must restore its remembered Album Title and Artist from discMetadata[2]")

            let longTitle = "THE_COMPLETE_LIVE_RECORDINGS_AT_OAKLAND_AUDITORIUM_1976"
            let lblD1 = SpanManifest.volumeLabel(base: longTitle, discIndex: 1, discCount: 3, limit: 32)
            let lblD2 = SpanManifest.volumeLabel(base: longTitle, discIndex: 2, discCount: 3, limit: 32)
            let lblD3 = SpanManifest.volumeLabel(base: longTitle, discIndex: 3, discCount: 3, limit: 32)
            h.check(lblD1.count == 32 && lblD2.count == 32 && lblD3.count == 32, "Formatted disc volume labels must respect 32-char ISO limit")
            h.check(lblD1.hasSuffix("_D01") && lblD2.hasSuffix("_D02") && lblD3.hasSuffix("_D03") && lblD1 != lblD2 && lblD2 != lblD3,
                    "Long volume titles must reserve room for _D01/_D02/_D03 suffixes so discs never get identical labels")

            // Manual-break metadata, plan order and DiscRepacker are checked once, in Suite 22.
        }
    }
}
