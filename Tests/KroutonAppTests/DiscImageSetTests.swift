import AudioKit
import Foundation
import OpticalCore
import XCTest
@testable import KroutonApp

// MARK: - Disc Image File Card: One Image per Disc

final class DiscImageSetTests: XCTestCase {
    /// 15 five-minute tracks and one of 6:40: two 80-minute CDs.
    private func twoDiscProject() -> AudioProject {
        var project = AudioProject(albumTitle: "Fillmore", albumPerformer: "The Kroutons", upc: "")
        _ = project.append((1...16).map { URL(fileURLWithPath: String(format: "/tmp/trk_%02d.wav", $0)) })
        for i in 0..<16 {
            project.update(project.tracks[i].id) {
                $0.frameCount = i == 15 ? 30_000 : 22_500
                $0.transitionToNext = TrackTransitionSpec(overlapSeconds: 0, pregapSeconds: 2)
            }
        }
        return project
    }

    func testOneDiscKeepsTheCardsFileName() {
        XCTAssertEqual(DiscImageSet.fileName(stem: "Fillmore", ext: "cue", disc: 1, of: 1), "Fillmore.cue")
        let jobs = DiscImageSet.jobs(cardPath: "~/Desktop/Fillmore.cue", volumeLabels: ["Fillmore"])
        XCTAssertEqual(jobs, [DiscImageJob(number: 1, total: 1, volumeLabel: "Fillmore", path: "~/Desktop/Fillmore.cue")])
    }

    func testNoLabelsIsOneDisc() {
        let jobs = DiscImageSet.jobs(cardPath: "~/Desktop/Backup.iso", volumeLabels: [])
        XCTAssertEqual(jobs.map(\.path), ["~/Desktop/Backup.iso"])
        XCTAssertEqual(jobs.first?.total, 1)
    }

    func testASetNamesEachDiscsImage() {
        XCTAssertEqual(DiscImageSet.fileName(stem: "Backup", ext: "iso", disc: 3, of: 3), "Backup_Disc_3.iso")
        let jobs = DiscImageSet.jobs(cardPath: "/Volumes/Archive/Backup.iso", volumeLabels: ["BACKUP_D01", "BACKUP_D02", "BACKUP_D03"])
        XCTAssertEqual(jobs.map(\.path), ["/Volumes/Archive/Backup_Disc_1.iso", "/Volumes/Archive/Backup_Disc_2.iso",
                                          "/Volumes/Archive/Backup_Disc_3.iso"])
        XCTAssertEqual(jobs.map(\.number), [1, 2, 3])
        XCTAssertEqual(jobs.map(\.total), [3, 3, 3])
        XCTAssertEqual(jobs.map(\.volumeLabel), ["BACKUP_D01", "BACKUP_D02", "BACKUP_D03"])
    }

    func testAnAudioCueImageIsTheCueAndItsBin() {
        XCTAssertEqual(DiscImageSet.files(ofImageAt: "/tmp/A_Disc_2.cue"), ["/tmp/A_Disc_2.cue", "/tmp/A_Disc_2.bin"])
        XCTAssertEqual(DiscImageSet.files(ofImageAt: "/tmp/A.iso"), ["/tmp/A.iso"])
    }

    func testATwoCDProjectGivesTwoCueImages() {
        let plan = twoDiscProject().discPlan()
        XCTAssertEqual(plan.discs.count, 2)
        let labels = DiscImageSet.audioVolumeLabels(plan: plan, baseTitle: "Fillmore")
        XCTAssertEqual(labels.count, 2)
        let jobs = DiscImageSet.jobs(cardPath: "~/Desktop/Fillmore.cue", volumeLabels: labels)
        XCTAssertEqual(jobs.map(\.path), ["~/Desktop/Fillmore_Disc_1.cue", "~/Desktop/Fillmore_Disc_2.cue"])
        XCTAssertEqual(jobs.map(\.volumeLabel), labels)
    }

    func testDataLabelsUseTheTypedOnesFirst() {
        let labels = DiscImageSet.dataVolumeLabels(discCount: 2, baseTitle: "Photos", overrides: [2: "PHOTOS_2024"],
                                                   fallback: "KROUTON_DISC")
        XCTAssertEqual(labels, ["Photos_D01", "PHOTOS_2024"])
        XCTAssertEqual(DiscImageSet.dataVolumeLabels(discCount: 0, baseTitle: "", overrides: [:], fallback: "KROUTON_DISC"),
                       ["KROUTON_DISC"])
    }

    func testCDExtraAndBluRayVideoRefuseASet() {
        let cdExtra = DiscImageSet.setRefusal(formatID: .cdExtra, burnSupport: .audioCD, discCount: 2)
        XCTAssertNotNil(cdExtra)
        XCTAssertTrue(cdExtra?.contains("one disc") == true)
        XCTAssertNil(DiscImageSet.setRefusal(formatID: .cdExtra, burnSupport: .audioCD, discCount: 1))
        XCTAssertNotNil(DiscImageSet.setRefusal(formatID: .bd25, burnSupport: .bluRayVideo, discCount: 2))
        XCTAssertNil(DiscImageSet.setRefusal(formatID: .cdDA, burnSupport: .audioCD, discCount: 2))
        XCTAssertNil(DiscImageSet.setRefusal(formatID: .dataHybrid, burnSupport: .dataDisc, discCount: 4))
    }
}
