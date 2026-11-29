import AudioKit
import Foundation
import XCTest
@testable import KroutonApp

// MARK: - Reading a Track List from Recognized Text

/// The parser behind Read Track List from Photo, fed lines laid out as Vision would report
/// them (boxes measured here from the photo's top left; see `RecognizedTextLine`).
final class CaseTrackListParserTests: XCTestCase {
    private func titles(_ list: CaseTrackList) -> [String] { list.entries.map(\.title) }

    func testSingleNumberedColumnWithLengthsAndSmallPrint() {
        let list = CaseTrackListParser.parse([
            RecognizedTextLine("THE BEATLES", x: 0.2, top: 0.05, width: 0.6, height: 0.06),
            RecognizedTextLine("Abbey Road", x: 0.3, top: 0.12, width: 0.4, height: 0.045),
            RecognizedTextLine("1. Come Together 4:20", x: 0.1, top: 0.3, width: 0.7),
            RecognizedTextLine("2. Something 3:03", x: 0.1, top: 0.35, width: 0.7),
            RecognizedTextLine("3. Maxwell's Silver Hammer 3:27", x: 0.1, top: 0.4, width: 0.7),
            RecognizedTextLine("℗ 1969 Apple Corps Ltd. All rights reserved.", x: 0.1, top: 0.9, width: 0.8, height: 0.02),
            RecognizedTextLine("CDP 7 46446 2", x: 0.1, top: 0.94, width: 0.3, height: 0.02),
        ])
        XCTAssertEqual(titles(list), ["Come Together", "Something", "Maxwell's Silver Hammer"])
        XCTAssertEqual(list.entries.map(\.number), [1, 2, 3])
        XCTAssertEqual(list.entries.map(\.seconds), [260, 183, 207])
        XCTAssertEqual(list.albumPerformer, "THE BEATLES")
        XCTAssertEqual(list.albumTitle, "Abbey Road")
    }

    func testTwoColumnsWithLengthsReadApartComeOutInOrder() {
        // Vision's order is not reading order: the columns are interleaved and the lengths,
        // printed at the right of each column, are separate observations.
        let list = CaseTrackListParser.parse([
            RecognizedTextLine("6:22", x: 0.88, top: 0.40, width: 0.07),
            RecognizedTextLine("01 Speak to Me", x: 0.05, top: 0.30, width: 0.3),
            RecognizedTextLine("04 Time", x: 0.55, top: 0.30, width: 0.3),
            RecognizedTextLine("1:30", x: 0.38, top: 0.30, width: 0.07),
            RecognizedTextLine("02 Breathe", x: 0.05, top: 0.35, width: 0.3),
            RecognizedTextLine("7:01", x: 0.88, top: 0.30, width: 0.07),
            RecognizedTextLine("05 The Great Gig in the Sky", x: 0.55, top: 0.35, width: 0.3),
            RecognizedTextLine("2:43", x: 0.38, top: 0.35, width: 0.07),
            RecognizedTextLine("03 On the Run", x: 0.05, top: 0.40, width: 0.3),
            RecognizedTextLine("4:36", x: 0.88, top: 0.35, width: 0.07),
            RecognizedTextLine("06 Money", x: 0.55, top: 0.40, width: 0.3),
            RecognizedTextLine("3:36", x: 0.38, top: 0.40, width: 0.07),
        ])
        XCTAssertEqual(titles(list), ["Speak to Me", "Breathe", "On the Run", "Time", "The Great Gig in the Sky", "Money"])
        XCTAssertEqual(list.entries.map(\.seconds), [90, 163, 216, 421, 276, 382])
    }

    func testUnnumberedColumnsAreReadColumnByColumnUnderASpanningTitle() {
        let list = CaseTrackListParser.parse([
            RecognizedTextLine("PINK FLOYD – The Dark Side of the Moon", x: 0.1, top: 0.05, width: 0.8, height: 0.06),
            RecognizedTextLine("Time .......", x: 0.55, top: 0.30, width: 0.3),
            RecognizedTextLine("7:01", x: 0.88, top: 0.30, width: 0.07),
            RecognizedTextLine("Speak to Me .......", x: 0.05, top: 0.30, width: 0.3),
            RecognizedTextLine("1:30", x: 0.38, top: 0.30, width: 0.07),
            RecognizedTextLine("On the Run .......", x: 0.55, top: 0.35, width: 0.3),
            RecognizedTextLine("3:36", x: 0.88, top: 0.35, width: 0.07),
            RecognizedTextLine("Breathe .......", x: 0.05, top: 0.35, width: 0.3),
            RecognizedTextLine("2:43", x: 0.38, top: 0.35, width: 0.07),
        ])
        XCTAssertEqual(titles(list), ["Speak to Me", "Breathe", "Time", "On the Run"])
        XCTAssertEqual(list.entries.map(\.number), [nil, nil, nil, nil])
        XCTAssertEqual(list.albumPerformer, "PINK FLOYD")
        XCTAssertEqual(list.albumTitle, "The Dark Side of the Moon")
    }

    func testPlainListTakesLargeTypeAtTheTopAsTheAlbum() {
        let list = CaseTrackListParser.parse([
            RecognizedTextLine("Kind of Blue", x: 0.25, top: 0.05, width: 0.5, height: 0.07),
            RecognizedTextLine("So What", x: 0.3, top: 0.3, width: 0.25),
            RecognizedTextLine("Freddie Freeloader", x: 0.28, top: 0.35, width: 0.35),
            RecognizedTextLine("Blue in Green", x: 0.3, top: 0.4, width: 0.3),
            RecognizedTextLine("All Blues", x: 0.32, top: 0.45, width: 0.2),
        ])
        XCTAssertEqual(titles(list), ["So What", "Freddie Freeloader", "Blue in Green", "All Blues"])
        XCTAssertEqual(list.albumTitle, "Kind of Blue")
        XCTAssertEqual(list.albumPerformer, "")
        XCTAssertTrue(list.entries.allSatisfy { $0.seconds == nil })
    }

    func testArtistTitleLinesOnACompilation() {
        let list = CaseTrackListParser.parse([
            RecognizedTextLine("Now That's Music", x: 0.2, top: 0.05, width: 0.6, height: 0.07),
            RecognizedTextLine("Blur – Song 2 2:02", x: 0.1, top: 0.3, width: 0.6),
            RecognizedTextLine("Oasis – Wonderwall 4:18", x: 0.1, top: 0.35, width: 0.6),
            RecognizedTextLine("Pulp - Common People (5:51)", x: 0.1, top: 0.4, width: 0.6),
        ])
        XCTAssertEqual(titles(list), ["Song 2", "Wonderwall", "Common People"])
        XCTAssertEqual(list.entries.map(\.performer), ["Blur", "Oasis", "Pulp"])
        XCTAssertEqual(list.entries.map(\.seconds), [122, 258, 351])
        XCTAssertEqual(list.albumTitle, "Now That's Music")
    }

    func testOneArtistOnEveryLineIsTheAlbumArtist() {
        let list = CaseTrackListParser.parse([
            RecognizedTextLine("Abba - Waterloo 2:46", x: 0.1, top: 0.3, width: 0.6),
            RecognizedTextLine("ABBA - SOS 3:20", x: 0.1, top: 0.35, width: 0.6),
            RecognizedTextLine("Abba - Mamma Mia 3:32", x: 0.1, top: 0.4, width: 0.6),
        ])
        XCTAssertEqual(titles(list), ["Waterloo", "SOS", "Mamma Mia"])
        XCTAssertEqual(list.entries.map(\.performer), ["", "", ""])
        XCTAssertEqual(list.albumPerformer, "Abba")
    }

    func testLoneNumbersJoinTheirTitlesAndNoiseIsDropped() {
        let list = CaseTrackListParser.parse([
            RecognizedTextLine("1", x: 0.05, top: 0.3, width: 0.03),
            RecognizedTextLine("Intro", x: 0.12, top: 0.3, width: 0.3),
            RecognizedTextLine("2)", x: 0.05, top: 0.35, width: 0.03),
            RecognizedTextLine("Outro", x: 0.12, top: 0.35, width: 0.3),
            RecognizedTextLine("STEREO", x: 0.4, top: 0.8, width: 0.1),
            RecognizedTextLine("www.example.com", x: 0.3, top: 0.85, width: 0.3),
            RecognizedTextLine("Made in the EU", x: 0.3, top: 0.9, width: 0.2),
            RecognizedTextLine("0 77774 64402 6", x: 0.3, top: 0.95, width: 0.3),
        ])
        XCTAssertEqual(titles(list), ["Intro", "Outro"])
        XCTAssertEqual(list.entries.map(\.number), [1, 2])
    }

    func testOneLine() {
        let alone = CaseTrackListParser.read("99 Luftballons", bareNumbers: false)
        XCTAssertNil(alone.number)
        XCTAssertEqual(alone.body, "99 Luftballons")

        let numbered = CaseTrackListParser.read("1. 99 Luftballons 3:52", bareNumbers: false)
        XCTAssertEqual(numbered.number, 1)
        XCTAssertEqual(numbered.body, "99 Luftballons")
        XCTAssertEqual(numbered.seconds, 232)

        XCTAssertEqual(CaseTrackListParser.read("07 Song", bareNumbers: true).number, 7)
        XCTAssertNil(CaseTrackListParser.read("1-800 Number", bareNumbers: true).number)
        XCTAssertEqual(CaseTrackListParser.read("Long One 1:02:03", bareNumbers: false).seconds, 3_723)
        XCTAssertEqual(CaseTrackListParser.read("3) Blackbird [2:18]", bareNumbers: false).body, "Blackbird")
        XCTAssertNil(CaseTrackListParser.read("Twelve 3:75", bareNumbers: false).seconds)

        XCTAssertTrue(CaseTrackListParser.allowsBareNumbers(["01 A", "02 B", "03 C"]))
        XCTAssertFalse(CaseTrackListParser.allowsBareNumbers(["99 Luftballons", "Other"]))
    }
}

// MARK: - Matching by Order and Length

final class CaseTrackListMatcherTests: XCTestCase {
    func testWithoutLengthsTracksArePairedByOrder() {
        XCTAssertEqual(CaseTrackListMatcher.match(trackSeconds: [200, 180, 240], entrySeconds: [nil, nil, nil]), [0, 1, 2])
        XCTAssertEqual(CaseTrackListMatcher.match(trackSeconds: [nil, nil], entrySeconds: [10, 20, 30]), [0, 1])
        XCTAssertEqual(CaseTrackListMatcher.match(trackSeconds: [], entrySeconds: [10]), [])
    }

    func testAnExtraLineOnThePhotoIsSkippedByLength() {
        XCTAssertEqual(CaseTrackListMatcher.match(trackSeconds: [200, 180, 240], entrySeconds: [200, 999, 181, 240]), [0, 2, 3])
        // An extra line at the top: the tracks count back from the first length that agrees.
        XCTAssertEqual(CaseTrackListMatcher.match(trackSeconds: [200, 180, 240], entrySeconds: [100, 201, 181, 239]), [1, 2, 3])
    }

    func testATrackMissingFromThePhotoGetsNothing() {
        XCTAssertEqual(CaseTrackListMatcher.match(trackSeconds: [200, 180, 240, 100], entrySeconds: [180, 240, 100]), [nil, 0, 1, 2])
    }

    func testLengthsWithinTwoSecondsAgree() {
        XCTAssertTrue(CaseTrackListMatcher.isClose(200, 202))
        XCTAssertFalse(CaseTrackListMatcher.isClose(200, 203))
        XCTAssertFalse(CaseTrackListMatcher.isClose(nil, 200))
    }

    func testProposalLeavesTypedTitlesUnticked() {
        var typed = AudioTrack(source: URL(fileURLWithPath: "/tmp/b.wav"), title: "My Own Name",
                               frameCount: 181 * 75, transitionToNext: TrackTransitionSpec())
        typed.userEdited.insert(.title)
        let tracks = [
            AudioTrack(source: URL(fileURLWithPath: "/tmp/a.wav"), title: "a", frameCount: 200 * 75,
                       transitionToNext: TrackTransitionSpec()),
            typed,
        ]
        let list = CaseTrackList(albumTitle: "Album", albumPerformer: "Artist", entries: [
            CaseTrackList.Entry(number: 1, title: "First", seconds: 201),
            CaseTrackList.Entry(number: 2, title: "Second", seconds: 180),
        ])
        let proposal = CaseTrackListMatcher.proposal(for: list, tracks: tracks, albumTitle: "", albumPerformer: "Typed")
        XCTAssertEqual(proposal.rows.map(\.title), ["First", "Second"])
        XCTAssertEqual(proposal.rows.map(\.isIncluded), [true, false])
        XCTAssertEqual(proposal.rows.map(\.lengthsAgree), [true, true])
        XCTAssertTrue(proposal.includesAlbumTitle)
        XCTAssertFalse(proposal.includesAlbumPerformer)
        XCTAssertEqual(proposal.recognizedTrackCount, 2)
    }
}

// MARK: - Corrections by the Model

final class CasePhotoCorrectionTests: XCTestCase {
    @MainActor func testOnlySmallCorrectionsAreKept() {
        XCTAssertEqual(CasePhotoReader.editDistance("kitten", "sitting"), 3)
        let originals = ["Yesterdav", "Come Toqether", "Help"]
        let answers = ["Yesterday", "Come Together", "A Completely Different Song"]
        XCTAssertEqual(CasePhotoReader.acceptedCorrections(answers, for: originals), ["Yesterday", "Come Together", "Help"])
        // A different number of titles: none is used.
        XCTAssertEqual(CasePhotoReader.acceptedCorrections(["Yesterday"], for: originals), originals)
        XCTAssertFalse(CasePhotoReader.isSmallCorrection("", of: "Help"))
    }

    @MainActor func testPromptListsTheTitlesInOrder() {
        let prompt = CasePhotoReader.prompt(["One", "Two"])
        XCTAssertTrue(prompt.contains("Answer with 2 titles"))
        XCTAssertTrue(prompt.hasSuffix("- One\n- Two"))
    }
}
