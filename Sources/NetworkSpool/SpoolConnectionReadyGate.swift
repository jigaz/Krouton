import Foundation
import os

// MARK: - Connection Ready Gate

/// Races a connection reaching `.ready` against a connect timeout, cancels the transport only when
/// the timeout or `.waiting` wins, and forwards failures that arrive after `.ready`.
final class SpoolConnectionReadyGate: Sendable {
    /// Transport state transitions the gate reacts to.
    enum StateChange: Sendable, Equatable {
        case ready
        case waiting(String)
        case failed(String)
        case canceled
    }

    private struct State: Sendable {
        var settled = false
        var becameReady = false
        var closedByCaller = false
        var deliveredPostReadyFailure = false
        var continuation: CheckedContinuation<Void, Error>?
        var preWaitResult: Result<Void, Error>?
        var timeoutTask: Task<Void, Never>?
        var postReadyFailureHandler: (@Sendable (SpoolServerConnection.Failure) -> Void)?
        var bufferedPostReadyFailure: SpoolServerConnection.Failure?
    }

    private let timeout: TimeInterval
    private let cancelConnection: @Sendable () -> Void
    private let state = OSAllocatedUnfairLock(initialState: State())

    init(timeout: TimeInterval = 15, cancelConnection: @escaping @Sendable () -> Void) {
        self.timeout = max(0, timeout)
        self.cancelConnection = cancelConnection
    }

    deinit {
        let task = state.withLock { current -> Task<Void, Never>? in
            defer { current.timeoutTask = nil }
            return current.timeoutTask
        }
        task?.cancel()
    }

    /// Starts the transport and waits until it reaches `.ready` or fails/times out.
    func waitUntilReady(startConnection: @escaping @Sendable () -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let immediate: Result<Void, Error>? = state.withLock { current in
                if let preWaitResult = current.preWaitResult {
                    current.preWaitResult = nil
                    return preWaitResult
                }
                current.continuation = continuation
                current.timeoutTask = Task { [weak self] in
                    do {
                        try await Task.sleep(for: .seconds(self?.timeout ?? 0))
                    } catch {
                        return
                    }
                    self?.handleTimeout()
                }
                return nil
            }
            if let immediate {
                continuation.resume(with: immediate)
                return
            }
            startConnection()
        }
    }

    /// Processes one transport state update.
    func handleStateChange(_ change: StateChange) {
        switch change {
        case .ready:
            settleBeforeReady(with: .success(()), becameReady: true, shouldCancelTransport: false)
        case .waiting(let reason):
            // TLS rejections and unreachable hosts land here; do not wait for a retry.
            settleBeforeReady(
                with: .failure(SpoolServerConnection.Failure.unreachable(reason)),
                becameReady: false,
                shouldCancelTransport: true
            )
        case .failed(let reason):
            let failure = SpoolServerConnection.Failure.unreachable(reason)
            if !settleBeforeReady(with: .failure(failure), becameReady: false, shouldCancelTransport: false) {
                reportPostReadyFailure(failure)
            }
        case .canceled:
            let failure = SpoolServerConnection.Failure.closed
            if !settleBeforeReady(with: .failure(failure), becameReady: false, shouldCancelTransport: false) {
                reportPostReadyFailure(failure)
            }
        }
    }

    /// Installs the callback that receives failures occurring after `.ready`. Any failure that
    /// already arrived between `.ready` and this call is delivered immediately.
    func setPostReadyFailureHandler(_ handler: @escaping @Sendable (SpoolServerConnection.Failure) -> Void) {
        let buffered: SpoolServerConnection.Failure? = state.withLock { current in
            guard !current.closedByCaller else { return nil }
            current.postReadyFailureHandler = handler
            let pending = current.bufferedPostReadyFailure
            current.bufferedPostReadyFailure = nil
            return pending
        }
        if let buffered {
            handler(buffered)
        }
    }

    /// Suppresses post-ready failure reporting when the caller explicitly closes the connection.
    func markClosedByCaller() {
        let task = state.withLock { current -> Task<Void, Never>? in
            current.closedByCaller = true
            current.postReadyFailureHandler = nil
            current.bufferedPostReadyFailure = nil
            let existing = current.timeoutTask
            current.timeoutTask = nil
            return existing
        }
        task?.cancel()
    }

    func handleTimeout() {
        settleBeforeReady(
            with: .failure(SpoolServerConnection.Failure.unreachable("Timed out")),
            becameReady: false,
            shouldCancelTransport: true
        )
    }

    @discardableResult
    private func settleBeforeReady(
        with result: Result<Void, Error>,
        becameReady: Bool,
        shouldCancelTransport: Bool
    ) -> Bool {
        let action: (won: Bool, continuation: CheckedContinuation<Void, Error>?, timeoutTask: Task<Void, Never>?) =
            state.withLock { current in
                guard !current.settled else { return (false, nil, nil) }
                current.settled = true
                current.becameReady = becameReady
                let task = current.timeoutTask
                current.timeoutTask = nil
                let continuation = current.continuation
                current.continuation = nil
                if continuation == nil {
                    current.preWaitResult = result
                }
                return (true, continuation, task)
            }
        guard action.won else { return false }
        action.timeoutTask?.cancel()
        if shouldCancelTransport {
            cancelConnection()
        }
        action.continuation?.resume(with: result)
        return true
    }

    private func reportPostReadyFailure(_ failure: SpoolServerConnection.Failure) {
        let handler: (@Sendable (SpoolServerConnection.Failure) -> Void)? = state.withLock { current in
            guard current.becameReady, !current.closedByCaller, !current.deliveredPostReadyFailure else {
                return nil
            }
            current.deliveredPostReadyFailure = true
            if let installed = current.postReadyFailureHandler {
                return installed
            }
            current.bufferedPostReadyFailure = failure
            return nil
        }
        handler?(failure)
    }
}
