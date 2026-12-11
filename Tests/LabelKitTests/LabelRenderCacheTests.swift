#if canImport(XCTest)
import XCTest
#endif
import CoreGraphics
import Foundation
@testable import LabelKit
@testable import OpticalCore

// MARK: - Render Caches and Background Requests

/// The caches keep the newest renders within their budget and empty on request; the
/// background request renders exactly what the canvas drew before (same pixels) and finds it
/// in the cache afterwards.
final class LabelRenderCacheTests: XCTestCase {
    private static var space: CGColorSpace { CGColorSpace(name: CGColorSpace.sRGB)! }

    private static func image(_ side: Int, value: UInt8 = 128) -> CGImage {
        var pixels = [UInt8](repeating: value, count: side * side * 4)
        return pixels.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
        }
    }

    /// RGBA bytes, drawn the same way for any image.
    private static func bytes(_ image: CGImage) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: image.width * image.height * 4)
        out.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                                bytesPerRow: image.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            ctx?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return out
    }

    private static func panorama() -> PlanetSource {
        var pixels = [UInt8](repeating: 0, count: 64 * 32 * 4)
        for y in 0..<32 { for x in 0..<64 {
            let i = (y * 64 + x) * 4
            pixels[i] = UInt8(x * 4); pixels[i + 1] = y < 16 ? 0 : 200; pixels[i + 2] = y < 16 ? 220 : 0; pixels[i + 3] = 255
        } }
        let photo = pixels.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: 64, height: 32, bitsPerComponent: 8, bytesPerRow: 256, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
        }
        return PlanetSource(cgImage: photo, maxWidth: 64)!
    }

    private static func request(_ style: VectorBackgroundStyle, source: PlanetSource? = nil,
                                adjustments: BackgroundAdjustments = BackgroundAdjustments(), export: Bool = false) -> LabelBackgroundRequest {
        LabelBackgroundRequest(
            style: style, seedPattern: .holographicFoil, mirrorRig: .twoMirrorRosette, chamberTumble: 0.35,
            backdropLightness: 0.5, primaryColor: RGBAColor(r: 0.9, g: 0.2, b: 0.4), secondaryColor: RGBAColor(r: 0.1, g: 0.3, b: 0.8),
            angleDegrees: 45, facetCount: 8, adjustments: adjustments, planet: PlanetSettings(), planetSource: source,
            hubRatio: 0.15, diameterPoints: 240, isExport: export)
    }

    // MARK: - The Cache

    func testCacheKeepsTheNewestWithinItsBudget() {
        let cache = LabelRenderCache<Int>(maxEntries: 2, maxBytes: 3 * 64 * 64 * 4)
        cache.insert(Self.image(64), for: 1)
        cache.insert(Self.image(64), for: 2)
        XCTAssertNotNil(cache.image(for: 1))            // 1 is now the most recent
        cache.insert(Self.image(64), for: 3)
        XCTAssertNil(cache.image(for: 2), "the least recently used goes first")
        XCTAssertNotNil(cache.image(for: 1))
        XCTAssertNotNil(cache.image(for: 3))

        cache.insert(Self.image(128), for: 4)            // bigger than the whole budget: not kept
        XCTAssertNil(cache.image(for: 4))
        XCTAssertEqual(cache.usage.count, 2)

        let small = LabelRenderCache<Int>(maxEntries: 8, maxBytes: 2 * 64 * 64 * 4)
        for key in 0..<3 { small.insert(Self.image(64), for: key) }
        XCTAssertEqual(small.usage.count, 2, "the byte budget holds even below the entry limit")
        XCTAssertLessThanOrEqual(small.usage.bytes, 2 * 64 * 64 * 4)
    }

    func testPurgeEmptiesEveryCache() {
        let cache = LabelRenderCache<String>(maxEntries: 4, maxBytes: 1 << 20)
        cache.insert(Self.image(32), for: "a")
        _ = Self.request(.gpuKaleidoscope).render()
        LabelGeometry.purgeRenderCaches()
        XCTAssertEqual(cache.usage.count, 0)
        XCTAssertNil(Self.request(.gpuKaleidoscope).cachedImage())
    }

    // MARK: - Background Requests

    func testKindFollowsTheCanvasRules() {
        XCTAssertEqual(Self.request(.tinyPlanetGlobe).kind, .planet)
        XCTAssertEqual(Self.request(.gpuKaleidoscope).kind, .kaleidoscope)
        XCTAssertEqual(Self.request(.linearGradient).kind, .vector)
        var adjusted = BackgroundAdjustments()
        adjusted.brightness = 0.2
        XCTAssertEqual(Self.request(.linearGradient, adjustments: adjusted).kind, .kaleidoscope)
        XCTAssertEqual(Self.request(.templateDefault, adjustments: adjusted).kind, .vector)
        XCTAssertNil(Self.request(.linearGradient).render())
        XCTAssertNil(Self.request(.tinyPlanetGlobe).render(), "no photo yet")
    }

    func testOpticalRenderIsUnchanged() throws {
        LabelGeometry.purgeRenderCaches()
        let request = Self.request(.gpuKaleidoscope)
        XCTAssertNil(request.cachedImage())
        let rendered = try XCTUnwrap(request.render())
        XCTAssertTrue(request.cachedImage() === rendered, "the render is found in the cache afterwards")
        LabelGeometry.purgeRenderCaches()
        // What the canvas called before: 240 points on screen renders 336 pixels.
        let direct = try XCTUnwrap(LabelGeometry.kaleidoscopeBackground(
            style: .gpuKaleidoscope, seedPattern: .holographicFoil, mirrorRig: .twoMirrorRosette, chamberTumble: 0.35,
            backdropLightness: 0.5, primaryColor: RGBAColor(r: 0.9, g: 0.2, b: 0.4), secondaryColor: RGBAColor(r: 0.1, g: 0.3, b: 0.8),
            angleDegrees: 45, facetCount: 8, adjustments: BackgroundAdjustments(), dimensionPixels: 336))
        XCTAssertEqual(rendered.width, 336)
        XCTAssertEqual(Self.bytes(rendered), Self.bytes(direct))
    }

    func testPlanetWithAdjustmentsIsUnchanged() throws {
        LabelGeometry.purgeRenderCaches()
        let source = Self.panorama()
        var adjusted = BackgroundAdjustments()
        adjusted.saturation = 1.4
        adjusted.brightness = 0.05
        let request = Self.request(.tinyPlanetGlobe, source: source, adjustments: adjusted)
        let rendered = try XCTUnwrap(request.render())
        XCTAssertTrue(request.cachedImage() === rendered)
        LabelGeometry.purgeRenderCaches()
        // What the canvas drew before: the planet at twice 240 points, then the adjustments.
        let plain = try XCTUnwrap(PlanetProjection.render(source, settings: PlanetSettings(), pixels: 480, hubRatio: 0.15))
        let before = LabelGeometry.applyAdjustments(to: plain, adjusted)
        XCTAssertEqual(rendered.width, 480)
        XCTAssertEqual(Self.bytes(rendered), Self.bytes(before))
    }

    func testRequestsCompareByPanoramaDecode() {
        let source = Self.panorama()
        XCTAssertEqual(Self.request(.tinyPlanetGlobe, source: source), Self.request(.tinyPlanetGlobe, source: source))
        XCTAssertNotEqual(Self.request(.tinyPlanetGlobe, source: source), Self.request(.tinyPlanetGlobe, source: Self.panorama()))
        XCTAssertNotEqual(Self.request(.tinyPlanetGlobe, source: source), Self.request(.tinyPlanetGlobe, source: source, export: true))
    }

    func testTheRendererMatchesARenderHere() async throws {
        LabelGeometry.purgeRenderCaches()
        let request = Self.request(.gpuKaleidoscope)
        let result = await LabelBackgroundRenderer.shared.render(request)
        let offMain = try XCTUnwrap(result)
        XCTAssertTrue(request.render() === offMain, "the second render comes from the cache")
    }
}
