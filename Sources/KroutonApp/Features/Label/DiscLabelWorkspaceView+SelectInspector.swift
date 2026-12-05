import OpticalCore
import SwiftUI

// MARK: - Select Inspector

extension DiscLabelWorkspaceView {
    func selectOverviewInspector() -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Canvas Layers Overview", systemImage: "cursorarrow")
                .font(.subheadline.bold())

            HStack {
                Text("Background:")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                Button(verbatim: store.labelBackgroundStyle.title) {
                    activeTool = .background
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            HStack {
                Text("Vector Shapes (\(store.labelVectorShapes.count))")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                Button(KroutonL10n.tr("+ Shapes & Badges")) {
                    activeTool = .shapes
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            Divider()

            HStack {
                Text("Text Layers (\(store.labelTextElements.count))")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                Button(KroutonL10n.tr("+ Add Text")) {
                    addNewTextElement()
                    activeTool = .text
                }
                .buttonStyle(.borderedProminent)
                .tint(store.activeAccent)
                .controlSize(.mini)
            }

            if store.labelTextElements.isEmpty && store.labelVectorShapes.isEmpty {
                Text("Canvas is currently blank. Use the left tool rail to set a Circular Gradient, stamp Vector Shapes, or add Curved Arc Text.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.labelTextElements) { item in
                    Button {
                        store.labelSelectedTextID = item.id
                        activeTool = .text
                    } label: {
                        HStack {
                            Image(systemName: item.isCurvedArc ? "dial.medium.fill" : "text.aligncenter")
                            Text(verbatim: item.text).font(.caption.bold()).lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption2)
                        }
                        .padding(8)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(KroutonL10n.tr("Select Text Layer")) { store.labelSelectedTextID = item.id }
                        Button(KroutonL10n.tr("Duplicate Text Layer (180° Mirror)")) {
                            store.labelWorkspaceSubStore.recordUndoSnapshot(from: store)
                            var copy = item; copy.id = UUID(); copy.angleDegrees = fmod(item.angleDegrees + 180.0, 360.0)
                            copy.isBottomUpright = (copy.angleDegrees >= 110.0 && copy.angleDegrees <= 250.0)
                            store.labelTextElements.append(copy); store.labelSelectedTextID = copy.id
                        }.keyboardShortcut("d", modifiers: .command)
                        Divider()
                        Button(KroutonL10n.tr("Delete Text Layer"), role: .destructive) {
                            store.labelWorkspaceSubStore.recordUndoSnapshot(from: store)
                            store.labelTextElements.removeAll { $0.id == item.id }; store.labelSelectedTextID = store.labelTextElements.last?.id
                        }.keyboardShortcut(.delete, modifiers: .command)
                    }
                }
            }
        }
    }
}

// MARK: - Background Names

extension VectorBackgroundStyle {
    /// The background's name on the Background button; the raw values are saved, so they stay English.
    var title: String {
        switch self {
        case .templateDefault: return KroutonL10n.tr("Template Default")
        case .solidColor: return KroutonL10n.tr("Solid Color")
        case .linearGradient: return KroutonL10n.tr("Linear Gradient")
        case .radialGradient: return KroutonL10n.tr("Radial Gradient")
        case .angularGradient: return KroutonL10n.tr("Angular Sweep")
        case .gpuKaleidoscope: return KroutonL10n.tr("GPU Kaleidoscope")
        case .tinyPlanetGlobe: return KroutonL10n.tr("360° Tiny Planet")
        case .coverArtwork: return KroutonL10n.tr("Cover Artwork")
        }
    }
}
