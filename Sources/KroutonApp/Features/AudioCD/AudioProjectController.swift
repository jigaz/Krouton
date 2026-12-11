import AudioKit
import OpticalCore
import SwiftUI

// MARK: - Audio CD Project

/// The Audio CD editor's model: the `AudioProject` (tracks, pauses, crossfades, CD-Text),
/// each track's analysis, and the transition being dragged. Edits are previewed live while a
/// gesture runs and committed once at its end, with undo; every commit is saved for crash
/// recovery. `StateStore.audioController` holds the one instance.
@MainActor
@Observable
final class AudioProjectController {

    struct LiveTransition: Equatable {
        let trackID: UUID
        var spec: TrackTransitionSpec
    }

    enum AnalysisState {
        case pending
        case ready(TrackAnalysis)
        case failed(String)
    }

    private(set) var project: AudioProject
    private(set) var liveTransition: LiveTransition?
    private(set) var analysis: [UUID: AnalysisState] = [:]

    @ObservationIgnored var undoManager: UndoManager?
    @ObservationIgnored private let service: AudioAnalysisService
    @ObservationIgnored private let persist: @MainActor (AudioProject) -> Void
    @ObservationIgnored private var analysisTasks: [UUID: Task<Void, Never>] = [:]
    /// What the header probe found for each track, kept so an undo to a project from before the
    /// probe returned can put it back.
    @ObservationIgnored private var probes: [UUID: ItemCost] = [:]

    init(
        project: AudioProject = AudioProject(),
        service: AudioAnalysisService = .shared,
        persist: @escaping @MainActor (AudioProject) -> Void
    ) {
        self.project = project
        self.service = service
        self.persist = persist
        for track in project.tracks { startAnalysis(of: track) }
    }

    // MARK: - Reading

    func transition(after trackID: UUID) -> TrackTransitionSpec {
        if let live = liveTransition, live.trackID == trackID { return live.spec }
        return project.track(trackID)?.transitionToNext ?? project.defaultTransition
    }

    func readyAnalysis(_ trackID: UUID) -> TrackAnalysis? {
        if case .ready(let value)? = analysis[trackID] { return value }
        return nil
    }

    // MARK: - Preview (per frame, cheap — publishes live CrossfadeRenderParams to audio mailbox)

    func isTransitionSuppressedByDiscBreak(after trackID: UUID) -> Bool {
        let discs = project.discPlan().discs
        for disc in discs {
            if disc.tracks.last?.id == trackID {
                return disc.number < discs.count
            }
        }
        return false
    }

    func preview(_ spec: TrackTransitionSpec, after trackID: UUID) {
        liveTransition = LiveTransition(trackID: trackID, spec: spec)
        MontageAudioAuditioner.shared.updateLiveSpec(
            spec,
            forTrackID: trackID,
            suppressedAtDiscBoundary: isTransitionSuppressedByDiscBreak(after: trackID)
        )
    }

    // MARK: - Commit (once per gesture or discrete edit)

    func commitTransition(_ spec: TrackTransitionSpec, after trackID: UUID, actionName: String = "Edit Transition") {
        edit(actionName) { $0.update(trackID) { $0.transitionToNext = spec } }
        MontageAudioAuditioner.shared.updateLiveSpec(
            spec,
            forTrackID: trackID,
            suppressedAtDiscBoundary: isTransitionSuppressedByDiscBreak(after: trackID)
        )
    }

    func edit(_ actionName: String, _ change: (inout AudioProject) -> Void) {
        liveTransition = nil
        let before = project
        change(&project)
        // A loudness match belongs to a pair of tracks; a new neighbor needs a new measurement.
        project.clearLoudnessMatches(whereNextTrackChangedSince: before)
        guard project != before else { return }
        registerUndo(restoring: before, actionName: actionName)
        persist(project)
    }

    func setTitle(_ text: String, for trackID: UUID) {
        let sanitized = AudioProject.sanitizeCDTextField(text)
        edit("Edit CD-TEXT Title") {
            $0.update(trackID) {
                $0.title = sanitized
                $0.userEdited.insert(.title)
            }
        }
    }

    func setPerformer(_ text: String, for trackID: UUID) {
        let sanitized = AudioProject.sanitizeCDTextField(text)
        edit("Edit CD-TEXT Artist") {
            $0.update(trackID) {
                $0.performer = sanitized
                $0.userEdited.insert(.performer)
            }
        }
    }

    @discardableResult
    func setISRC(_ text: String, for trackID: UUID) -> Bool {
        var accepted = false
        edit("Edit ISRC") {
            $0.update(trackID) {
                accepted = $0.setISRC(text)
                if accepted { $0.userEdited.insert(.isrc) }
            }
        }
        return accepted
    }

    /// Whether every track in `ids` can move one place by `delta` (-1 up, +1 down): none is
    /// already first (or last).
    func canMove(_ ids: Set<UUID>, by delta: Int) -> Bool {
        let indices = project.tracks.indices.filter { ids.contains(project.tracks[$0].id) }
        guard let first = indices.first, let last = indices.last else { return false }
        return delta < 0 ? first > 0 : last < project.tracks.count - 1
    }

    /// Moves the tracks in `ids` one place up (-1) or down (+1) together, keeping their order,
    /// as one undo step. Nothing moves when one of them is already at that end.
    func move(_ ids: Set<UUID>, by delta: Int) {
        guard delta != 0, canMove(ids, by: delta) else { return }
        let step = delta < 0 ? -1 : 1
        // Moving up, the topmost goes first; moving down, the bottom one, so none jumps another.
        let ordered = project.tracks.map(\.id).filter { ids.contains($0) }
        edit("Reorder Tracks") { project in
            for id in step < 0 ? ordered : ordered.reversed() { project.move(id, by: step) }
        }
    }

    func moveTrack(from sourceIndex: Int, to destinationIndex: Int) {
        edit("Reorder Tracks") { $0.moveTrack(from: sourceIndex, to: destinationIndex) }
    }

    func remove(_ trackID: UUID) {
        analysisTasks.removeValue(forKey: trackID)?.cancel()
        analysis.removeValue(forKey: trackID)
        edit("Remove Track") { $0.remove(trackID) }
    }

    func removeTracks(_ ids: Set<UUID>) {
        for id in ids {
            analysisTasks.removeValue(forKey: id)?.cancel()
            analysis.removeValue(forKey: id)
        }
        edit("Remove Selected Tracks") { $0.removeTracks(ids) }
    }

    func applyBatchTransition(to ids: Set<UUID>, actionName: String, transform: @escaping (TrackTransitionSpec) -> TrackTransitionSpec) {
        edit(actionName) { $0.applyBatchTransition(ids, transform: transform) }
    }

    func applyBatchPerformer(_ performer: String, to ids: Set<UUID>) {
        edit("Set Selected Track Artist") { $0.applyBatchPerformer(performer, to: ids) }
    }

    @discardableResult
    func assignSequentialISRCs(baseISRC: String, to ids: Set<UUID>) -> Int {
        var count = 0
        edit("Assign Sequential ISRCs") { count = $0.assignSequentialISRCs(baseISRC: baseISRC, to: ids) }
        return count
    }

    func add(_ urls: [URL]) {
        var added: [AudioTrack] = []
        edit("Add Tracks") { added = $0.append(urls) }
        guard !added.isEmpty else { return }
        let sources = added.map { (id: $0.id, url: $0.source) }
        Task { @MainActor [weak self] in
            let probed = await AudioLengthProbe.lengths(of: sources)
            guard let self else { return }
            self.applyProbe(probed)
            for track in added {
                if let latest = self.project.track(track.id), self.analysis[track.id] == nil {
                    self.startAnalysis(of: latest)
                }
            }
        }
    }

    private func applyProbe(_ results: [UUID: Result<ItemCost, any Error>]) {
        for (id, result) in results {
            switch result {
            case .success(let cost):
                probes[id] = cost
                project.update(id) {
                    $0.probedFrameCount = cost.units
                    if cost.isExact && $0.frameCount == nil {
                        $0.frameCount = cost.units
                    }
                }
            case .failure(let error):
                analysis[id] = .failed(error.localizedDescription)
            }
        }
        persist(project)
    }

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

    func restore(_ restored: AudioProject) {
        analysisTasks.values.forEach { $0.cancel() }
        analysisTasks.removeAll()
        analysis.removeAll()
        probes.removeAll()
        project = restored
        for track in project.tracks { startAnalysis(of: track) }
    }

    func clearAll() {
        analysisTasks.values.forEach { $0.cancel() }
        analysisTasks.removeAll()
        analysis.removeAll()
        probes.removeAll()
        project = AudioProject()
    }

    // MARK: - Undo

    private func registerUndo(restoring snapshot: AudioProject, actionName: String) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { controller in
            let current = controller.project
            controller.project = snapshot
            // The snapshot may be from before a probe or an analysis finished; those aren't
            // edits, so undo keeps what they measured.
            controller.reapplyMeasurements()
            controller.liveTransition = nil
            controller.registerUndo(restoring: current, actionName: actionName)
            controller.persist(controller.project)
        }
        undoManager.setActionName(actionName)
    }

    /// Puts back what the header probe and the analysis found (lengths, and the scanned tags,
    /// never over what the user typed) on every track they have finished for.
    private func reapplyMeasurements() {
        for track in project.tracks {
            if let cost = probes[track.id] {
                project.update(track.id) {
                    $0.probedFrameCount = cost.units
                    if cost.isExact && $0.frameCount == nil { $0.frameCount = cost.units }
                }
            }
            if let result = readyAnalysis(track.id) {
                project.update(track.id) { AudioProjectController.apply(result, to: &$0) }
            }
        }
    }

    /// An analysis's length and scanned tags on `track`; tags the user typed are kept.
    nonisolated private static func apply(_ result: TrackAnalysis, to track: inout AudioTrack) {
        track.frameCount = result.redBookFrames
        track.applyScanned(
            title: result.title.map { AudioProject.sanitizeCDTextField($0) },
            performer: result.performer.map { AudioProject.sanitizeCDTextField($0) },
            isrc: result.isrc
        )
    }

    // MARK: - Analysis (off the main actor)

    func startAnalysis(of track: AudioTrack) {
        analysis[track.id] = .pending
        analysisTasks[track.id] = Task { [weak self, service, id = track.id, url = track.source] in
            do {
                let result = try await service.analysis(for: url)
                guard !Task.isCancelled, let self else { return }
                self.analysis[id] = .ready(result)
                self.project.update(id) { AudioProjectController.apply(result, to: &$0) }
                self.fillAlbumFieldsIfEmpty(
                    album: result.album.map { AudioProject.sanitizeCDTextField($0) },
                    performer: result.performer.map { AudioProject.sanitizeCDTextField($0) }
                )
                self.persist(self.project)
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.analysis[id] = .failed(error.localizedDescription)
            }
        }
    }

    private func fillAlbumFieldsIfEmpty(album: String?, performer: String?) {
        if project.albumTitle.isEmpty, let album, !album.isEmpty { project.albumTitle = album }
        if project.albumPerformer.isEmpty, let performer, !performer.isEmpty { project.albumPerformer = performer }
    }
}
