import Foundation
import Network
import OpticalCore
import Security
import os

// MARK: - Paired Servers

/// A Krouton Server this Mac has paired with: the TLS key pin and Ed25519 identity every burn to
/// it trusts. `SpoolPairedServerStore` keeps the list in the keychain, where another process
/// running as the user can't quietly rewrite it to point Krouton at a server of its choosing.
public struct SpoolPairedServer: Codable, Sendable, Equatable, Identifiable {
    /// The server's node ID.
    public let nodeID: String
    /// The server's name.
    public var name: String
    /// Host name or address, used when the server is not reachable by Bonjour name.
    public var host: String
    /// The server's TCP port.
    public var port: UInt16
    /// Bonjour service instance name, preferred when present (survives DHCP address changes).
    public var bonjourName: String?
    /// Hex SHA-256 of the server's X9.63 P-256 TLS key.
    public let serverPin: String
    /// Hex Ed25519 identity that signs every session.
    public let identityKey: String
    /// When pairing finished.
    public let pairedAt: Date

    public var id: String { nodeID }
    /// "host:port".
    public var hostPort: String { "\(host):\(port)" }

    /// Where to connect: the Bonjour service when its name is known, otherwise host and port.
    public var endpoint: NWEndpoint {
        if let bonjourName {
            return .service(name: bonjourName, type: KroutonDomainIdentity.spoolServiceType, domain: "local.", interface: nil)
        }
        return .hostPort(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port) ?? NWEndpoint.Port(integerLiteral: 7420))
    }
}

/// Keeps the paired servers in the keychain as one JSON item (service `app.krouton.spool`, account
/// `paired-servers`, this device only, readable after first unlock), next to this Mac's own keys
/// (`SpoolClientIdentity`). Versions before 2026-11 kept them in `UserDefaults`; the first load
/// moves that copy into the keychain and deletes it, and after that `UserDefaults` is never read.
public enum SpoolPairedServerStore {
    /// Where the list's bytes live: the keychain in the app, memory in `krouton-verify`.
    public struct Vault: Sendable {
        /// What reading the item found.
        public enum Read: Sendable, Equatable {
            /// The stored bytes.
            case found(Data)
            /// No item yet.
            case missing
            /// The keychain refused (locked, or another error), with its status.
            case failed(OSStatus)

            var isFailure: Bool {
                if case .failed = self { return true }
                return false
            }
        }

        let read: @Sendable () -> Read
        let write: @Sendable (Data) -> Bool
        let delete: @Sendable () -> Bool
        /// True after a load that couldn't read the item: what the caller holds may be missing
        /// servers that are stored, so a save must read and merge first.
        let unreadSinceLoad = OSAllocatedUnfairLock(initialState: false)

        public init(read: @escaping @Sendable () -> Read, write: @escaping @Sendable (Data) -> Bool,
                    delete: @escaping @Sendable () -> Bool) {
            self.read = read
            self.write = write
            self.delete = delete
        }

        /// The keychain item.
        public static let keychain = Vault(read: { SpoolPairedServerStore.readKeychain() },
                                           write: { SpoolPairedServerStore.writeKeychain($0) },
                                           delete: { SpoolPairedServerStore.deleteKeychain() })
    }

    /// Where versions before 2026-11 kept the list.
    static let legacyDefaultsKey = "app.krouton.pairedBurnServers"
    static let service = "app.krouton.spool"
    static let account = "paired-servers"

    // MARK: - Load, Save, Remove

    /// The saved servers; empty when there are none or they can't be read. Moves a list left in
    /// `defaults` by an older version into `vault` once, then deletes it there.
    public static func load(from defaults: UserDefaults = .standard, vault: Vault = .keychain) -> [SpoolPairedServer] {
        let read = vault.read()
        vault.unreadSinceLoad.withLock { $0 = read.isFailure }
        switch read {
        case .found(let data):
            // A list in UserDefaults now is a leftover, or planted: never trusted.
            defaults.removeObject(forKey: legacyDefaultsKey)
            return decode(data)
        case .failed:
            // Leave any old copy alone so a later launch can still move it; `update` won't
            // overwrite the stored list until it has read it.
            return []
        case .missing:
            let servers = defaults.data(forKey: legacyDefaultsKey).map(decode) ?? []
            // Written even when empty, so the keychain item exists from now on and UserDefaults
            // is never consulted again.
            if let data = try? JSONEncoder().encode(servers), vault.write(data) {
                defaults.removeObject(forKey: legacyDefaultsKey)
            }
            return servers
        }
    }

    /// Saves `servers`, replacing the list.
    /// - Returns: false if the keychain refused, or if the last load couldn't read the stored list
    ///   and it still can't be read (see `update`).
    @discardableResult
    public static func save(_ servers: [SpoolPairedServer], to defaults: UserDefaults = .standard,
                            vault: Vault = .keychain) -> Bool {
        update(servers, in: defaults, vault: vault) != nil
    }

    /// Saves `servers` and returns the list now stored, or nil when nothing was written. When the
    /// last load couldn't read the keychain, `servers` may lack stored servers, so the stored list
    /// is read first and `servers` merged into it (a server in `servers` replaces the stored one
    /// with its node ID). If it still can't be read, nothing is written: the stored list is never
    /// overwritten by one that was made without it.
    public static func update(_ servers: [SpoolPairedServer], in defaults: UserDefaults = .standard,
                              vault: Vault = .keychain) -> [SpoolPairedServer]? {
        var list = servers
        if vault.unreadSinceLoad.withLock({ $0 }) {
            switch vault.read() {
            case .failed: return nil
            case .missing: break
            case .found(let data):
                let ids = Set(servers.map(\.nodeID))
                list = decode(data).filter { !ids.contains($0.nodeID) } + servers
            }
        }
        guard let data = try? JSONEncoder().encode(list), vault.write(data) else { return nil }
        vault.unreadSinceLoad.withLock { $0 = false }
        defaults.removeObject(forKey: legacyDefaultsKey)
        return list
    }

    /// Forgets every paired server: an empty list in `vault`, and no old copy in `defaults`.
    /// - Returns: false if the keychain refused.
    @discardableResult
    public static func removeAll(from defaults: UserDefaults = .standard, vault: Vault = .keychain) -> Bool {
        defaults.removeObject(forKey: legacyDefaultsKey)
        // Forgetting everything needs no merge: nothing stored is meant to survive it.
        guard let data = try? JSONEncoder().encode([SpoolPairedServer]()), vault.write(data) || vault.delete() else {
            return false
        }
        vault.unreadSinceLoad.withLock { $0 = false }
        return true
    }

    static func decode(_ data: Data) -> [SpoolPairedServer] {
        (try? JSONDecoder().decode([SpoolPairedServer].self, from: data)) ?? []
    }

    // MARK: - Keychain

    static var itemQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func readKeychain() -> Vault.Read {
        var query = itemQuery
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess: return (result as? Data).map(Vault.Read.found) ?? .failed(errSecDecode)
        case errSecItemNotFound: return .missing
        default: return .failed(status)
        }
    }

    static func writeKeychain(_ data: Data) -> Bool {
        let updated = SecItemUpdate(itemQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if updated == errSecSuccess { return true }
        guard updated == errSecItemNotFound else { return false }
        var add = itemQuery
        add[kSecAttrLabel as String] = "Krouton Paired Burn Servers"
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        add[kSecValueData as String] = data
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    static func deleteKeychain() -> Bool {
        let status = SecItemDelete(itemQuery as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

// MARK: - Discovered & Burnable Servers

/// A server shown in pickers: either paired (burnable) or seen nearby via Bonjour (pairable).
public struct SpoolDiscoveredNode: Identifiable, Hashable, Sendable {
    /// The node ID for paired servers; the Bonjour instance name for unpaired ones.
    public let id: String
    /// The server's name.
    public let name: String
    /// "host:port", or the Bonjour name.
    public let hostPort: String
    /// The Bonjour instance name, when known.
    public let bonjourName: String?
    /// The node ID, when known (always for paired servers).
    public let nodeID: String?
    /// True for paired servers, which can burn.
    public let isPaired: Bool
    /// The Bonjour `caps` hint, unauthenticated.
    public let capabilities: SpoolNodeCapabilities

    public init(id: String, name: String, hostPort: String, bonjourName: String? = nil, nodeID: String? = nil,
                isPaired: Bool, capabilities: SpoolNodeCapabilities = []) {
        self.id = id
        self.name = name
        self.hostPort = hostPort
        self.bonjourName = bonjourName
        self.nodeID = nodeID
        self.isPaired = isPaired
        self.capabilities = capabilities
    }
}

// MARK: - Pairing Prompt & Exports

/// Shown while a pairing waits for the person at this Mac to compare codes.
public struct SpoolPairingPrompt: Identifiable, Sendable, Equatable {
    public let id = UUID()
    /// The server's name or address.
    public let serverLabel: String
    /// Six digits, as `123 456`.
    public let code: String
}

/// A text file to save, with its suggested name.
public struct SpoolExportedArtifact: Sendable {
    /// The suggested file name.
    public let defaultFilename: String
    /// The file's text.
    public let contentText: String
    /// The text as UTF-8.
    public var data: Data { Data(contentText.utf8) }

    public init(defaultFilename: String, contentText: String) {
        self.defaultFilename = defaultFilename
        self.contentText = contentText
    }
}
