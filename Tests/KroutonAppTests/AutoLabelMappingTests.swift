import Foundation
import LabelKit
import OpticalCore
import XCTest
@testable import KroutonApp

/// How Auto-Label's composition lands on the label's text layers, and the line it shows after.
@MainActor
final class AutoLabelMappingTests: XCTestCase {
    private func composition(rim: String = "SUMMER TAPES • THE BAND", lines: [String] = ["01. One", "02. Two"]) -> AutoLabelComposition {
        AutoLabelComposition(titleText: "Summer Tapes", subtitleText: "The Band", rimBannerText: rim,
                             tracklistLines: lines, artwork: nil, palette: nil)
    }

    func testTitleRimAndTrackListBecomeTextLayers() {
        let layers = AutoLabelStoreAdapter.textLayers(for: composition(), overArtwork: false, replacing: [])
        XCTAssertEqual(layers.map(\.id), [AutoLabelStoreAdapter.titleLayerID, AutoLabelStoreAdapter.rimLayerID,
                                          AutoLabelStoreAdapter.trackListLayerID])
        XCTAssertEqual(layers[0].text, "Summer Tapes")
        XCTAssertTrue(layers[0].isCurvedArc)
        XCTAssertEqual(layers[0].angleDegrees, 0, "the title is on the top arc")
        XCTAssertEqual(layers[1].text, "SUMMER TAPES • THE BAND")
        XCTAssertTrue(layers[1].isBottomUpright, "the rim line reads upright along the bottom")
        XCTAssertEqual(layers[1].angleDegrees, 180)
        XCTAssertEqual(layers[2].text, "01. One\n02. Two")
        XCTAssertFalse(layers[2].isCurvedArc)
        XCTAssertFalse(layers.contains { $0.hasDropShadow })
    }

    func testRunningAgainReplacesItsOwnLayersAndKeepsThePersons() {
        let mine = LabelTextElement(text: "FOR ANNA", isCurvedArc: false, radiusMM: 30, angleDegrees: 270)
        let first = AutoLabelStoreAdapter.textLayers(for: composition(), overArtwork: false, replacing: [mine])
        let second = AutoLabelStoreAdapter.textLayers(for: composition(lines: ["01. Only"]), overArtwork: true, replacing: first)
        XCTAssertEqual(second.count, 4)
        XCTAssertEqual(second[0], mine)
        XCTAssertEqual(second.last?.text, "01. Only")
        XCTAssertTrue(second.dropFirst().allSatisfy { $0.hasDropShadow && $0.color == RGBAColor(r: 1, g: 1, b: 1) },
                      "over artwork the text is white with a shadow")
    }

    func testNoRimOrTrackListMeansNoLayerForThem() {
        let layers = AutoLabelStoreAdapter.textLayers(for: composition(rim: "", lines: []), overArtwork: false, replacing: [])
        XCTAssertEqual(layers.map(\.id), [AutoLabelStoreAdapter.titleLayerID])
    }

    func testTheSummaryNamesOnlyWhatWasSet() {
        let all = AutoLabelStoreAdapter.summary([.title, .artwork, .colors, .trackList, .rim])
        XCTAssertTrue(all.hasPrefix(String(format: KroutonL10n.tr("Set the %@"), "")))
        for part in ["title", "artwork", "colors", "track list", "rim"] {
            XCTAssertTrue(all.contains(KroutonL10n.tr(part)), part)
        }
        XCTAssertTrue(all.hasSuffix("."))

        let titleOnly = AutoLabelStoreAdapter.summary([.title, .trackList])
        XCTAssertFalse(titleOnly.contains(KroutonL10n.tr("artwork")))
        XCTAssertFalse(titleOnly.contains(KroutonL10n.tr("colors")))
        XCTAssertFalse(all.uppercased().contains("KROUTON"))

        let tidied = AutoLabelStoreAdapter.summary([.title], titleTidied: true)
        XCTAssertTrue(tidied.contains(KroutonL10n.tr("; title tidied on this Mac by Apple Intelligence")))
    }
}
