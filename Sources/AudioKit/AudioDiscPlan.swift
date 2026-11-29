import Foundation
import OpticalCore

// Audio CD spanning on top of the shared planner (`DiscPlanner`, OpticalCore):
//
//   1. A track with no length doesn't count as any length. Until every track
//      has at least a probed length, the list shows one provisional disc.
//   2. Disc metadata follows the content. A manual break carries its own title,
//      performer and UPC, keyed by the track it sits before. Automatic discs keep
//      their metadata by disc number.
//   3. A capacity break that lands inside continuous music is reported, so the
//      user can move the break to a real pause.

// MARK: - Audio Disc Plan

/// One disc of an audio CD plan.
public struct AudioDisc: Identifiable, Sendable, Equatable {
    /// The disc's number, from 1.
    public let number: Int
    /// Its title, performer, UPC and volume label.
    public let metadata: DiscVolumeMetadata
    /// Its tracks, in order.
    public let tracks: [AudioTrack]
    /// Nil while lengths are provisional. Never guessed.
    public let layout: [AudioTrackLayout]?
    /// Frames its tracks take.
    public let usedFrames: Int64
    /// Frames the disc holds.
    public let capacityFrames: Int64
    /// Why this disc starts here.
    public let startedBecause: DiscBreakReason

    public var id: Int { number }
}

/// Something worth showing that doesn't block burning.
public enum AudioDiscWarning: Sendable, Equatable {
    /// The disc ends between two tracks joined by a crossfade or a gapless
    /// transition. The transition is ignored at a disc change, so the music is cut.
    case breakSplitsContinuousRun(discNumber: Int, lastTrackID: UUID, nextTrackID: UUID)
}

/// An audio CD split into discs, with problems and warnings.
public struct AudioDiscPlan: Sendable, Equatable {
    /// The discs, in order.
    public let discs: [AudioDisc]
    /// What blocks burning.
    public let issues: [DiscPlanIssue<UUID>]
    /// What the user should know.
    public let warnings: [AudioDiscWarning]
    /// True while a length is only a header estimate.
    public let isProvisional: Bool

    /// True when there is a disc, no issue and no estimated length.
    public var isBurnable: Bool { !discs.isEmpty && issues.isEmpty && !isProvisional }
}

extension AudioTrack {
    /// Exact once analysed; otherwise the header probe; otherwise unknown.
    var plannedLength: ItemCost? {
        if let frameCount { return .exact(frameCount) }
        if let probedFrameCount { return .estimated(probedFrameCount) }
        return nil
    }
}

extension AudioProject {
    /// The single plan the list, footer, cue compiler and burn queue all read.
    /// Compute it once per project change (in the controller), not per view.
    public func discPlan() -> AudioDiscPlan {
        let capacity = DiscCapacity(units: targetDiscMedium.maxRedBookFrames, maxItems: Self.maximumTracks)

        let planner = DiscPlanner<AudioTrack>(
            capacity: capacity,
            startsNewDisc: { $0.startsNewDisc }
        ) { track, previous in
            guard let length = track.plannedLength else { return nil }
            guard let previous else { return length }
            // The boundary belongs to the earlier track.
            let transition = previous.transitionToNext
            let previousLength = previous.plannedLength?.units ?? 0
            let adjustment: Int64 = transition.isCrossfading
                ? -Self.usableOverlap(transition, previousLength, length.units)
                : transition.preGapRedBookFrames
            return ItemCost(units: length.units + adjustment, isExact: length.isExact)
        }

        let plan = planner.plan(tracks)
        var warnings: [AudioDiscWarning] = []
        var discs: [AudioDisc] = []

        for disc in plan.discs {
            if disc.startedBecause == .capacity || disc.startedBecause == .itemLimit,
               let previousLast = discs.last?.tracks.last, let first = disc.items.first {
                let transition = previousLast.transitionToNext
                if transition.isCrossfading || transition.preGapRedBookFrames == 0 {
                    warnings.append(.breakSplitsContinuousRun(
                        discNumber: disc.number - 1, lastTrackID: previousLast.id, nextTrackID: first.id))
                }
            }
            discs.append(AudioDisc(
                number: disc.number,
                metadata: metadata(for: disc),
                tracks: disc.items,
                layout: plan.isProvisional ? nil : Self.layout(of: disc.items),
                usedFrames: disc.usedUnits,
                capacityFrames: disc.capacityUnits,
                startedBecause: disc.startedBecause
            ))
        }
        return AudioDiscPlan(discs: discs, issues: plan.issues, warnings: warnings, isProvisional: plan.isProvisional)
    }

    /// Manual discs own their metadata, anchored to their first track, so it
    /// travels with the music. Automatic discs fall back to the ordinal memory.
    private func metadata(for disc: PlannedDisc<AudioTrack>) -> DiscVolumeMetadata {
        if disc.startedBecause == .manual, let firstTrack = disc.items.first {
            if var anchored = anchoredDiscMetadata[firstTrack.id] {
                anchored.discNumber = disc.number
                return anchored
            }
            if var manual = firstTrack.manualDiscMetadata {
                manual.discNumber = disc.number
                return manual
            }
        }
        return metadata(forDisc: disc.number, firstTrack: disc.items.first)
    }

    /// Neither track may give up more than half its length to one crossfade.
    static func usableOverlap(_ transition: TrackTransitionSpec, _ previous: Int64, _ next: Int64) -> Int64 {
        max(0, min(transition.overlapRedBookFrames, previous / 2, next / 2))
    }

    /// Frame layout for one disc's tracks, numbered from 1. This is the same
    /// arithmetic as `layout()`, taking the tracks as a parameter so one function
    /// serves both the whole project and each disc. `layout()` can call it.
    static func layout(of tracks: [AudioTrack]) -> [AudioTrackLayout]? {
        var result: [AudioTrackLayout] = []
        var audioStart: Int64 = 0
        for (i, track) in tracks.enumerated() {
            guard let frames = track.frameCount else { return nil }
            var index00: Int64?
            var index01 = audioStart
            var overlap: Int64 = 0
            if i > 0, let previousFrames = tracks[i - 1].frameCount {
                let previousEnd = result[i - 1].audioStart + previousFrames
                let transition = tracks[i - 1].transitionToNext
                if transition.isCrossfading {
                    overlap = usableOverlap(transition, previousFrames, frames)
                    audioStart = previousEnd - overlap
                    index01 = audioStart + Int64((Double(overlap) * transition.spliceIndex01Ratio).rounded())
                } else {
                    let gap = transition.preGapRedBookFrames
                    audioStart = previousEnd + gap
                    index00 = gap > 0 ? previousEnd : nil
                    index01 = audioStart
                }
            }
            result.append(AudioTrackLayout(trackID: track.id, number: i + 1, audioStart: audioStart,
                                           index00: index00, index01: index01, overlapWithPrevious: overlap))
        }
        return result
    }
}

// How drag and drop over the inline disc headers maps onto this model:
//
//   Dragging a TRACK      -> `move(_:by:)`; the plan recomputes. The track keeps
//                            its own `startsNewDisc` flag only if breaks should
//                            travel with tracks; clearing it on move is simpler.
//   Dragging a MANUAL
//   DIVIDER row           -> clear the flag on the old first track, set it on the
//                            new one, and re-key `anchoredDiscMetadata` in the
//                            same edit, so the disc's title moves with the break.
//   Automatic headers     -> not draggable. Offer "Break here instead" on any
//                            earlier track, which sets a manual break.
//
// Invariants worth unit tests (none checks them yet):
//   - concatenating plan.discs' tracks gives back `tracks` in order
//   - no disc exceeds capacity unless a matching itemExceedsDisc issue exists
//   - deleting tracks never changes the metadata shown for a manual disc
//   - a provisional plan never contains a layout

extension AudioProject {
    /// The metadata for disc `discNumber`: the album's for disc 1, a manual break's own, the saved
    /// metadata for that number, or the album title with "(Disc N)".
    public func metadata(forDisc discNumber: Int, firstTrack: AudioTrack? = nil, totalDiscs: Int = 2) -> DiscVolumeMetadata {
        if discNumber <= 1 {
            return DiscVolumeMetadata(
                discNumber: 1,
                title: albumTitle,
                performer: albumPerformer,
                upc: upc,
                volumeLabel: SpanManifest.volumeLabel(base: albumTitle, discIndex: 1, discCount: totalDiscs),
                writeCDText: writeCDText
            )
        }
        if let firstTrack, firstTrack.startsNewDisc {
            if var anchored = anchoredDiscMetadata[firstTrack.id] {
                anchored.discNumber = discNumber
                anchored.volumeLabel = SpanManifest.volumeLabel(
                    base: anchored.volumeLabel.isEmpty ? anchored.title : anchored.volumeLabel,
                    discIndex: discNumber,
                    discCount: totalDiscs
                )
                return anchored
            }
            if var manual = firstTrack.manualDiscMetadata {
                manual.discNumber = discNumber
                manual.volumeLabel = SpanManifest.volumeLabel(
                    base: manual.volumeLabel.isEmpty ? manual.title : manual.volumeLabel,
                    discIndex: discNumber,
                    discCount: totalDiscs
                )
                return manual
            }
        }
        if let saved = discMetadata[discNumber] {
            var copy = saved
            copy.discNumber = discNumber
            copy.volumeLabel = SpanManifest.volumeLabel(
                base: saved.volumeLabel.isEmpty ? saved.title : saved.volumeLabel,
                discIndex: discNumber,
                discCount: totalDiscs
            )
            return copy
        }
        let defaultTitle = albumTitle.isEmpty ? "" : "\(albumTitle) (Disc \(discNumber))"
        return DiscVolumeMetadata(
            discNumber: discNumber,
            title: defaultTitle,
            performer: albumPerformer,
            upc: upc,
            volumeLabel: SpanManifest.volumeLabel(base: albumTitle, discIndex: discNumber, discCount: totalDiscs),
            writeCDText: writeCDText
        )
    }

    /// Saves metadata for disc `discNumber`: on the manual break that starts it when there is one,
    /// otherwise by number.
    public mutating func setMetadata(_ meta: DiscVolumeMetadata, forDisc discNumber: Int) {
        let plan = discPlan()
        let totalDiscs = max(2, plan.discs.count)
        let cleaned = DiscVolumeMetadata(
            discNumber: max(1, discNumber),
            title: Self.sanitizeCDTextField(meta.title),
            performer: Self.sanitizeCDTextField(meta.performer),
            upc: Self.sanitizeUPCField(meta.upc),
            volumeLabel: SpanManifest.volumeLabel(
                base: meta.volumeLabel.isEmpty ? meta.title : meta.volumeLabel,
                discIndex: discNumber,
                discCount: totalDiscs
            ),
            writeCDText: meta.writeCDText
        )
        if discNumber <= 1 {
            albumTitle = cleaned.title
            albumPerformer = cleaned.performer
            upc = cleaned.upc
            writeCDText = cleaned.writeCDText
            discMetadata[1] = cleaned
            return
        }
        if let disc = plan.discs.first(where: { $0.number == discNumber }),
           disc.startedBecause == .manual,
           let anchorID = disc.tracks.first?.id {
            anchoredDiscMetadata[anchorID] = cleaned
            update(anchorID) { $0.manualDiscMetadata = cleaned }
        } else {
            discMetadata[max(1, discNumber)] = cleaned
        }
    }

    /// Disc `discNumber` of the plan as a project of its own, to render and burn that disc, or
    /// nil while the plan can't be burned or has no such disc.
    public func project(forDisc discNumber: Int) -> AudioProject? {
        let plan = discPlan()
        guard plan.isBurnable, let disc = plan.discs.first(where: { $0.number == discNumber }),
              !disc.tracks.isEmpty else { return nil }
        return keeping(disc.tracks, as: disc.metadata)
    }

    /// The cue sheet of one disc of the plan, or nil while the plan can't be burned.
    public func compileCueSheet(forDisc discNumber: Int, masterBinFilename: String? = nil) -> String? {
        let plan = discPlan()
        guard plan.isBurnable,
              let targetDisc = plan.discs.first(where: { $0.number == discNumber }),
              let discLayout = targetDisc.layout,
              !targetDisc.tracks.isEmpty else { return nil }

        var subProject = AudioProject(
            albumTitle: targetDisc.metadata.title,
            albumPerformer: targetDisc.metadata.performer,
            upc: targetDisc.metadata.upc,
            writeCDText: targetDisc.metadata.writeCDText,
            defaultTransition: defaultTransition
        )
        let binName = masterBinFilename ?? (plan.discs.count > 1 ? String(format: "KROUTON_AUDIO_DISC_%02d.BIN", discNumber) : "KROUTON_AUDIO_MASTER.BIN")
        let _ = subProject.append(targetDisc.tracks.map(\.source))
        for (i, src) in targetDisc.tracks.enumerated() {
            let dstID = subProject.tracks[i].id
            subProject.update(dstID) {
                $0.title = src.title
                $0.performer = src.performer
                _ = $0.setISRC(src.isrc)
                $0.frameCount = src.frameCount
                $0.transitionToNext = src.transitionToNext
            }
        }
        return RedBookAudio.compileCueSheet(
            project: subProject,
            layout: discLayout,
            masterBinFilename: binName
        )
    }
}
