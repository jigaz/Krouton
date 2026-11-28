import CoreImage
import LabelKit
import OpticalCore
import SwiftUI

// MARK: - StateStore Label Export

extension StateStore {
    /// The disc geometry in use: the Disc Size override, else the chosen preset.
    @MainActor
    var activeLabelGeometry: DiscLabelGeometry {
        let idx = min(max(0, self.selectedLabelPresetIndex), max(0, self.labelPresets.count - 1))
        return self.labelWorkspaceSubStore.workingGeometryOverride ?? (self.labelPresets.isEmpty
            ? DiscLabelGeometry(name: "Standard 120mm Disc", outerDiameterMM: 120, innerDiameterMM: 18, offsetXMM: 0, offsetYMM: 0)
            : self.labelPresets[idx])
    }

    /// Opens a panorama for the planet background. Returns why it couldn't, or nil.
    @MainActor
    @discardableResult
    func loadPlanetPhoto(_ url: URL) -> String? {
        guard let source = Self.decodePlanetPreview(url) else {
            return "Krouton couldn't open \(url.lastPathComponent) as a photo."
        }
        applyPlanetPhoto(source, from: url)
        return nil
    }

    /// The planet preview of the photo at `url`, or nil when it isn't one. Decoding a large
    /// panorama takes a while, so a project being opened calls this off the main actor.
    nonisolated static func decodePlanetPreview(_ url: URL) -> PlanetSource? {
        PlanetSource.loadImage(at: url).flatMap { PlanetSource(cgImage: $0, maxWidth: 2_400) }
    }

    /// Shows a decoded planet photo, with a small thumbnail of it.
    @MainActor
    func applyPlanetPhoto(_ source: PlanetSource, from url: URL) {
        self.labelPlanetPhotoURL = url
        self.labelPlanetPreviewSource = source
        self.labelPlanetThumbnail = PlanetSource.loadImage(at: url, maxPixel: 720)
    }

    // MARK: - Export

    /// `.pngAndPDF` renders the label once and saves both files.
    enum LabelExportKind { case png, pdf, pngAndPDF }

    /// Renders the label at the print resolution with the print settings (ink, bleed) and saves
    /// it to `folder`, or Downloads. Returns the status line to show.
    @MainActor
    func exportDiscLabel(_ kind: LabelExportKind, to folder: URL? = nil) -> String {
        let preset = activeLabelGeometry
        let print = self.labelPrint
        let dpi = Double(max(150, min(1_200, print.dotsPerInch)))
        let pixels = CGFloat((preset.outerDiameterMM / 25.4 * dpi).rounded())
        var planetSource = self.labelPlanetPreviewSource
        if self.labelBackgroundStyle == .tinyPlanetGlobe, let url = self.labelPlanetPhotoURL,
           let full = PlanetSource.loadImage(at: url).flatMap({ PlanetSource(cgImage: $0, maxWidth: 8_192) }) {
            planetSource = full
        }
        let exportCanvas = DiscLabelArtworkCanvas(
            preset: preset,
            isExportMode: true,
            diameterPoints: pixels,
            backgroundStyle: self.labelBackgroundStyle,
            bgPrimaryColor: self.labelBgPrimaryColor,
            bgSecondaryColor: self.labelBgSecondaryColor,
            gradientMidpoint: self.labelGradientMidpoint,
            gradientAngle: self.labelGradientAngle,
            gpuSeedPattern: self.labelGPUSeedPattern,
            kaleidoscopeFacets: self.labelKaleidoscopeFacets,
            kaleidoscopeRig: self.labelKaleidoscopeRig,
            chamberTumble: self.labelChamberTumble,
            planet: self.labelPlanet,
            planetSource: planetSource,
            bgAdjustments: self.labelBgAdjustments,
            vectorShapes: self.labelVectorShapes,
            textElements: self.labelTextElements
        )
        let renderer = ImageRenderer(content: exportCanvas)
        renderer.scale = 1.0
        guard let rendered = renderer.cgImage else { return "Krouton couldn't render the label." }
        let inked = LabelGeometry.applyInk(to: rendered, density: print.inkDensity, blackLift: print.blackLift)
        let bled = LabelGeometry.addBleed(
            to: inked, outerMM: preset.outerDiameterMM, innerMM: preset.innerDiameterMM,
            bleedOuterMM: print.bleedOuterMM, bleedInnerMM: print.bleedInnerMM)
        let files = LabelGeometry.writeDiscLabelExportFiles(
            discCGImage: bled,
            presetName: preset.name,
            outerDiameterMM: preset.outerDiameterMM,
            innerDiameterMM: preset.innerDiameterMM,
            offsetXMM: preset.offsetXMM,
            offsetYMM: preset.offsetYMM,
            discTitle: self.discVolumeTitle,
            exportPNG: kind != .pdf,
            exportPDF: kind != .png,
            dpi: dpi,
            bleedOuterMM: print.bleedOuterMM,
            bleedInnerMM: print.bleedInnerMM,
            cropMarks: print.cropMarks,
            outputDirectory: folder)
        let folderName = folder?.lastPathComponent ?? "Downloads"
        let wanted = kind == .pngAndPDF ? 2 : 1
        let saved = [files.pngURL, files.pdfURL].compactMap { $0?.lastPathComponent }
        if saved.count == wanted {
            return "Saved \(saved.joined(separator: " and ")) to \(folderName)"
        }
        return "Krouton couldn't save the label to \(folderName)."
    }

    /// Saves the alignment test sheet (rings 1 mm apart and a crosshair) to Downloads.
    @MainActor
    func exportAlignmentTest() -> String {
        let preset = activeLabelGeometry
        guard let data = LabelGeometry.alignmentTestPDF(
            outerMM: preset.outerDiameterMM, innerMM: preset.innerDiameterMM,
            offsetXMM: preset.offsetXMM, offsetYMM: preset.offsetYMM) else { return "Krouton couldn't draw the test sheet." }
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        let url = folder.appendingPathComponent("Krouton_Alignment_Test_\(Int(preset.outerDiameterMM))mm.pdf")
        do {
            try data.write(to: url, options: .atomic)
            return "Saved \(url.lastPathComponent) to Downloads"
        } catch {
            return "Krouton couldn't save the test sheet: \(error.localizedDescription)"
        }
    }

    /// A label destination card: Label Print Sheet saves a PNG and a PDF, Vector PDF Label only
    /// the PDF, into the card's folder.
    @MainActor
    func executeLabelDestinationExport(_ card: DestinationCard) {
        let folder = card.labelExportFolderURL
        self.labelWorkspaceSubStore.transientStatusBanner = exportDiscLabel(card.kind == .discPrinter ? .pngAndPDF : .pdf, to: folder)
    }
}
