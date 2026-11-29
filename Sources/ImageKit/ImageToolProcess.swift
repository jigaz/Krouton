import Foundation
import os

// MARK: - Stopping an Image Tool

/// Lets another task stop a running image tool (`hdiutil`, or anything else run through
/// `ImageToolProcess`). Safe to cancel before, during or after the run. Cancelling sends the
/// tool SIGTERM, then SIGKILL if it is still running `killGrace` seconds later.
public final class ImageBuildCancellation: Sendable {
    private struct State {
        var process: Process?
        var cancelled = false
    }
    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    /// Seconds between SIGTERM and SIGKILL.
    public let killGrace: TimeInterval
    /// The signal sent first: SIGTERM. Tests pass 0 (no signal) to see SIGKILL do the job.
    let firstSignal: Int32

    /// A token that isn't cancelled.
    public convenience init(killGrace: TimeInterval = 3) {
        self.init(killGrace: killGrace, firstSignal: SIGTERM)
    }

    init(killGrace: TimeInterval, firstSignal: Int32) {
        self.killGrace = max(0, killGrace)
        self.firstSignal = firstSignal
    }

    /// True once `cancel()` was called.
    public var isCancelled: Bool {
        state.withLockUnchecked { $0.cancelled }
    }

    /// Stops the running tool, or the next one to start.
    public func cancel() {
        let proc: Process? = state.withLockUnchecked { st in
            st.cancelled = true
            return st.process
        }
        if let proc { stop(proc) }
    }

    /// The process ID of the tool running now, or nil when none is.
    var runningProcessIdentifier: Int32? {
        state.withLockUnchecked { st in
            guard let running = st.process, running.isRunning else { return nil }
            return running.processIdentifier
        }
    }

    /// Called once the process is running. Returns false if cancellation already happened.
    fileprivate func attach(_ running: Process) -> Bool {
        state.withLockUnchecked { st in
            st.process = running
            return !st.cancelled
        }
    }

    /// Called once the process has exited.
    fileprivate func detach() {
        state.withLockUnchecked { $0.process = nil }
    }

    /// SIGTERM now, and SIGKILL after the grace period if the same process is still running.
    private func stop(_ proc: Process) {
        guard proc.isRunning else { return }
        let pid = proc.processIdentifier
        kill(pid, firstSignal)
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + killGrace) { [self] in
            if runningProcessIdentifier == pid { kill(pid, SIGKILL) }
        }
    }
}

// MARK: - Running an Image Tool

/// Runs a command-line image tool as a `Process` with an explicit executable and argument array
/// (no shell), so that an `ImageBuildCancellation` can stop it part-way.
public enum ImageToolProcess {
    /// Runs the tool and blocks until it exits. Standard input and output are discarded; standard
    /// error goes to `standardError` when given. Call it off the main actor.
    /// - Returns: the tool's exit status.
    /// - Throws: `CancellationError` when `cancellation` was cancelled before or while the tool
    ///   ran (the caller removes what the tool left behind), or what `Process.run` throws.
    /// The tool runs at `qualityOfService`: `.userInitiated` by default, since someone is waiting
    /// for the image; it is set on the process so the tool doesn't fall to the default class.
    public static func run(
        executableURL: URL,
        arguments: [String],
        standardError: FileHandle? = nil,
        qualityOfService: QualityOfService = .userInitiated,
        cancellation: ImageBuildCancellation
    ) throws -> Int32 {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments
        process.qualityOfService = qualityOfService
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = standardError ?? FileHandle.nullDevice

        guard !cancellation.isCancelled else { throw CancellationError() }
        try process.run()
        if !cancellation.attach(process) { cancellation.cancel() }
        process.waitUntilExit()
        cancellation.detach()
        if cancellation.isCancelled { throw CancellationError() }
        return process.terminationStatus
    }

    /// `run` on a background thread. Cancelling `cancellation`, or the calling task, stops the tool.
    public static func runInBackground(
        executableURL: URL,
        arguments: [String],
        cancellation: ImageBuildCancellation = ImageBuildCancellation()
    ) async throws -> Int32 {
        let worker = Task.detached(priority: .userInitiated) {
            try run(executableURL: executableURL, arguments: arguments, cancellation: cancellation)
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            cancellation.cancel()
        }
    }

    /// What a tool printed, and how it exited.
    public struct CapturedRun: Sendable, Equatable {
        /// The exit status.
        public let status: Int32
        /// Standard output; empty unless it was asked for.
        public let standardOutput: Data
        /// Standard error.
        public let standardError: Data

        /// Standard error as trimmed text.
        public var errorText: String {
            String(decoding: standardError, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// Runs the tool and blocks until it exits, collecting standard error (and standard output
    /// when `captureStandardOutput`). Each pipe is drained on its own thread while the tool runs,
    /// so a tool that prints more than a pipe holds (64 KB) never stalls waiting for us to read.
    /// Call it off the main actor.
    /// - Throws: `CancellationError` when `cancellation` was cancelled before or while the tool
    ///   ran (SIGTERM, then SIGKILL, as `run`), or what `Process.run` throws.
    public static func runCapturing(
        executableURL: URL,
        arguments: [String],
        captureStandardOutput: Bool = false,
        qualityOfService: QualityOfService = .userInitiated,
        cancellation: ImageBuildCancellation? = nil
    ) throws -> CapturedRun {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments
        process.qualityOfService = qualityOfService
        process.standardInput = FileHandle.nullDevice
        let errorPipe = Pipe()
        let outputPipe = captureStandardOutput ? Pipe() : nil
        process.standardError = errorPipe
        if let outputPipe {
            process.standardOutput = outputPipe
        } else {
            process.standardOutput = FileHandle.nullDevice
        }
        if cancellation?.isCancelled == true { throw CancellationError() }
        try process.run()
        if let cancellation, !cancellation.attach(process) { cancellation.cancel() }
        let errorDrain = PipeDrain(errorPipe.fileHandleForReading)
        let outputDrain = outputPipe.map { PipeDrain($0.fileHandleForReading) }
        process.waitUntilExit()
        cancellation?.detach()
        let captured = CapturedRun(status: process.terminationStatus,
                                   standardOutput: outputDrain?.collected() ?? Data(),
                                   standardError: errorDrain.collected())
        if cancellation?.isCancelled == true { throw CancellationError() }
        return captured
    }
}

// MARK: - Draining a Pipe

/// Reads one pipe to its end on a background thread from the moment it is made. Holds the
/// handle, so the descriptor stays open until `collected()` returns.
final class PipeDrain {
    private let handle: FileHandle
    private let done = DispatchSemaphore(value: 0)
    private let data = OSAllocatedUnfairLock(initialState: Data())

    init(_ handle: FileHandle) {
        self.handle = handle
        let fd = handle.fileDescriptor
        DispatchQueue.global(qos: .utility).async { [data, done] in
            var bytes = Data()
            var chunk = [UInt8](repeating: 0, count: 16 << 10)
            while true {
                let n = chunk.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
                if n > 0 {
                    bytes.append(contentsOf: chunk[0..<n])
                } else if n == 0 || errno != EINTR {
                    break
                }
            }
            let result = bytes
            data.withLock { $0 = result }
            done.signal()
        }
    }

    /// Waits for the end of the pipe and returns everything read.
    func collected() -> Data {
        done.wait()
        return withExtendedLifetime(handle) { data.withLock { $0 } }
    }
}
