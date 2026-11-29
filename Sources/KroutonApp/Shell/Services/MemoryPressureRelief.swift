import Dispatch
import Foundation
import LabelKit

// MARK: - Memory Pressure

/// The one app-wide listener for macOS's memory-pressure notices. On a warning or critical
/// notice it empties what Krouton can rebuild on demand (file previews, prepared sound cues, label background renders,
/// a waiting on-device model session; a photo being read holds its picture only inside its task), so
/// memory goes back to the system instead of being paged out. Started by `KroutonApp.init`.
@MainActor
final class MemoryPressureRelief {
    static let shared = MemoryPressureRelief()

    private var source: (any DispatchSourceMemoryPressure)?

    /// Starts listening; calling it again does nothing.
    func start() {
        guard source == nil else { return }
        let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        pressure.setEventHandler {
            MainActor.assumeIsolated { MemoryPressureRelief.shared.relieve() }
        }
        pressure.activate()
        source = pressure
    }

    /// Empties every cache that refills itself.
    func relieve() {
        ThumbnailCache.shared.removeAll()
        SoundCuePlayer.shared.purgeCachedBuffers()
        LabelGeometry.purgeRenderCaches()
        LabelSuggester.slot.releaseSession()
        TrackTitleTidier.slot.releaseSession()
        CasePhotoReader.slot.releaseSession()
    }
}
