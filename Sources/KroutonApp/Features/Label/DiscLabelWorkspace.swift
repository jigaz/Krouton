import LabelKit
import OpticalCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Disc Label Workspace

/// The label workspace's tools, one per button on the tool rail. `title` is the tool's name
/// (the button's help tag and VoiceOver label), `railLabel` the short word under its icon.
enum LabelTool: String, CaseIterable, Identifiable {
    case select     = "Select"
    case text       = "Text Tool"
    case shapes     = "Vector Shapes"
    case background = "Background"
    case planet     = "Panorama Planet"
    case adjust     = "Adjust FX"
    case discSize   = "Disc Size"
    case print      = "Print Setup"
    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .select:     return "cursorarrow"
        case .text:       return "textformat"
        case .shapes:     return "seal.fill"
        case .background: return "circle.lefthalf.filled"
        case .planet:     return "globe.americas.fill"
        case .adjust:     return "slider.horizontal.3"
        case .discSize:   return "ruler"
        case .print:      return "printer"
        }
    }

    var title: String {
        switch self {
        case .select:     return KroutonL10n.tr("Select")
        case .text:       return KroutonL10n.tr("Text Tool")
        case .shapes:     return KroutonL10n.tr("Vector Shapes")
        case .background: return KroutonL10n.tr("Background")
        case .planet:     return KroutonL10n.tr("Panorama Planet")
        case .adjust:     return KroutonL10n.tr("Adjust FX")
        case .discSize:   return KroutonL10n.tr("Disc Size")
        case .print:      return KroutonL10n.tr("Print Setup")
        }
    }

    var railLabel: String {
        switch self {
        case .select:     return KroutonL10n.tr("Move")
        case .text:       return KroutonL10n.tr("Text")
        case .shapes:     return KroutonL10n.tr("Shapes")
        case .background: return KroutonL10n.tr("Bg")
        case .planet:     return KroutonL10n.tr("Planet")
        case .adjust:     return KroutonL10n.tr("Adjust")
        case .discSize:   return KroutonL10n.tr("Size")
        case .print:      return KroutonL10n.tr("Print")
        }
    }
}

/// The Label workspace: the tool rail, the disc canvas at true size, and the chosen tool's
/// inspector. Its document is `store.label` (`LabelDocument`); undo is in
/// `store.labelWorkspaceSubStore`.
struct DiscLabelWorkspaceView: View {
    var store: StateStore
    @State var activeTool: LabelTool = .background
    @State var newPresetName: String = ""
    /// The workspace's width, measured; below 760 pt the inspector narrows to 236 pt.
    @State var labelWorkspaceWidth: CGFloat = 1000

    init(store: StateStore) {
        self.store = store
    }

    var safePresetIndex: Int {
        min(max(0, store.selectedLabelPresetIndex), max(0, store.labelPresets.count - 1))
    }

    var activePreset: DiscLabelGeometry {
        if let override = store.labelWorkspaceSubStore.workingGeometryOverride { return override }
        guard !store.labelPresets.isEmpty else {
            return DiscLabelGeometry(
                name: "Standard 120mm Disc",
                outerDiameterMM: 120.0,
                innerDiameterMM: 18.0,
                offsetXMM: 0.0,
                offsetYMM: 0.0
            )
        }
        return store.labelPresets[safePresetIndex]
    }

    var selectedTextIndex: Int? {
        guard let id = store.labelSelectedTextID else {
            return store.labelTextElements.isEmpty ? nil : 0
        }
        return store.labelTextElements.firstIndex(where: { $0.id == id })
    }

    var activeGeometryBinding: Binding<DiscLabelGeometry> {
        Binding(
            get: {
                if let override = store.labelWorkspaceSubStore.workingGeometryOverride { return override }
                guard !store.labelPresets.isEmpty else {
                    return DiscLabelGeometry(
                        name: "Standard 120mm Disc",
                        outerDiameterMM: 120.0,
                        innerDiameterMM: 18.0,
                        offsetXMM: 0.0,
                        offsetYMM: 0.0
                    )
                }
                let idx = min(max(0, store.selectedLabelPresetIndex), store.labelPresets.count - 1)
                return store.labelPresets[idx]
            },
            set: { store.labelWorkspaceSubStore.workingGeometryOverride = $0 }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            topHeaderBar(preset: activePreset)
            Divider()

            HStack(spacing: 0) {
                // 1. Photoshop-Style Left-Hand Vertical Icon Rail
                photoshopLeftToolRail()

                Divider()

                // 2. Center Dark Workspace Pasteboard + Blank Disc Canvas + Bottom Zoom/Grid Bar
                VStack(spacing: 0) {
                    GeometryReader { geo in
                        ZStack {
                            Color(red: 0.11, green: 0.12, blue: 0.14)

                            let baseDim = min(max(160, min(geo.size.width - 48, geo.size.height - 48)), 420)
                            DiscLabelArtworkCanvas(
                                preset: activePreset,
                                isExportMode: false,
                                diameterPoints: baseDim * CGFloat(store.labelCanvasZoom),
                                backgroundStyle: store.labelBackgroundStyle,
                                bgPrimaryColor: store.labelBgPrimaryColor,
                                bgSecondaryColor: store.labelBgSecondaryColor,
                                gradientMidpoint: store.labelGradientMidpoint,
                                gradientAngle: store.labelGradientAngle,
                                gpuSeedPattern: store.labelGPUSeedPattern,
                                kaleidoscopeFacets: store.labelKaleidoscopeFacets,
                                kaleidoscopeRig: store.labelKaleidoscopeRig,
                                chamberTumble: store.labelChamberTumble,
                                planet: store.labelPlanet,
                                planetSource: store.labelPlanetPreviewSource,
                                artwork: store.labelArtwork,
                                inkDensityPreview: store.labelPreviewInkDensity ? store.labelPrint.inkDensity : 1.0,
                                bgAdjustments: store.labelBgAdjustments,
                                vectorShapes: store.labelVectorShapes,
                                textElements: store.labelTextElements,
                                selectedTextID: store.labelSelectedTextID,
                                showAlignmentGrid: store.labelShowAlignmentGrid,
                                onSelectOrDragText: { targetID, newRadiusMM, newAngleDeg in
                                    store.labelWorkspaceSubStore.recordUndoSnapshot(from: store, coalesceWindow: 0.45)
                                    if let idx = store.labelTextElements.firstIndex(where: { $0.id == targetID }) {
                                        store.labelSelectedTextID = targetID
                                        if store.labelTextElements.indices.contains(idx) { store.labelTextElements[idx].radiusMM = newRadiusMM }
                                        if store.labelTextElements.indices.contains(idx) { store.labelTextElements[idx].angleDegrees = newAngleDeg }
                                        activeTool = .text
                                    }
                                },
                                onDragVectorShape: (activeTool == .shapes || store.labelTextElements.isEmpty) ? { shapeID, nx, ny in
                                    store.labelWorkspaceSubStore.recordUndoSnapshot(from: store, coalesceWindow: 0.45)
                                    if let idx = store.labelVectorShapes.firstIndex(where: { $0.id == shapeID }),
                                       store.labelVectorShapes.indices.contains(idx) {
                                        store.labelVectorShapes[idx] = LabelGeometry.recenterVectorShape(
                                            store.labelVectorShapes[idx],
                                            toNormalizedX: nx,
                                            normalizedY: ny
                                        )
                                        activeTool = .shapes
                                    }
                                } : nil,
                                onCommitFreehandStroke: (activeTool == .shapes && store.labelWorkspaceSubStore.isFreehandDrawMode) ? { pts in
                                    store.labelWorkspaceSubStore.recordUndoSnapshot(from: store)
                                    let (cr, cg, cb, _) = ColorMath.extractSRGB(store.activeAccent)
                                    let stroke = RGBAColor(r: Double(cr), g: Double(cg), b: Double(cb), a: 0.95)
                                    let recognized = LabelGeometry.recognizeAndVectorizeDrawnStroke(
                                        rawPoints: pts,
                                        autoSnapGeometry: store.labelWorkspaceSubStore.autoSnapFreehandShapes,
                                        strokeColor: stroke
                                    )
                                    store.labelVectorShapes.append(recognized)
                                    showTransientBanner("Added \(recognized.name)")
                                } : nil
                            )
                            .contextMenu {
                                Button(KroutonL10n.tr("Add Curved Text Layer")) { addDefaultCurvedTextLayer() }.keyboardShortcut("l", modifiers: [.command, .shift])
                                Button(store.labelShowAlignmentGrid ? "Hide 10mm Alignment Grid" : "Show 10mm Alignment Grid") { store.labelShowAlignmentGrid.toggle() }.keyboardShortcut("'", modifiers: .command)
                                Button(KroutonL10n.tr("Actual Size (100%)")) { store.labelCanvasZoom = 1.0 }.keyboardShortcut("0", modifiers: [.command, .option])
                                Divider()
                                Button(KroutonL10n.tr("Delete Selected Text Layer"), role: .destructive) { deleteSelectedLabelTextLayer() }.keyboardShortcut(.delete, modifiers: .command).disabled(store.labelSelectedTextID == nil)
                            }
                            .shadow(color: .black.opacity(0.45), radius: 16, y: 6)
                        }
                    }

                    // A zoomed-in disc stays on its pasteboard instead of drawing over the rail
                    // and the inspector.
                    .clipped()

                    Divider()
                    bottomCanvasStatusBar(preset: activePreset)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()

                // 3. Right Contextual Tool Inspector (Only shows controls for the active tool)
                ScrollView {
                    contextualInspectorPanel()
                        .padding(14)
                }
                .frame(width: labelWorkspaceWidth < 760 ? 236 : 296)
                .background(Color.primary.opacity(0.03))
            }
        }
        // A narrow workspace gives the inspector less, so the canvas keeps room for its bar.
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { labelWorkspaceWidth = $0 }
        // Auto Label's model loads while the editor is open and a title needs tidying, and goes
        // when the editor closes.
        .onAppear {
            LabelSuggester.editorDidOpen(currentTitle: store.discVolumeTitle.isEmpty ? store.labelDiscTitle : store.discVolumeTitle)
        }
        // The cached background renders (up to about 60 MB at the largest zoom) go too; coming
        // back renders the current one again.
        .onDisappear {
            LabelSuggester.editorDidClose()
            LabelGeometry.purgeRenderCaches()
        }
    }

    // MARK: - Subviews

    func showTransientBanner(_ message: String) {
        store.labelWorkspaceSubStore.transientStatusBanner = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if store.labelWorkspaceSubStore.transientStatusBanner == message {
                store.labelWorkspaceSubStore.transientStatusBanner = ""
            }
        }
    }
}
