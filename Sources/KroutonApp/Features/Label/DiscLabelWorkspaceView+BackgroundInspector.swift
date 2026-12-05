import OpticalCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Background Inspector

extension DiscLabelWorkspaceView {
    // MARK: - Background Tool

    func backgroundToolInspector() -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Background Fill", systemImage: "circle.lefthalf.filled")
                .font(.subheadline.bold())

            Text("Choose a blank printable disc, a solid color, or a smooth circular gradient radiating from the center hub to the outer rim.")
                .font(.caption)
                .foregroundStyle(.secondary)

            // 6 Clean Background & GPU Procedural Modes
            VStack(spacing: 6) {
                backgroundModeButton(title: KroutonL10n.tr("Blank White Printable Disc"), subtitle: KroutonL10n.tr("Clean white ink-saving surface"), style: .templateDefault, icon: "circle")
                backgroundModeButton(title: KroutonL10n.tr("Circular (Radial) Gradient"), subtitle: KroutonL10n.tr("Hub-to-rim concentric color blend"), style: .radialGradient, icon: "circle.circle.fill")
                backgroundModeButton(title: KroutonL10n.tr("Linear Gradient"), subtitle: KroutonL10n.tr("Directional angled color blend"), style: .linearGradient, icon: "lessthan.circle.fill")
                backgroundModeButton(title: KroutonL10n.tr("Solid Disc Color"), subtitle: KroutonL10n.tr("Uniform edge-to-edge fill"), style: .solidColor, icon: "circle.fill")
                backgroundModeButton(title: KroutonL10n.tr("GPU Silk Kaleidoscope"), subtitle: KroutonL10n.tr("Radial symmetric prism reflections"), style: .gpuKaleidoscope, icon: "sparkles")
                backgroundModeButton(title: KroutonL10n.tr("Panorama Planet"), subtitle: KroutonL10n.tr("Wrap a panorama photo into the disc"), style: .tinyPlanetGlobe, icon: "globe.americas.fill")
                if store.labelArtwork != nil {
                    backgroundModeButton(title: KroutonL10n.tr("Cover Artwork"), subtitle: KroutonL10n.tr("The artwork Auto-Label found"), style: .coverArtwork, icon: "photo.circle.fill")
                }
            }

            if store.labelBackgroundStyle == .tinyPlanetGlobe {
                Divider()
                Button {
                    activeTool = .planet
                } label: {
                    Label("Open the Planet Controls", systemImage: "globe.americas")
                }
                .controlSize(.small)
            } else if store.labelBackgroundStyle != .templateDefault {
                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    ColorPicker(
                        store.labelBackgroundStyle == .radialGradient ? "Inner Hub Color:" : "Primary Color:",
                        selection: Bindable(store).labelBgPrimaryColor
                    )
                    .font(.caption.bold())

                    if store.labelBackgroundStyle != .solidColor {
                        ColorPicker(
                            store.labelBackgroundStyle == .radialGradient ? "Outer Rim Color:" : "Secondary Color:",
                            selection: Bindable(store).labelBgSecondaryColor
                        )
                        .font(.caption.bold())

                        Button {
                            let tmp = store.labelBgPrimaryColor
                            store.labelBgPrimaryColor = store.labelBgSecondaryColor
                            store.labelBgSecondaryColor = tmp
                        } label: {
                            Label("Swap Inner / Outer Colors", systemImage: "arrow.up.arrow.down")
                                .font(.caption2.bold())
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Quick Workspace Palettes")
                                .font(.caption2.bold())
                                .foregroundStyle(.secondary)
                            HStack(spacing: 5) {
                                colorPairSwatch(KroutonL10n.tr("Paper"), primary: .white, secondary: Color(red: 0.88, green: 0.93, blue: 0.98))
                                colorPairSwatch(KroutonL10n.tr("Ocean"), primary: Color(red: 0.78, green: 0.96, blue: 0.99), secondary: Color(red: 0.16, green: 0.56, blue: 0.92))
                                colorPairSwatch(KroutonL10n.tr("Sunset"), primary: Color(red: 0.99, green: 0.92, blue: 0.76), secondary: Color(red: 0.94, green: 0.38, blue: 0.52))
                                colorPairSwatch(KroutonL10n.tr("Mint"), primary: Color(red: 0.86, green: 0.98, blue: 0.91), secondary: Color(red: 0.18, green: 0.78, blue: 0.58))
                            }
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(store.labelBackgroundStyle == .gpuKaleidoscope
                                     ? "Backdrop Brightness (Ink Saver)"
                                     : "Gradient Midpoint")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(Int(store.labelGradientMidpoint * 100))%")
                                    .font(.caption2.monospaced())
                            }
                            Slider(value: Bindable(store).labelGradientMidpoint, in: 0.0...1.0)
                        }
                    }

                    if store.labelBackgroundStyle == .linearGradient || store.labelBackgroundStyle == .gpuKaleidoscope {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(store.labelBackgroundStyle == .linearGradient ? "Gradient Angle" : "Rotation / Spin Angle")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(Int(store.labelGradientAngle))°")
                                    .font(.caption2.monospaced())
                            }
                            Slider(value: Bindable(store).labelGradientAngle, in: 0...360, step: 5)
                        }
                    }

                    if store.labelBackgroundStyle == .gpuKaleidoscope {
                        Divider()

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Optical Object Chamber")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button {
                                    store.labelChamberTumble = Double.random(in: 0.02...0.98)
                                    store.labelGradientAngle = Double(Int.random(in: 0...71) * 5)
                                } label: {
                                    Label("Tumble Gems", systemImage: "dice.fill")
                                        .font(.system(size: 10, weight: .bold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(store.activeAccent)
                                        .foregroundStyle(.white)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .help("Randomize the physical glass shards and mirror angle inside the optical chamber")
                            }

                            Picker(KroutonL10n.tr("Object Chamber"), selection: Bindable(store).labelGPUSeedPattern) {
                                Text("Stained Glass & Gem Shards").tag(GPUSeedPattern.neonLaserPrism)
                                Text("Dichroic Neon Filaments").tag(GPUSeedPattern.cyberSunburst)
                                Text("Liquid Oil Interference").tag(GPUSeedPattern.holographicFoil)
                                Text("Botanical Golden Spirals").tag(GPUSeedPattern.cmykHalftone)
                            }
                            .labelsHidden()

                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text("Chamber Tumble (Slide Shards)")
                                        .font(.caption2.bold())
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text("\(Int(store.labelChamberTumble * 100))%")
                                        .font(.caption2.monospaced())
                                }
                                Slider(value: Bindable(store).labelChamberTumble, in: 0.0...1.0)
                            }

                            Text("Optical Mirror Assembly")
                                .font(.caption2.bold())
                                    .foregroundStyle(.secondary)

                                Picker(KroutonL10n.tr("Mirror Rig"), selection: Bindable(store).labelKaleidoscopeRig) {
                                    ForEach(KaleidoscopeMirrorRig.allCases) { rig in
                                        Text(verbatim: rig.title).tag(rig)
                                    }
                                }
                                .labelsHidden()

                                Stepper("Mirror Facets / Scale: \(store.labelKaleidoscopeFacets)×", value: Bindable(store).labelKaleidoscopeFacets, in: 3...16)
                                    .font(.caption.bold())
                        }
                    }
                }
            }
        }
    }

    func backgroundModeButton(title: String, subtitle: String, style: VectorBackgroundStyle, icon: String) -> some View {
        let isSel = (store.labelBackgroundStyle == style)
        return Button {
            store.labelBackgroundStyle = style
            if style == .tinyPlanetGlobe { activeTool = .planet }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: title).font(.caption.bold())
                    Text(verbatim: subtitle).font(.system(size: 10)).opacity(0.8)
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(isSel ? store.activeAccent : Color.primary.opacity(0.06))
            .foregroundStyle(isSel ? .white : .primary)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Swatches

    func colorPairSwatch(_ label: String, primary: Color, secondary: Color) -> some View {
        Button {
            store.labelWorkspace.recordUndoSnapshot(from: store)
            store.labelBgPrimaryColor = primary
            store.labelBgSecondaryColor = secondary
        } label: {
            HStack(spacing: 4) {
                Circle().fill(LinearGradient(colors: [primary, secondary], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 10, height: 10)
                Text(verbatim: label).font(.system(size: 10, weight: .semibold))
            }
            .padding(.horizontal, 7).padding(.vertical, 4)
            .background(Color.primary.opacity(0.07)).clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Mirror Rig Names

extension KaleidoscopeMirrorRig {
    /// The rig's name as shown; the raw values are saved in label designs.
    var title: String {
        switch self {
        case .twoMirrorRosette: return KroutonL10n.tr("2-Mirror Mandala")
        case .threeMirrorPrism: return KroutonL10n.tr("3-Mirror Triangle Lattice")
        case .eightFoldStarTile: return KroutonL10n.tr("8-Fold Star Tile")
        }
    }
}
