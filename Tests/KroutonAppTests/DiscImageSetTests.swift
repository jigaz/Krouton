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

    // MARK: - Nothing Saved Is Replaced (DATA-03)

    private func paths(_ cardPath: String, labels: [String] = ["A"], writer: DiscImageSet.Writer, taken: Set<String>) -> [String] {
        DiscImageSet.jobsReplacingNothing(cardPath: cardPath, volumeLabels: labels, writer: writer,
                                          isTaken: { taken.contains($0) }).map(\.path)
    }

    func testAFreeNameIsTheCardsName() {
        XCTAssertEqual(paths("/a/Disc.iso", writer: .diskImageTool, taken: ["/a/Other.iso"]), ["/a/Disc.iso"])
    }

    func testANameInUseGetsANumber() {
        XCTAssertEqual(paths("/a/Disc.iso", writer: .diskImageTool, taken: ["/a/Disc.iso"]), ["/a/Disc 2.iso"])
        XCTAssertEqual(paths("/a/Disc.iso", writer: .diskImageTool, taken: ["/a/Disc.iso", "/a/Disc 2.iso"]), ["/a/Disc 3.iso"])
    }

    /// hdiutil adds .cdr or .dmg to a name; the other writers change the extension.
    func testTheNamesAWriterGivesCountToo() {
        XCTAssertEqual(paths("/a/Disc.iso", writer: .diskImageTool, taken: ["/a/Disc.iso.cdr"]), ["/a/Disc 2.iso"])
        XCTAssertEqual(paths("/a/Photos v1.3", writer: .finishedImage, taken: ["/a/Photos v1.iso"]), ["/a/Photos v1 2.3"])
        XCTAssertEqual(paths("/a/Album.cue", writer: .audio, taken: ["/a/Album.bin"]), ["/a/Album 2.cue"])
    }

    /// One disc's name in use numbers the whole set, so its images stay together.
    func testASetKeepsOneNumber() {
        XCTAssertEqual(paths("/a/Backup.iso", labels: ["A", "B"], writer: .diskImageTool, taken: ["/a/Backup_Disc_2.iso"]),
                       ["/a/Backup 2_Disc_1.iso", "/a/Backup 2_Disc_2.iso"])
    }

    func testARealFileIsSeen() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("KroutonImageSet_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let image = folder.appendingPathComponent("KROUTON_DISC.iso")
        try Data("first".utf8).write(to: image)
        let jobs = DiscImageSet.jobsReplacingNothing(cardPath: image.path, volumeLabels: [], writer: .diskImageTool)
        XCTAssertEqual(jobs.map(\.path), [folder.appendingPathComponent("KROUTON_DISC 2.iso").path])
    }

    // MARK: - Choosing the Folder (DATA-01)

    func testChoosingAFolderKeepsTheFileName() {
        let folder = URL(fileURLWithPath: "/Volumes/Archive", isDirectory: true)
        XCTAssertEqual(DiscImageSet.cardPath("~/Desktop/Backup.iso", movedTo: folder, defaultName: "X.dmg"), "/Volumes/Archive/Backup.iso")
        XCTAssertEqual(DiscImageSet.cardPath("", movedTo: folder, defaultName: "X.dmg"), "/Volumes/Archive/X.dmg")
        XCTAssertEqual(DiscImageSet.cardPath("~/Desktop/", movedTo: folder, defaultName: "X.dmg"), "/Volumes/Archive/X.dmg")
    }

    func testAnExtensionInCapitalsIsLookedForAsTyped() {
        let image = DiscImageSet.jobsReplacingNothing(cardPath: "/v/Movie.ISO", volumeLabels: ["A"], writer: .finishedImage,
                                                      isTaken: { $0 == "/v/Movie.ISO" })
        XCTAssertEqual(image.map(\.path), ["/v/Movie 2.ISO"])
        let album = DiscImageSet.jobsReplacingNothing(cardPath: "/v/Album.CUE", volumeLabels: ["A"], writer: .audio,
                                                      isTaken: { $0 == "/v/Album.CUE" })
        XCTAssertEqual(album.map(\.path), ["/v/Album 2.CUE"])
    }

    func testANumberAddedAtTheEndIsNoticed() {
        let job = DiscImageSet.jobs(cardPath: "/v/Backup.img", volumeLabels: ["A"])[0]
        XCTAssertFalse(DiscImageSet.wasRenamed([URL(fileURLWithPath: "/v/Backup.img.dmg")], job: job, writer: .diskImageTool))
        XCTAssertTrue(DiscImageSet.wasRenamed([URL(fileURLWithPath: "/v/Backup.img 2.dmg")], job: job, writer: .diskImageTool))
    }

    // MARK: - Files and Labels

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
