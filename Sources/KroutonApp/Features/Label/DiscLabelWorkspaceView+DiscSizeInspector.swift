import OpticalCore
import SwiftUI

// MARK: - Disc Size Inspector

extension DiscLabelWorkspaceView {
    func discSizeOverrideInspector() -> some View {
        let pIdx = safePresetIndex
        return VStack(alignment: .leading, spacing: 12) {
            Label("Disc Size & Preset Override", systemImage: "ruler")
                .font(.subheadline.bold())

            Text("Override the Inner Hub and Outer Rim diameters for the current disc, or save your custom geometry as a reusable preset in Settings.")
                .font(.caption)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Inner Hub Diameter (18–50 mm)")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(activePreset.innerDiameterMM)) mm")
                        .font(.caption2.monospaced().bold())
                }
                Slider(value: activeGeometryBinding.innerDiameterMM, in: 18...50, step: 1)

                HStack {
                    Text("Outer Disc Diameter (70–120 mm)")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(activePreset.outerDiameterMM)) mm")
                        .font(.caption2.monospaced().bold())
                }
                Slider(value: activeGeometryBinding.outerDiameterMM, in: 70...120, step: 1)

                HStack(spacing: 6) {
                    Button(KroutonL10n.tr("Full Hub (18/120)")) {
                        activeGeometryBinding.wrappedValue.innerDiameterMM = 18
                        activeGeometryBinding.wrappedValue.outerDiameterMM = 120
                    }.buttonStyle(.bordered).controlSize(.mini)

                    Button(KroutonL10n.tr("Standard (41/118)")) {
                        activeGeometryBinding.wrappedValue.innerDiameterMM = 41
                        activeGeometryBinding.wrappedValue.outerDiameterMM = 118
                    }.buttonStyle(.bordered).controlSize(.mini)

                    Button(KroutonL10n.tr("Mini 80mm")) {
                        activeGeometryBinding.wrappedValue.innerDiameterMM = 18
                        activeGeometryBinding.wrappedValue.outerDiameterMM = 80
                    }.buttonStyle(.bordered).controlSize(.mini)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Printer X Offset (-2.0 to +2.0 mm)")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(Measurement(value: activePreset.offsetXMM, unit: UnitLength.millimeters), format: .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1)).sign(strategy: .always())))
                        .font(.caption2.monospaced())
                }
                Slider(value: activeGeometryBinding.offsetXMM, in: -2.0...2.0, step: 0.1)

                HStack {
                    Text("Printer Y Offset (-2.0 to +2.0 mm)")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(Measurement(value: activePreset.offsetYMM, unit: UnitLength.millimeters), format: .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1)).sign(strategy: .always())))
                        .font(.caption2.monospaced())
                }
                Slider(value: activeGeometryBinding.offsetYMM, in: -2.0...2.0, step: 0.1)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Save Override as New Preset")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)

                TextField("New Preset Name (e.g. Verbatim Full Hub)...", text: $newPresetName)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)

                Button {
                    let trimmed = newPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let cur = store.labelPresets[pIdx]
                    let nameToSave = trimmed.isEmpty
                        ? "Custom Disc (\(Int(cur.outerDiameterMM))mm / \(Int(cur.innerDiameterMM))mm)"
                        : trimmed
                    let saved = DiscLabelGeometry(
                        name: nameToSave,
                        outerDiameterMM: cur.outerDiameterMM,
                        innerDiameterMM: cur.innerDiameterMM,
                        offsetXMM: cur.offsetXMM,
                        offsetYMM: cur.offsetYMM
                    )
                    store.labelPresets.append(saved)
                    store.selectedLabelPresetIndex = store.labelPresets.count - 1
                    newPresetName = ""
                    showTransientBanner("Saved Preset '\(nameToSave)'")
                } label: {
                    Label("Save as Preset in Settings", systemImage: "plus.circle.fill")
                        .font(.caption.bold())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(store.activeAccent)
                .controlSize(.small)
            }
        }
    }
}
