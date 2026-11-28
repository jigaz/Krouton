import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - The On-Device Model, Loaded Only While a Window Needs It

/// Holds Apple's on-device language model (Foundation Models, macOS 26 and later) for one
/// feature, so the model is in memory only while that feature's window is open and a suggestion
/// is likely, and is let go as soon as it isn't needed.
///
/// - `open(prewarm:)` when the window appears: starts listening for memory pressure and, when a
///   suggestion is likely, makes the session and calls `prewarm()`, so the first answer doesn't
///   wait for the model to load.
/// - `takeSession()` for each request: hands out the prewarmed session, or a new one. The
///   requests are independent (one disc's names, then another's), so each gets an empty
///   transcript: an earlier answer can't leak into a later one, and the small context window
///   isn't spent on history (Apple's TN3193).
/// - `close()` when the window goes away, and `releaseSession()` on a memory-pressure warning:
///   the waiting session is dropped so the system can unload the model.
///
/// Nothing here runs unless a person opened the window or pressed the button.
@MainActor
final class IntelligenceSessionSlot {
    let instructions: String
    /// The waiting `LanguageModelSession`. `AnyObject`, because a stored property can't have a
    /// type from a newer macOS than the target's.
    private var waiting: AnyObject?
    private var pressureSource: (any DispatchSourceMemoryPressure)?
    private(set) var isOpen = false

    init(instructions: String) {
        self.instructions = instructions
    }

    /// True when Apple Intelligence can answer right now: macOS 26 or later, Apple silicon, the
    /// model downloaded and Apple Intelligence turned on.
    static var isModelAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    // MARK: - Window Lifetime

    /// The feature's window appeared. `prewarm` is the caller's guess that a request will follow
    /// within seconds (Apple asks for at least one second of warning).
    func open(prewarm: Bool) {
        isOpen = true
        watchMemoryPressure()
        if prewarm { self.prewarm() }
    }

    /// The feature's window went away: nothing is kept.
    func close() {
        isOpen = false
        releaseSession()
        pressureSource?.cancel()
        pressureSource = nil
    }

    /// Drops the waiting session. A request already running keeps its own session to the end.
    func releaseSession() {
        waiting = nil
    }

    /// Makes the session and asks the system to load the model, if the window is open, nothing is
    /// waiting already and the model can answer.
    func prewarm() {
        guard isOpen, waiting == nil, Self.isModelAvailable else { return }
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            let session = LanguageModelSession(instructions: instructions)
            session.prewarm()
            waiting = session
        }
        #endif
    }

    #if canImport(FoundationModels)
    /// The session for one request: the prewarmed one when it's free, otherwise a new one.
    @available(macOS 26, *)
    func takeSession() -> LanguageModelSession {
        defer { waiting = nil }
        if let session = waiting as? LanguageModelSession, !session.isResponding {
            return session
        }
        return LanguageModelSession(instructions: instructions)
    }
    #endif

    // MARK: - Memory Pressure

    private func watchMemoryPressure() {
        guard pressureSource == nil else { return }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.releaseSession() }
        }
        source.activate()
        pressureSource = source
    }
}
