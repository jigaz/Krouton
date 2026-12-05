import Foundation
import OpticalCore
import SwiftUI

struct DiscMediaPopover: View {
    let drive: OpticalDriveInfo
    let accent: Color

    var body: some View {
        let modeLabel = drive.isMediaErasable ? "REWRITABLE MEDIA" : (drive.isMediaBlank ? "WRITE-ONCE BLANK" : "MASTERED DISC")
        let usedStr = ByteCountFormatter.string(fromByteCount: drive.usedBytes, countStyle: .file)
        let freeStr = ByteCountFormatter.string(fromByteCount: drive.freeBytes, countStyle: .file)
        let concreteSpeeds = drive.availableWriteSpeeds.filter { !$0.lowercased().contains("auto") }
        let displaySpeeds = concreteSpeeds.isEmpty ? drive.availableWriteSpeeds : concreteSpeeds

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                DiscArtworkView(mediaType: drive.mediaType, isMediaPresent: drive.isMediaPresent, isErasable: drive.isMediaErasable, isBlank: drive.isMediaBlank)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: drive.statusBadgeText).font(.system(size: 15, weight: .bold, design: .rounded))
                        Text("• \(modeLabel)").font(.system(size: 10, weight: .heavy, design: .monospaced)).foregroundStyle(accent)
                    }
                    Text("\(drive.displayName) • FW \(drive.firmware) • \(drive.interconnect) • \(drive.bsdDeviceNode)")
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                    Text(verbatim: drive.bookStandard).font(.system(size: 11, weight: .medium))
                }
                Spacer()
            }
            .padding(12).background(Color.kroutonControlSurface).clipShape(RoundedRectangle(cornerRadius: 10))

            if !drive.isMediaPresent {
                Label("No optical media is loaded in this drive.", systemImage: "opticaldisc")
                    .font(.caption).foregroundStyle(.secondary).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.kroutonControlSurface).clipShape(RoundedRectangle(cornerRadius: 9))
            } else {
                ForEach(drive.mountedVolumes) { vol in
                    HStack(spacing: 10) {
                        Image(systemName: vol.isAudioCD ? "waveform.circle.fill" : "folder.fill.badge.gearshape").foregroundStyle(accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(vol.volumeName) • \(vol.filesystemFormat)").font(.system(size: 11, weight: .bold))
                            Text("\(vol.itemCount) Items • \(ByteCountFormatter.string(fromByteCount: vol.usedBytes, countStyle: .file))").font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(KroutonL10n.tr("Open in Finder")) { OSDesktopBridge.revealFolderInFinder(path: vol.mountPath) }.buttonStyle(.bordered).controlSize(.mini)
                    }.padding(9).background(Color.kroutonControlSurface).clipShape(RoundedRectangle(cornerRadius: 8))
                }

                HStack {
                    Text("Used: \(usedStr) (\(drive.usedSectorsLBA) LBA)").font(.system(size: 10, weight: .semibold, design: .monospaced))
                    Spacer()
                    if drive.freeSectorsLBA > 0 {
                        Text("Free: \(freeStr) (\(drive.freeSectorsLBA) LBA) • \(drive.redBookTimecodeCapacity)").font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                    } else {
                        Text("Free space not reported by the drive").font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                    }
                }.padding(9).background(Color.kroutonControlSurface).clipShape(RoundedRectangle(cornerRadius: 8))

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    specTile(icon: "building.2.crop.circle.fill", title: KroutonL10n.tr("ATIP / MID"), value: drive.mediaManufacturer)
                    specTile(icon: "drop.halffull", title: KroutonL10n.tr("RECORDING DYE"), value: drive.dyeChemistry)
                    specTile(icon: "laser.burst", title: KroutonL10n.tr("LASER & BLOCK"), value: "\(drive.laserWavelengthNA) • \(drive.sectorBlockSize)")
                    specTile(icon: "gauge.with.dots.needle.67percent", title: KroutonL10n.tr("WRITE SPEEDS"), value: displaySpeeds.joined(separator: " • "))
                }
            }
        }
        .padding(16).frame(width: 500).background(Color.kroutonWindowSurface)
    }

    func specTile(icon: String, title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 11, weight: .bold)).foregroundStyle(accent)
                Text(verbatim: title).font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary).lineLimit(1)
            }
            Text(verbatim: value).font(.system(size: 10, weight: .medium, design: .monospaced)).lineLimit(2)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(9).background(Color.kroutonControlSurface).clipShape(RoundedRectangle(cornerRadius: 9))
    }
}
