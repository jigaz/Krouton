import CryptoKit
import Foundation
import Network
import Observation
import OpticalCore
#if os(macOS)
import SystemConfiguration
#endif

// MARK: - Krouton Server Client

/// Talks to Krouton Servers (`krouton-server`): Bonjour discovery, pairing, an authenticated
/// session per server (pinned mutual TLS 1.3 + Ed25519 session proofs), resumable image upload,
/// and live job and burn telemetry.
@Observable
@MainActor
public final class SpoolRemoteNodeClient {
    /// The client the app uses.
    public static let shared = SpoolRemoteNodeClient()

    /// The servers this Mac has paired with, as `SpoolPairedServerStore` saves them.
    public internal(set) var pairedServers: [SpoolPairedServer] = SpoolPairedServerStore.load()
    /// Servers seen over Bonjour that aren't paired yet.
    public internal(set) var nearbyUnpaired: [SpoolDiscoveredNode] = []
    /// The connected server's drives, as it last reported them.
    public internal(set) var remoteDrives: [SpoolDriveInfo] = [] {
        didSet { remoteDrivesRevision &+= 1 }
    }
    /// Goes up with every drives list the server sends, so a burn can wait for a fresh one.
    var remoteDrivesRevision = 0
    /// The connected server's jobs.
    public internal(set) var jobs: [SpoolJobInfo] = []
    /// The node ID of the server with an open session.
    public internal(set) var connectedServerID: String?
    /// What the connected server reported when the session opened.
    public internal(set) var serverWelcome: SpoolServerWelcome?
    /// One status line for the burners pane.
    public var statusBannerText: String = "No burn server connected"
    /// True while an image uploads.
    public internal(set) var isSpoolingImage = false
    /// Upload progress, 0 to 1.
    public internal(set) var spoolProgressFraction = 0.0
    /// The newest 200 log lines, newest first.
    public internal(set) var recentEvents: [String] = []
    /// Non-nil while a pairing code is on screen.
    public internal(set) var pairingPrompt: SpoolPairingPrompt?

    var browser: NWBrowser?
    var nearbyHints: [String: (name: String, nodeID: String?, caps: SpoolNodeCapabilities)] = [:]
    var session: Session?
    var readyWaiters: [CheckedContinuation<Void, Error>] = []
    var acceptWaiters: [String: CheckedContinuation<Void, Error>] = [:]
    var uploadWaiter: CheckedContinuation<SpoolUploadSender.Phase, Error>?
    var pairingDecision: CheckedContinuation<Bool, Never>?
    var telemetryTarget: (store: any DriveTelemetryStore, key: String, job: String)?
    var lastTelemetry: [String: (SpoolTelemetryPhase, Double)] = [:]

    /// Servers outside private ranges are refused; Tailscale/ZeroTier (100.64/10) is allowed
    /// because a server is only ever reached after it was paired in person.
    let policy = SpoolEndpointPolicy(allowsOverlayCGNAT: true)

    struct Session {
        let server: SpoolPairedServer
        let connection: SpoolServerConnection
        var phase: Phase
        var events: Task<Void, Never>?
        var pinger: Task<Void, Never>?

        enum Phase { case awaitingAuth, awaitingWelcome, ready }
    }

    /// Starts Bonjour browsing at once.
    public init() {
        startZeroConfDiscovery()
    }

    // MARK: - Servers For Pickers

    /// Paired servers, which are the ones a disc can be sent to.
    public var discoveredNodes: [SpoolDiscoveredNode] {
        pairedServers.map {
            SpoolDiscoveredNode(id: $0.nodeID, name: $0.name, hostPort: $0.hostPort, bonjourName: $0.bonjourName,
                                nodeID: $0.nodeID, isPaired: true)
        }
    }

    /// The paired server with this node ID (or host and port).
    public func server(withID id: String) -> SpoolPairedServer? {
        pairedServers.first { $0.nodeID == id || $0.hostPort == id }
    }

    /// This device's name as the server shows it: on a Mac, the name in System Settings › General ›
    /// Sharing; elsewhere, the network host name.
    public var deviceName: String {
        #if os(macOS)
        if let name = SCDynamicStoreCopyComputerName(nil, nil) as String?, !name.isEmpty { return name }
        #endif
        let host = ProcessInfo.processInfo.hostName
        return host.hasSuffix(".local") ? String(host.dropLast(6)) : host
    }

    /// Adds a time-stamped line to `recentEvents`.
    public func appendEventLog(_ line: String) {
        let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        recentEvents.insert("[\(stamp)] \(line)", at: 0)
        if recentEvents.count > 200 { recentEvents.removeLast() }
    }

    /// The log as a text file, oldest line first, for Report a Problem.
    public func exportEventLog() -> SpoolExportedArtifact {
        let header = "Krouton burn server log, \(Date().formatted(date: .abbreviated, time: .standard))\n"
            + "Paired servers: \(pairedServers.map { "\($0.name) (\($0.hostPort))" }.joined(separator: ", "))\n\n"
        return SpoolExportedArtifact(defaultFilename: "Krouton Burn Server Log.txt",
                                     contentText: header + recentEvents.reversed().joined(separator: "\n"))
    }

    // MARK: - Bonjour

    /// (Re)starts browsing for `_krouton-spool._tcp` on the local network.
    public func startZeroConfDiscovery() {
        browser?.cancel()
        let params = NWParameters()
        params.includePeerToPeer = false
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: KroutonDomainIdentity.spoolServiceType, domain: "local."), using: params)
        browser.browseResultsChangedHandler = { results, _ in
            let found: [(String, String?, SpoolNodeCapabilities)] = results.compactMap { result in
                guard case let .service(name, _, _, _) = result.endpoint else { return nil }
                var nodeID: String?
                var caps: SpoolNodeCapabilities = []
                if case let .bonjour(txt) = result.metadata {
                    let hints = SpoolBonjour.hints(from: txt)
                    nodeID = hints.nodeID
                    caps = hints.capabilities
                }
                return (name, nodeID, caps)
            }
            Task { @MainActor in
                SpoolRemoteNodeClient.shared.updateNearby(found)
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func updateNearby(_ found: [(String, String?, SpoolNodeCapabilities)]) {
        nearbyHints = Dictionary(found.map { ($0.0, (name: $0.0, nodeID: $0.1, caps: $0.2)) }, uniquingKeysWith: { a, _ in a })
        // A paired server seen under a (new) Bonjour name is remembered under it.
        for (name, nodeID, _) in found {
            if let nodeID, let index = pairedServers.firstIndex(where: { $0.nodeID == nodeID }), pairedServers[index].bonjourName != name {
                pairedServers[index].bonjourName = name
                persistPairedServers()
            }
        }
        let pairedIDs = Set(pairedServers.map(\.nodeID))
        nearbyUnpaired = found.filter { $0.1.map { !pairedIDs.contains($0) } ?? true }.map { name, nodeID, caps in
            SpoolDiscoveredNode(id: name, name: name, hostPort: "\(name) (Bonjour)", bonjourName: name, nodeID: nodeID,
                                isPaired: false, capabilities: caps)
        }
    }

    // MARK: - Paired Server Records

    /// Adds `server` to the list and saves it.
    /// - Returns: false if the list couldn't be saved (`persistPairedServers`).
    @discardableResult
    func remember(_ server: SpoolPairedServer) -> Bool {
        pairedServers.removeAll { $0.nodeID == server.nodeID }
        pairedServers.append(server)
        let saved = persistPairedServers()
        updateNearby(nearbyHints.values.map { ($0.name, $0.nodeID, $0.caps) })
        return saved
    }

    /// Saves `pairedServers`. When the keychain couldn't be read at launch, the stored servers are
    /// merged in first (and shown); if it still can't be read nothing is written, so the stored
    /// list is never replaced by a partial one, and the banner says so.
    @discardableResult
    func persistPairedServers() -> Bool {
        guard let stored = SpoolPairedServerStore.update(pairedServers) else {
            statusBannerText = "Couldn't save the paired servers: the keychain is locked or unavailable. Changes last until Krouton quits."
            appendEventLog(statusBannerText)
            return false
        }
        if stored != pairedServers { pairedServers = stored }
        return true
    }

    /// Forgets a server on this Mac (the server keeps its record until `krouton-server unpair`).
    public func forgetServer(_ id: String) async {
        if session?.server.nodeID == id { await closeSession() }
        pairedServers.removeAll { $0.nodeID == id }
        persistPairedServers()
        updateNearby(nearbyHints.values.map { ($0.name, $0.nodeID, $0.caps) })
    }

    // MARK: - Session

    /// Connects (or reuses the connection) to a paired server and waits until it is ready.
    @discardableResult
    func ensureSession(for server: SpoolPairedServer) async throws -> SpoolServerConnection {
        if let session, session.server.nodeID == server.nodeID {
            if session.phase == .ready { return session.connection }
            try await withCheckedThrowingContinuation { readyWaiters.append($0) }
            return session.connection
        }
        await closeSession()
        statusBannerText = "Connecting to \(server.name)…"
        let identity = try SpoolClientIdentity.tlsIdentity(deviceName: deviceName)
        let signing = try SpoolClientIdentity.signingKey()
        let expectedPin = SpoolHex.decode(server.serverPin)
        let connection = try await SpoolServerConnection.open(to: server.endpoint, identity: identity, policy: policy) { pin in
            pin == expectedPin
        }
        session = Session(server: server, connection: connection, phase: .awaitingAuth)
        session?.events = Task { [weak self] in
            await self?.runEvents(connection, server: server, signing: signing)
        }
        try await withCheckedThrowingContinuation { readyWaiters.append($0) }
        session?.pinger = Task { [weak self] in
            var n: UInt64 = 0
            while !Task.isCancelled {
                // Tolerance lets macOS fold this wakeup in with others while the session idles.
                try? await Task.sleep(for: .seconds(20), tolerance: .seconds(5))
                n += 1
                guard let self, let connection = self.session?.connection else { return }
                try? await connection.send([.ping(n)])
            }
        }
        return connection
    }

    func closeSession() async {
        guard let current = session else { return }
        session = nil
        current.events?.cancel()
        current.pinger?.cancel()
        await current.connection.close()
        connectedServerID = nil
        serverWelcome = nil
        failWaiters(SpoolServerConnection.Failure.closed)
    }

    func runEvents(_ connection: SpoolServerConnection, server: SpoolPairedServer, signing: Curve25519.Signing.PrivateKey) async {
        do {
            for try await event in connection.events {
                try await handle(event, connection: connection, server: server, signing: signing)
            }
            throw SpoolServerConnection.Failure.closed
        } catch {
            guard session?.connection === connection else { return }
            appendEventLog("\(server.name): connection ended (\(Self.describe(error)))")
            statusBannerText = "\(server.name): disconnected"
            session = nil
            connectedServerID = nil
            failWaiters(error)
        }
    }

    func failWaiters(_ error: Error) {
        readyWaiters.forEach { $0.resume(throwing: error) }
        readyWaiters.removeAll()
        acceptWaiters.values.forEach { $0.resume(throwing: error) }
        acceptWaiters.removeAll()
        uploadWaiter?.resume(throwing: error)
        uploadWaiter = nil
    }
}
