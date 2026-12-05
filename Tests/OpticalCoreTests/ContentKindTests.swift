#if canImport(XCTest)
import XCTest
#endif
import Foundation
import OpticalCore

/// Pins which kind of content each format takes, so the content follows you between formats of
/// one kind and each kind keeps its own list (`ContentKind`). The deck that keeps the lists is
/// tested in `KroutonAppTests/ContentKindDeckTests.swift`.
final class ContentKindTests: XCTestCase {
    func testTheAudioFormatsShareOneKind() {
        for format in [FormatID.cdDA, .mp3CD, .cdExtra, .dtsCD, .dvdAudio] {
            XCTAssertEqual(format.contentKind, ContentKind.audio)
        }
    }

    func testTheDataFormatsShareOneKind() {
        for format in [FormatID.dataHybrid, .dataUDFModern, .bd25, .bd50, .bdUHD, .dataAppleAPFS, .dataRetroISO, .mdiscVault, .dvdRAM, .macos9HFS, .photoCD] {
            XCTAssertEqual(format.contentKind, ContentKind.data)
        }
    }

    func testTheVideoFormatsShareOneKind() {
        for format in [FormatID.dvdVideo, .bdOnDVD, .bluRayVideo, .vcdSVCD] {
            XCTAssertEqual(format.contentKind, ContentKind.video)
        }
    }

    func testImageAndGameFormatsKeepASlotEach() {
        let single: [FormatID] = [.imageBurn, .consoleWii, .consoleGC, .consolePS2, .consolePS1,
                                  .consoleXbox, .consoleDC, .consoleSaturn, .console3DO]
        for format in single {
            XCTAssertEqual(format.contentKind, ContentKind.single(format))
        }
        XCTAssertEqual(Set(single.map(\.contentKind)).count, single.count)
    }

    func testEveryFormatHasExactlyOneKind() {
        let audio = FormatID.allCases.filter { $0.contentKind == .audio }
        let data = FormatID.allCases.filter { $0.contentKind == .data }
        let video = FormatID.allCases.filter { $0.contentKind == .video }
        let single = FormatID.allCases.filter { if case .single = $0.contentKind { return true } else { return false } }
        XCTAssertEqual(audio.count + data.count + video.count + single.count, FormatID.allCases.count)
    }

    func testTheKindFollowsTheWorkspaceTheCatalogOpens() {
        for spec in OpticalWorkflowCatalog.defaultFormats {
            guard let format = spec.formatID else { continue }
            let expected: ContentKind
            switch spec.workspaceKind {
            case .redBookAudio, .carSafeMP3Audio: expected = .audio
            case .videoAuthoring: expected = .video
            case .dataAndArchival: expected = .data
            case .discImageInspector, .retroConsole: expected = .single(format)
            }
            XCTAssertEqual(format.contentKind, expected)
        }
    }

    func testTheBluRayDataFormatsBurnFilesAtTheirOwnSize() {
        for format in [FormatID.bd25, .bd50, .bdUHD] {
            XCTAssertTrue(format.burnSupport == BurnSupport.dataDisc)
            XCTAssertTrue(format.writesUDF250DataImage)
        }
        XCTAssertTrue(FormatID.dataUDFModern.writesUDF250DataImage)
        XCTAssertFalse(FormatID.dataHybrid.writesUDF250DataImage)
        XCTAssertEqual(SpanningDiscMedium.allowedMedia(forFormatID: "bd-25"), [.bd25Single])
        XCTAssertEqual(SpanningDiscMedium.allowedMedia(forFormatID: "bd-50"), [.bd50Dual])
        XCTAssertEqual(SpanningDiscMedium.allowedMedia(forFormatID: "bd-uhd"), [.bdxl100Triple, .bdxl128Quad])
        XCTAssertEqual(SpanningDiscMedium.defaultMedium(forFormatID: "bd-50"), .bd50Dual)
    }

    func testBluRayVideoIsOneFormatWithAPickedSize() {
        XCTAssertEqual(FormatID.bluRayVideo.rawValue, "bluray-video")
        XCTAssertTrue(FormatID.bluRayVideo.burnSupport == BurnSupport.bluRayVideo)
        XCTAssertEqual(SpanningDiscMedium.allowedMedia(forFormatID: "bluray-video"),
                       [.bd25Single, .bd50Dual, .bdxl100Triple, .bdxl128Quad])
        XCTAssertEqual(SpanningDiscMedium.defaultMedium(forFormatID: "bluray-video"), .bd25Single)
        XCTAssertEqual(OpticalWorkflowCatalog.defaultFormats.count, 29)
        let spec = OpticalWorkflowCatalog.defaultFormats.first { $0.id == "bluray-video" }
        XCTAssertTrue(spec?.workspaceKind == MasteringWorkspaceKind.videoAuthoring)
    }

    func testStorageKeysRoundTrip() {
        var kinds: [ContentKind] = [.audio, .data, .video]
        kinds.append(contentsOf: FormatID.allCases.map(\.contentKind))
        for kind in kinds {
            XCTAssertEqual(ContentKind(storageKey: kind.storageKey), kind)
        }
        XCTAssertTrue(ContentKind(storageKey: "single:no-such-format") == nil)
        XCTAssertTrue(ContentKind(storageKey: "music") == nil)
    }
}
