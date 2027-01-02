import Foundation
import Network
import os
import Security
import XCTest
@testable import NetworkSpool

final class SpoolConnectionTimeoutTests: XCTestCase {
    // MARK: - SpoolConnectionReadyGate Unit Tests

    func testReadyBeforeTimeoutNeverCancelsTransport() async throws {
        let cancelCount = OSAllocatedUnfairLock(initialState: 0)
        let gate = SpoolConnectionReadyGate(timeout: 0.05) {
            cancelCount.withLock { $0 += 1 }
        }

        try await gate.waitUntilReady {
            gate.handleStateChange(.ready)
        }

        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(cancelCount.withLock { $0 }, 0)
    }

    func testTimeoutCancelsTransportWhenNeverReady() async {
        let cancelCount = OSAllocatedUnfairLock(initialState: 0)
        let gate = SpoolConnectionReadyGate(timeout: 0.05) {
            cancelCount.withLock { $0 += 1 }
        }

        do {
            try await gate.waitUntilReady {}
            XCTFail("Expected connect timeout")
        } catch let failure as SpoolServerConnection.Failure {
            XCTAssertEqual(failure, .unreachable("Timed out"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        XCTAssertEqual(cancelCount.withLock { $0 }, 1)
    }

    func testWaitingBeforeReadyCancelsTransportImmediately() async {
        let cancelCount = OSAllocatedUnfairLock(initialState: 0)
        let gate = SpoolConnectionReadyGate(timeout: 10) {
            cancelCount.withLock { $0 += 1 }
        }

        do {
            try await gate.waitUntilReady {
                gate.handleStateChange(.waiting("No route to host"))
            }
            XCTFail("Expected unreachable failure")
        } catch let failure as SpoolServerConnection.Failure {
            XCTAssertEqual(failure, .unreachable("No route to host"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        XCTAssertEqual(cancelCount.withLock { $0 }, 1)
    }

    func testPostReadyFailureIsForwardedAfterReady() async throws {
        let gate = SpoolConnectionReadyGate(timeout: 5) {}
        try await gate.waitUntilReady {
            gate.handleStateChange(.ready)
        }

        let received = OSAllocatedUnfairLock<[SpoolServerConnection.Failure]>(initialState: [])
        gate.setPostReadyFailureHandler { failure in
            received.withLock { $0.append(failure) }
        }

        gate.handleStateChange(.failed("Connection reset by peer"))
        gate.handleStateChange(.canceled)

        XCTAssertEqual(received.withLock { $0 }, [.unreachable("Connection reset by peer")])
    }

    func testPostReadyFailureBeforeHandlerAttachedIsBufferedAndDelivered() async throws {
        let gate = SpoolConnectionReadyGate(timeout: 5) {}
        try await gate.waitUntilReady {
            gate.handleStateChange(.ready)
        }

        gate.handleStateChange(.failed("Socket dropped"))

        let received = OSAllocatedUnfairLock<[SpoolServerConnection.Failure]>(initialState: [])
        gate.setPostReadyFailureHandler { failure in
            received.withLock { $0.append(failure) }
        }

        XCTAssertEqual(received.withLock { $0 }, [.unreachable("Socket dropped")])
    }

    func testCallerCloseSuppressesPostReadyCanceledFailure() async throws {
        let gate = SpoolConnectionReadyGate(timeout: 5) {}
        try await gate.waitUntilReady {
            gate.handleStateChange(.ready)
        }

        let received = OSAllocatedUnfairLock<[SpoolServerConnection.Failure]>(initialState: [])
        gate.setPostReadyFailureHandler { failure in
            received.withLock { $0.append(failure) }
        }

        gate.markClosedByCaller()
        gate.handleStateChange(.canceled)

        XCTAssertTrue(received.withLock { $0 }.isEmpty)
    }

    func testTimeoutFiringJustAfterReadyDoesNotCancelOrReportFailure() async throws {
        let cancelCount = OSAllocatedUnfairLock(initialState: 0)
        let gate = SpoolConnectionReadyGate(timeout: 10) {
            cancelCount.withLock { $0 += 1 }
        }
        let received = OSAllocatedUnfairLock<[SpoolServerConnection.Failure]>(initialState: [])

        try await gate.waitUntilReady {
            gate.handleStateChange(.ready)
            // Simulate the timer callback firing on another queue right after `.ready` won.
            gate.handleTimeout()
        }
        gate.setPostReadyFailureHandler { failure in
            received.withLock { $0.append(failure) }
        }

        XCTAssertEqual(cancelCount.withLock { $0 }, 0)
        XCTAssertTrue(received.withLock { $0 }.isEmpty)
    }

    func testReadyArrivingJustAfterTimeoutDoesNotReviveConnection() async {
        let cancelCount = OSAllocatedUnfairLock(initialState: 0)
        let gate = SpoolConnectionReadyGate(timeout: 10) {
            cancelCount.withLock { $0 += 1 }
        }
        let received = OSAllocatedUnfairLock<[SpoolServerConnection.Failure]>(initialState: [])
        gate.setPostReadyFailureHandler { failure in
            received.withLock { $0.append(failure) }
        }

        do {
            try await gate.waitUntilReady {
                // Simulate the timeout winning right before `.ready` arrives.
                gate.handleTimeout()
                gate.handleStateChange(.ready)
                gate.handleStateChange(.failed("Late transport error"))
            }
            XCTFail("Expected connect timeout")
        } catch let failure as SpoolServerConnection.Failure {
            XCTAssertEqual(failure, .unreachable("Timed out"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        XCTAssertEqual(cancelCount.withLock { $0 }, 1)
        XCTAssertTrue(received.withLock { $0 }.isEmpty)
    }

    // MARK: - Live Loopback mTLS Connection Tests

    func testLiveConnectionSurvivesPastConnectTimeout() async throws {
        let serverIdentity = try Self.makeEphemeralIdentity(commonName: "krouton-test-server")
        let clientIdentity = try Self.makeEphemeralIdentity(commonName: "krouton-test-client")

        let serverQueue = DispatchQueue(label: "app.krouton.test.spool.listener")
        let serverParams = try XCTUnwrap(
            SpoolTLS.mutualTLSParameters(
                localIdentity: serverIdentity,
                isPinnedPeerKey: { _ in true },
                verificationQueue: serverQueue
            )
        )
        let listener = try NWListener(using: serverParams, on: .any)
        let accepted = OSAllocatedUnfairLock<[NWConnection]>(initialState: [])
        listener.newConnectionHandler = { conn in
            accepted.withLock { $0.append(conn) }
            conn.start(queue: serverQueue)
            Self.drain(conn)
        }
        let port = try await Self.start(listener, on: serverQueue)
        defer {
            listener.cancel()
            let connections = accepted.withLock { list -> [NWConnection] in
                defer { list.removeAll() }
                return list
            }
            for conn in connections { conn.cancel() }
        }

        let endpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: port)
        let connection = try await SpoolServerConnection.open(
            to: endpoint,
            identity: clientIdentity,
            policy: SpoolEndpointPolicy(),
            connectTimeout: 0.35
        ) { _ in true }

        let streamEnded = Task<Error?, Never> {
            do {
                for try await _ in connection.events {}
                return nil
            } catch {
                return error
            }
        }

        // Wait well past connectTimeout; the connection must remain open.
        try await Task.sleep(for: .milliseconds(800))

        try await connection.send([.ping(1)])
        await connection.close()

        let streamError = await streamEnded.value
        XCTAssertNil(
            streamError,
            "Connection ended unexpectedly before close(): \(String(describing: streamError))"
        )
    }

    func testCallerCloseEndsLiveEventsCleanlyWithoutError() async throws {
        let serverIdentity = try Self.makeEphemeralIdentity(commonName: "krouton-test-server")
        let clientIdentity = try Self.makeEphemeralIdentity(commonName: "krouton-test-client")

        let serverQueue = DispatchQueue(label: "app.krouton.test.spool.close")
        let serverParams = try XCTUnwrap(
            SpoolTLS.mutualTLSParameters(
                localIdentity: serverIdentity,
                isPinnedPeerKey: { _ in true },
                verificationQueue: serverQueue
            )
        )
        let listener = try NWListener(using: serverParams, on: .any)
        let accepted = OSAllocatedUnfairLock<[NWConnection]>(initialState: [])
        listener.newConnectionHandler = { conn in
            accepted.withLock { $0.append(conn) }
            conn.start(queue: serverQueue)
            Self.drain(conn)
        }
        let port = try await Self.start(listener, on: serverQueue)
        defer {
            listener.cancel()
            let connections = accepted.withLock { list -> [NWConnection] in
                defer { list.removeAll() }
                return list
            }
            for conn in connections { conn.cancel() }
        }

        let endpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: port)
        let connection = try await SpoolServerConnection.open(
            to: endpoint,
            identity: clientIdentity,
            policy: SpoolEndpointPolicy(),
            connectTimeout: 5
        ) { _ in true }

        let streamErrorTask = Task<Error?, Never> {
            do {
                for try await _ in connection.events {}
                return nil
            } catch {
                return error
            }
        }

        // Let the receive pump park in `channel.receive`, then close on purpose.
        try await Task.sleep(for: .milliseconds(50))
        await connection.close()

        let streamError = await streamErrorTask.value
        XCTAssertNil(streamError, "Intentional close() must end events cleanly, got: \(String(describing: streamError))")
    }

    func testLiveConnectionTimesOutWhenPeerStallsHandshake() async throws {
        let clientIdentity = try Self.makeEphemeralIdentity(commonName: "krouton-test-client")
        let serverQueue = DispatchQueue(label: "app.krouton.test.spool.stalled")
        let listener = try NWListener(using: .tcp, on: .any)
        let accepted = OSAllocatedUnfairLock<[NWConnection]>(initialState: [])
        listener.newConnectionHandler = { conn in
            accepted.withLock { $0.append(conn) }
            // Accept TCP and stay silent so the TLS handshake never completes.
            conn.start(queue: serverQueue)
        }
        let port = try await Self.start(listener, on: serverQueue)
        defer {
            listener.cancel()
            let connections = accepted.withLock { list -> [NWConnection] in
                defer { list.removeAll() }
                return list
            }
            for conn in connections { conn.cancel() }
        }

        let endpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: port)
        let started = ContinuousClock.now
        do {
            let connection = try await SpoolServerConnection.open(
                to: endpoint,
                identity: clientIdentity,
                policy: SpoolEndpointPolicy(),
                connectTimeout: 0.35
            ) { _ in true }
            await connection.close()
            XCTFail("Expected stalled handshake to time out")
        } catch let failure as SpoolServerConnection.Failure {
            XCTAssertEqual(failure, .unreachable("Timed out"))
            let elapsed = ContinuousClock.now - started
            XCTAssertLessThan(elapsed, .seconds(3))
        }
    }

    // MARK: - Ephemeral TLS Test Helpers

    private static func drain(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { _, _, isComplete, error in
            if !isComplete && error == nil {
                Self.drain(connection)
            }
        }
    }

    private static func start(_ listener: NWListener, on queue: DispatchQueue) async throws -> NWEndpoint.Port {
        try await withCheckedThrowingContinuation { continuation in
            let resumed = OSAllocatedUnfairLock(initialState: false)
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let first = resumed.withLock { done -> Bool in
                        defer { done = true }
                        return !done
                    }
                    guard first else { return }
                    if let port = listener.port {
                        continuation.resume(returning: port)
                    } else {
                        continuation.resume(throwing: SpoolServerConnection.Failure.protocolError("Listener had no port"))
                    }
                case .failed(let error):
                    let first = resumed.withLock { done -> Bool in
                        defer { done = true }
                        return !done
                    }
                    if first { continuation.resume(throwing: error) }
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
    }

    private static func makeEphemeralIdentity(commonName: String) throws -> SecIdentity {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("krouton-tls-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let keyURL = dir.appendingPathComponent("key.pem")
        let certURL = dir.appendingPathComponent("cert.pem")
        let p12URL = dir.appendingPathComponent("identity.p12")

        try runOpenSSL(["ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", keyURL.path])
        try runOpenSSL([
            "req", "-new", "-x509",
            "-key", keyURL.path,
            "-out", certURL.path,
            "-days", "1",
            "-subj", "/CN=\(commonName)"
        ])
        try runOpenSSL([
            "pkcs12", "-export",
            "-certpbe", "PBE-SHA1-3DES",
            "-keypbe", "PBE-SHA1-3DES",
            "-macalg", "sha1",
            "-inkey", keyURL.path,
            "-in", certURL.path,
            "-out", p12URL.path,
            "-passout", "pass:krouton-test"
        ])

        let p12Data = try Data(contentsOf: p12URL)
        var rawItems: CFArray?
        var options: [String: Any] = [kSecImportExportPassphrase as String: "krouton-test"]
        if #available(macOS 15.0, *) {
            options[kSecImportToMemoryOnly as String] = true
        }
        let status = SecPKCS12Import(p12Data as CFData, options as CFDictionary, &rawItems)
        guard status == errSecSuccess,
              let items = rawItems as? [[String: Any]],
              let first = items.first,
              let rawIdentity = first[kSecImportItemIdentity as String],
              CFGetTypeID(rawIdentity as CFTypeRef) == SecIdentityGetTypeID() else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        return unsafeDowncast(rawIdentity as AnyObject, to: SecIdentity.self)
    }

    private static func runOpenSSL(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        process.arguments = arguments
        let stderr = Pipe()
        process.standardError = stderr
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            let msg = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw NSError(
                domain: "SpoolConnectionTimeoutTests",
                code: Int(process.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: "openssl failed: \(msg)"]
            )
        }
    }
}
