import AVFoundation
import AudioKit
import Observation
import SwiftUI
import os

// MARK: - Crossfade Auditioner

@Observable
@MainActor
final class MontageAudioAuditioner {
    static let shared = MontageAudioAuditioner()
    var isPlaying: Bool = false
    var playheadProgress: Double = 0.0
    var activeTrackID: UUID? = nil
    var leadLagSeconds: Double = 3.0 // ±3s, ±5s, ±10s pre/post-roll

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var sourceNode: AVAudioSourceNode?
    @ObservationIgnored private var mailbox: CrossfadeParameterMailbox?
    @ObservationIgnored private var displayTimer: Timer?
    /// Reads the two tracks' edges off the main actor before playback starts.
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var activeSampleRate: Double = 44_100.0
    @ObservationIgnored private var activePreRollSampleFrames: Int = 0
    @ObservationIgnored private var activePostRollSampleFrames: Int = 0
    @ObservationIgnored private var latestZoneSampleFrames: Int = 0

    func stop() {
        loadTask?.cancel()
        loadTask = nil
        displayTimer?.invalidate()
        displayTimer = nil
        engine.stop()
        if let sourceNode {
            engine.detach(sourceNode)
        }
        sourceNode = nil
        mailbox = nil
        isPlaying = false
        activeTrackID = nil
        playheadProgress = 0.0
    }

    /// Called at 60/120 Hz from AudioProjectController.preview / commitTransition while the user drags handles.
    /// Publishes scalar-only CrossfadeRenderParams into the lock-free mailbox without interrupting playback.
    func updateLiveSpec(
        _ spec: TrackTransitionSpec,
        forTrackID trackID: UUID,
        suppressedAtDiscBoundary: Bool = false
    ) {
        guard isPlaying, activeTrackID == trackID, let mailbox else { return }
        let params = CrossfadeRenderParams(
            spec: spec,
            sampleRate: activeSampleRate,
            suppressedAtDiscBoundary: suppressedAtDiscBoundary
        )
        latestZoneSampleFrames = params.overlapSampleFrames > 0 ? params.overlapSampleFrames : params.pregapSampleFrames
        mailbox.publish(params)
    }

    func startTransitionAudition(
        trackID: UUID? = nil,
        outgoingURL: URL?,
        incomingURL: URL?,
        spec: TrackTransitionSpec,
        suppressedAtDiscBoundary: Bool = false
    ) {
        if isPlaying || loadTask != nil {
            stop()
            return
        }
        let preRollSec = max(1.0, min(15.0, leadLagSeconds))
        let postRollSec = max(1.0, min(15.0, leadLagSeconds))
        let maxOverlapWindowSec = 30.0
        let sampleRate = 44_100.0

        // Up to 45 seconds of each track is decoded (about 16 MB of samples): off the main actor,
        // so the window doesn't stall while it's read. Core Audio converts each window to 44.1 kHz,
        // so a 48 kHz file plays at its own pitch.
        loadTask = Task { [weak self] in
            let (outgoingPCM, incomingPCM) = await Task.detached(priority: .userInitiated) {
                let outgoing = outgoingURL.flatMap {
                    try? StereoPCM.window(of: $0, seconds: preRollSec + maxOverlapWindowSec, fromEnd: true)
                } ?? StereoPCM(left: [], right: [])
                let incoming = incomingURL.flatMap {
                    try? StereoPCM.window(of: $0, seconds: maxOverlapWindowSec + postRollSec, fromEnd: false)
                } ?? StereoPCM(left: [], right: [])
                return (outgoing, incoming)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.loadTask = nil
            self.beginPlayback(trackID: trackID, outgoingPCM: outgoingPCM, incomingPCM: incomingPCM, spec: spec,
                               suppressedAtDiscBoundary: suppressedAtDiscBoundary, sampleRate: sampleRate,
                               preRollSec: preRollSec, postRollSec: postRollSec)
        }
    }

    private func beginPlayback(
        trackID: UUID?,
        outgoingPCM: StereoPCM,
        incomingPCM: StereoPCM,
        spec: TrackTransitionSpec,
        suppressedAtDiscBoundary: Bool,
        sampleRate: Double,
        preRollSec: Double,
        postRollSec: Double
    ) {
        guard outgoingPCM.sampleFrameCount > 0 || incomingPCM.sampleFrameCount > 0 else { return }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { return }

        let params = CrossfadeRenderParams(
            spec: spec,
            sampleRate: sampleRate,
            suppressedAtDiscBoundary: suppressedAtDiscBoundary
        )
        let preRollSampleFrames = Int((preRollSec * sampleRate).rounded())
        let postRollSampleFrames = Int((postRollSec * sampleRate).rounded())
        let box = CrossfadeParameterMailbox(params)

        let node = Self.makeSourceNode(
            format: format,
            mailbox: box,
            initialParams: params,
            preRollSampleFrames: preRollSampleFrames,
            outgoing: outgoingPCM,
            incoming: incomingPCM
        )

        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        do {
            try engine.start()
        } catch {
            engine.detach(node)
            return
        }

        self.sourceNode = node
        self.mailbox = box
        self.activeSampleRate = sampleRate
        self.activePreRollSampleFrames = preRollSampleFrames
        self.activePostRollSampleFrames = postRollSampleFrames
        self.latestZoneSampleFrames = params.overlapSampleFrames > 0 ? params.overlapSampleFrames : params.pregapSampleFrames
        self.activeTrackID = trackID
        self.playheadProgress = 0.0
        self.isPlaying = true

        // The timer fires on the main run loop, so the tick runs in place instead of making a
        // Task 60 times a second; the tolerance lets macOS coalesce its wakeups with the display's.
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.advancePlayhead() }
        }
        timer.tolerance = 1.0 / 240.0
        displayTimer = timer
    }

    private func advancePlayhead() {
        guard isPlaying, let box = mailbox else { return }
        let currentFrame = box.playheadFrame
        let totalFrames = max(1, activePreRollSampleFrames + latestZoneSampleFrames + activePostRollSampleFrames)
        if currentFrame >= totalFrames {
            stop()
            return
        }
        let progress = min(1.0, max(0.0, Double(currentFrame) / Double(totalFrames)))
        // Only a visible step invalidates the views reading the playhead.
        if abs(progress - playheadProgress) >= 0.001 { playheadProgress = progress }
    }

    // MARK: - Render Block

    /// Declared `nonisolated static` so Swift 6 never infers `@MainActor` isolation on the CoreAudio render callback.
    private nonisolated static func makeSourceNode(
        format: AVAudioFormat,
        mailbox: CrossfadeParameterMailbox,
        initialParams: CrossfadeRenderParams,
        preRollSampleFrames: Int,
        outgoing: StereoPCM,
        incoming: StereoPCM
    ) -> AVAudioSourceNode {
        let cursorLock = OSAllocatedUnfairLock(initialState: CrossfadeRenderCursor(params: initialParams))
        return AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard buffers.count >= 2,
                  let leftPtr = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let rightPtr = buffers[1].mData?.assumingMemoryBound(to: Float.self) else {
                return noErr
            }
            var cursor = cursorLock.withLock { $0 }
            if let fresh = mailbox.exchange(lastSeen: cursor.generation, playheadFrame: cursor.frame) {
                cursor.params = fresh.params
                cursor.generation = fresh.generation
            }
            let count = Int(frameCount)
            CrossfadeRenderer.render(
                left: UnsafeMutableBufferPointer(start: leftPtr, count: count),
                right: UnsafeMutableBufferPointer(start: rightPtr, count: count),
                frameCount: count,
                cursor: &cursor,
                preRollSampleFrames: preRollSampleFrames,
                outgoing: outgoing,
                incoming: incoming
            )
            let updatedCursor = cursor
            cursorLock.withLock { $0 = updatedCursor }
            return noErr
        }
    }
}
