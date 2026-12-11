import AudioKit
import OpticalCore
import SwiftUI

extension AudioProjectController {

    // MARK: - CD-TEXT Enforced Bindings

    func titleBinding(_ trackID: UUID) -> Binding<String> {
        Binding(
            get: { [weak self] in self?.project.track(trackID)?.title ?? "" },
            set: { [weak self] in self?.setTitle($0, for: trackID) }
        )
    }

    func performerBinding(_ trackID: UUID) -> Binding<String> {
        Binding(
            get: { [weak self] in self?.project.track(trackID)?.performer ?? "" },
            set: { [weak self] in self?.setPerformer($0, for: trackID) }
        )
    }

    var albumTitleBinding: Binding<String> {
        Binding(
            get: { [weak self] in self?.project.albumTitle ?? "" },
            set: { [weak self] val in
                let clean = AudioProject.sanitizeCDTextField(val)
                self?.edit("Edit Album Title") { $0.albumTitle = clean }
            }
        )
    }

    var albumPerformerBinding: Binding<String> {
        Binding(
            get: { [weak self] in self?.project.albumPerformer ?? "" },
            set: { [weak self] val in
                let clean = AudioProject.sanitizeCDTextField(val)
                self?.edit("Edit Album Artist") { $0.albumPerformer = clean }
            }
        )
    }

    var upcBinding: Binding<String> {
        Binding(
            get: { [weak self] in self?.project.upc ?? "" },
            set: { [weak self] val in
                let clean = AudioProject.sanitizeUPCField(val)
                self?.edit("Edit UPC") { $0.upc = clean }
            }
        )
    }

    // MARK: - Multi-Disc Spanning & Per-Disc Persistent Metadata Bindings

    var targetDiscMediumBinding: Binding<SpanningDiscMedium> {
        Binding(
            get: { [weak self] in self?.project.targetDiscMedium ?? .cd80Min700MB },
            set: { [weak self] medium in
                self?.edit("Change Disc Capacity") { $0.targetDiscMedium = medium }
            }
        )
    }

    func discTitleBinding(forDisc discNumber: Int) -> Binding<String> {
        Binding(
            get: { [weak self] in self?.project.metadata(forDisc: discNumber).title ?? "" },
            set: { [weak self] newTitle in
                guard let self else { return }
                var meta = self.project.metadata(forDisc: discNumber)
                meta.title = newTitle
                self.edit("Edit Disc \(discNumber) Title") { $0.setMetadata(meta, forDisc: discNumber) }
            }
        )
    }

    func discPerformerBinding(forDisc discNumber: Int) -> Binding<String> {
        Binding(
            get: { [weak self] in self?.project.metadata(forDisc: discNumber).performer ?? "" },
            set: { [weak self] newPerf in
                guard let self else { return }
                var meta = self.project.metadata(forDisc: discNumber)
                meta.performer = newPerf
                self.edit("Edit Disc \(discNumber) Artist") { $0.setMetadata(meta, forDisc: discNumber) }
            }
        )
    }

    func discUPCBinding(forDisc discNumber: Int) -> Binding<String> {
        Binding(
            get: { [weak self] in self?.project.metadata(forDisc: discNumber).upc ?? "" },
            set: { [weak self] newUPC in
                guard let self else { return }
                var meta = self.project.metadata(forDisc: discNumber)
                meta.upc = newUPC
                self.edit("Edit Disc \(discNumber) UPC") { $0.setMetadata(meta, forDisc: discNumber) }
            }
        )
    }

    func toggleManualDiscBreak(before trackID: UUID) {
        guard project.tracks.canToggleManualDiscBreak(before: trackID) else { return }
        edit("Toggle Disc Break") {
            $0.update(trackID) { $0.startsNewDisc.toggle() }
        }
    }

    var writeCDTextBinding: Binding<Bool> {
        Binding(
            get: { [weak self] in self?.project.writeCDText ?? true },
            set: { [weak self] val in self?.edit("Toggle CD-TEXT") { $0.writeCDText = val } }
        )
    }
}
