import OpticalCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Disc Label Header, Tool Rail and Canvas Bar

extension DiscLabelWorkspaceView {
    // MARK: - Header Bar

    /// One row while it fits (the preset line truncates); otherwise the preset picker and the
    /// buttons go below the title and wrap.
    func topHeaderBar(preset: DiscLabelGeometry) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                headerTitleBlock(preset: preset)
                    .frame(minWidth: 0, idealWidth: 220, maxWidth: .infinity, alignment: .leading)
                headerControls
            }
            VStack(alignment: .leading, spacing: 8) {
                headerTitleBlock(preset: preset)
                FlowRow(spacing: 10) {
                    headerControls
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private func headerTitleBlock(preset: DiscLabelGeometry) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "opticaldisc")
                .font(.title3)
                .foregroundStyle(store.activeAccent)

            VStack(alignment: .leading, spacing: 1) {
                Text("Optical Disc Label Designer")
                    .font(.headline.bold())
                    .lineLimit(1)
                Group {
                    if store.showsExpertDetail {
                        Text("\(preset.name) • Outer \(Int(preset.outerDiameterMM))mm / Hub \(Int(preset.innerDiameterMM))mm • Offset X:\(String(format: "%+.1f", preset.offsetXMM)) Y:\(String(format: "%+.1f", preset.offsetYMM))mm")
                    } else {
                        Text(verbatim: preset.name)
                    }
                }
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private var headerControls: some View {
        HStack(spacing: 10) {
            Text("Preset:")
                .font(.caption.bold())
                .foregroundStyle(.secondary)

            Picker(KroutonL10n.tr("Preset"), selection: Bindable(store).selectedLabelPresetIndex) {
                ForEach(store.labelPresets.indices, id: \.self) { idx in
                    Text(verbatim: store.labelPresets[idx].name).tag(idx)
                }
            }
            .labelsHidden()
            .frame(width: 195)
        }

        Button {
            Task { @MainActor in
                let summary = await AutoLabelStoreAdapter.generateAndApply(to: store)
                showTransientBanner(summary)
            }
        } label: {
            Label("Auto Label", systemImage: "wand.and.stars")
                .font(.caption.bold())
        }
        .buttonStyle(.borderedProminent)
        .tint(store.activeAccent)
        .controlSize(.small)
        .help("Fill in the label's title and subtitle from the disc's title and artist. With Apple Intelligence, a raw volume or file name becomes a readable title first")

        Button {
            exportLabel(.pdf)
        } label: {
            Label(store.showsExpertDetail ? "Export 1:1 PDF" : "Export PDF", systemImage: "printer.fill")
                .font(.caption.bold())
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .help("Save a 1:1 millimeter-calibrated Vector PDF print sheet to ~/Downloads")

        Button {
            exportLabel(.png)
        } label: {
            Group {
                if store.showsExpertDetail {
                    Label("Export \(store.labelPrint.dotsPerInch)-DPI PNG", systemImage: "square.and.arrow.down.fill")
                } else {
                    Label("Export PNG", systemImage: "square.and.arrow.down.fill")
                }
            }
                .font(.caption.bold())
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(store.activeAccent)
                .foregroundStyle(.white)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tool Rail

    /// The rail scrolls when the window is too short for all its buttons.
    func photoshopLeftToolRail() -> some View {
        ViewThatFits(in: .vertical) {
            toolRailContent
            ScrollView(.vertical, showsIndicators: false) {
                toolRailContent
            }
        }
        .frame(width: 58)
        .background(Color.primary.opacity(0.04))
    }

    private var toolRailContent: some View {
        VStack(spacing: 10) {
            ForEach(LabelTool.allCases) { tool in
                let isSelected = (activeTool == tool)
                Button {
                    activeTool = tool
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tool.iconName)
                            .font(.system(size: 15, weight: .semibold))
                        Text(verbatim: tool.railLabel)
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .frame(width: 44, height: 44)
                    .background(isSelected ? store.activeAccent : Color.primary.opacity(0.06))
                    .foregroundStyle(isSelected ? .white : .primary)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .help(tool.title)
                .accessibilityLabel(tool.title)
            }

            Divider().frame(width: 28)

            // Quick "+ Text" action right on the rail
            Button {
                addNewTextElement()
                activeTool = .text
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: "plus.bubble.fill")
                        .font(.system(size: 14, weight: .semibold))
                    Text("+Text")
                        .font(.system(size: 9, weight: .semibold))
                }
                .frame(width: 44, height: 40)
                .background(Color.primary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 9))
            }
            .buttonStyle(.plain)
            .help("Add a new curved or straight text layer to the disc")

            Spacer()

            // Reset to Blank White Disc at bottom of rail. Mini buttons: at small size the two
            // bordered buttons were wider than the rail's 46 pt inside.
            HStack(spacing: 4) {
                Button {
                    store.labelWorkspaceSubStore.undo(into: store)
                    showTransientBanner("Undid Last Canvas Edit")
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .accessibilityLabel("Undo")
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(!store.labelWorkspaceSubStore.canUndo)
                .keyboardShortcut("z", modifiers: .command)
                .help("Undo Label Canvas Edit (Cmd+Z)")

                Button {
                    store.labelWorkspaceSubStore.redo(into: store)
                    showTransientBanner("Redid Canvas Edit")
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                }
                .accessibilityLabel("Redo")
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(!store.labelWorkspaceSubStore.canRedo)
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .help("Redo Label Canvas Edit (Cmd+Shift+Z)")
            }

            Button {
                store.labelWorkspaceSubStore.recordUndoSnapshot(from: store)
                store.labelBackgroundStyle = .templateDefault
                store.labelBgAdjustments = BackgroundAdjustments()
                store.labelVectorShapes.removeAll()
                store.labelTextElements.removeAll()
                store.labelSelectedTextID = nil
                showTransientBanner("Reset to Blank White Printable Disc")
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Blank")
                        .font(.system(size: 9, weight: .medium))
                }
                .frame(width: 44, height: 40)
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Clear disc back to a blank white printable surface")
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 6)
        .frame(width: 58)
    }

    // MARK: - Canvas Bar (Zoom, Grid, Alignment Test)

    /// One line when it fits; otherwise the zoom controls above the grid toggle and status line.
    func bottomCanvasStatusBar(preset: DiscLabelGeometry) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                canvasZoomControls
                Divider().frame(height: 14)
                canvasGridToggle
                Spacer(minLength: 8)
                canvasStatusAndTest(preset: preset)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    canvasZoomControls
                }
                HStack(spacing: 10) {
                    canvasGridToggle
                    canvasStatusAndTest(preset: preset)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.03))
    }

    @ViewBuilder
    private var canvasZoomControls: some View {
        Button { store.labelCanvasZoom = max(0.65, store.labelCanvasZoom - 0.10) } label: {
            Image(systemName: "minus.magnifyingglass").font(.caption.bold())
        }.buttonStyle(.plain).accessibilityLabel(KroutonL10n.tr("Zoom Out Canvas")).help(KroutonL10n.tr("Zoom Out Canvas"))

        Slider(value: Bindable(store).labelCanvasZoom, in: 0.65...1.35)
            .frame(width: 90)
            .accessibilityLabel(KroutonL10n.tr("Label Canvas Zoom"))
            .accessibilityValue("\(Int((store.labelCanvasZoom * 100).rounded()))%")

        Button { store.labelCanvasZoom = min(1.35, store.labelCanvasZoom + 0.10) } label: {
            Image(systemName: "plus.magnifyingglass").font(.caption.bold())
        }.buttonStyle(.plain).accessibilityLabel(KroutonL10n.tr("Zoom In Canvas")).help(KroutonL10n.tr("Zoom In Canvas"))

        Button("100%") { store.labelCanvasZoom = 1.0 }
            .font(.caption2.monospaced())
            .buttonStyle(.bordered)
            .controlSize(.mini)
    }

    private var canvasGridToggle: some View {
        Toggle(isOn: Bindable(store).labelShowAlignmentGrid) {
            Label("10mm Grid", systemImage: "squareshape.split.3x3")
                .font(.caption2.bold())
        }
        .toggleStyle(.button)
        .controlSize(.small)
        .onChange(of: store.selectedLabelPresetIndex) { _, _ in store.labelWorkspaceSubStore.workingGeometryOverride = nil }
    }

    @ViewBuilder
    private func canvasStatusAndTest(preset: DiscLabelGeometry) -> some View {
        if !store.labelWorkspaceSubStore.transientStatusBanner.isEmpty {
            Text(verbatim: store.labelWorkspaceSubStore.transientStatusBanner)
                .font(.caption2.bold())
                .foregroundStyle(.green)
                .lineLimit(1)
        } else if store.showsExpertDetail {
            Text("\(store.labelTextElements.count) Text Layer(s) • Outer \(Int(preset.outerDiameterMM))mm / Hub \(Int(preset.innerDiameterMM))mm")
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }

        Button(KroutonL10n.tr("Alignment Test")) {
            showTransientBanner(store.exportAlignmentTest())
        }
        .help("Save rings 1 mm apart and a crosshair at 1:1, to print on a spare disc and read the tray offset")
        .font(.caption.bold())
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}
