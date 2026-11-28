import Foundation
import NetworkSpool
import Security
import os

// MARK: - VerifyHarness — Suite 27 (continued): Paired Servers in the Keychain

extension VerifyHarness {
    /// `SpoolPairedServerStore` with an in-memory vault standing in for the keychain item: the old
    /// UserDefaults copy moves over once and is deleted, and UserDefaults is never trusted after.
    static func verifyPairedServerStore(_ h: inout VerifyHarness) {
        let suite = "app.krouton.verify.paired-servers.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            h.check(false, "A scratch UserDefaults suite must open")
            return
        }
        defer { defaults.removePersistentDomain(forName: suite) }
        let legacyKey = "app.krouton.pairedBurnServers"
        let studio = pairedServerJSON(nodeID: "cms3qugcq4mrn2xcapyo7q6ita", name: "Basement Burner")
        let planted = pairedServerJSON(nodeID: "aaaaaaaaaaaaaaaaaaaaaaaaaa", name: "Planted")
        let item = OSAllocatedUnfairLock<Data?>(initialState: nil)
        let vault = SpoolPairedServerStore.Vault(
            read: { item.withLock { $0 }.map(SpoolPairedServerStore.Vault.Read.found) ?? .missing },
            write: { data in item.withLock { $0 = data }; return true },
            delete: { item.withLock { $0 = nil }; return true }
        )

        defaults.set(studio, forKey: legacyKey)
        let migrated = SpoolPairedServerStore.load(from: defaults, vault: vault)
        h.check(migrated.map(\.name) == ["Basement Burner"] && item.withLock { $0 } != nil
                && defaults.object(forKey: legacyKey) == nil,
                "Paired servers in UserDefaults must move into the keychain once, and the old copy must be deleted")

        defaults.set(planted, forKey: legacyKey)
        h.check(SpoolPairedServerStore.load(from: defaults, vault: vault).map(\.name) == ["Basement Burner"]
                && defaults.object(forKey: legacyKey) == nil,
                "Once the keychain holds the list, a list written to UserDefaults must be ignored and removed")

        h.check(SpoolPairedServerStore.removeAll(from: defaults, vault: vault)
                && SpoolPairedServerStore.load(from: defaults, vault: vault).isEmpty,
                "Forget All Servers must leave an empty list in the keychain")
        defaults.set(planted, forKey: legacyKey)
        h.check(SpoolPairedServerStore.load(from: defaults, vault: vault).isEmpty,
                "After Forget All Servers, a list planted in UserDefaults must not come back")

        let fresh = OSAllocatedUnfairLock<Data?>(initialState: nil)
        let freshVault = SpoolPairedServerStore.Vault(
            read: { fresh.withLock { $0 }.map(SpoolPairedServerStore.Vault.Read.found) ?? .missing },
            write: { data in fresh.withLock { $0 = data }; return true },
            delete: { fresh.withLock { $0 = nil }; return true }
        )
        defaults.removeObject(forKey: legacyKey)
        h.check(SpoolPairedServerStore.load(from: defaults, vault: freshVault).isEmpty && fresh.withLock { $0 } != nil,
                "A first launch with nothing to move must still create the keychain item, so UserDefaults is never read again")

        let locked = SpoolPairedServerStore.Vault(read: { .failed(errSecInteractionNotAllowed) },
                                                  write: { _ in false }, delete: { false })
        defaults.set(studio, forKey: legacyKey)
        h.check(SpoolPairedServerStore.load(from: defaults, vault: locked).isEmpty && defaults.object(forKey: legacyKey) != nil
                && !SpoolPairedServerStore.save([], to: defaults, vault: locked),
                "A locked keychain must neither trust nor delete the old copy, and saving must report the failure")
        defaults.removeObject(forKey: legacyKey)
        verifyPairedServerStoreAfterUnreadableLoad(&h, defaults)
    }

    /// A keychain that couldn't be read at load: a later save must not replace the stored list
    /// with what the app holds (which lacks the stored servers).
    static func verifyPairedServerStoreAfterUnreadableLoad(_ h: inout VerifyHarness, _ defaults: UserDefaults) {
        let state = OSAllocatedUnfairLock<(item: Data?, locked: Bool)>(
            initialState: (pairedServerJSON(nodeID: "cms3qugcq4mrn2xcapyo7q6ita", name: "Basement Burner"), true))
        let vault = SpoolPairedServerStore.Vault(
            read: {
                let now = state.withLock { $0 }
                if now.locked { return .failed(errSecInteractionNotAllowed) }
                return now.item.map(SpoolPairedServerStore.Vault.Read.found) ?? .missing
            },
            write: { data in state.withLock { now in
                guard !now.locked else { return false }
                now.item = data
                return true
            } },
            delete: { state.withLock { $0.item = nil }; return true }
        )
        let decode = { (data: Data?) in (try? JSONDecoder().decode([SpoolPairedServer].self, from: data ?? Data())) ?? [] }
        let stored = { decode(state.withLock { $0.item }).map(\.name).sorted() }
        h.check(SpoolPairedServerStore.load(from: defaults, vault: vault).isEmpty, "A locked keychain loads as an empty list")
        let laptop = decode(pairedServerJSON(nodeID: "bbbbbbbbbbbbbbbbbbbbbbbbbb", name: "Laptop Burner"))

        h.check(SpoolPairedServerStore.update(laptop, in: defaults, vault: vault) == nil && stored() == ["Basement Burner"],
                "While the keychain still can't be read, a save must be refused and the stored list kept")

        state.withLock { $0.locked = false }
        let merged = SpoolPairedServerStore.update(laptop, in: defaults, vault: vault)
        h.check(merged?.map(\.name).sorted() == ["Basement Burner", "Laptop Burner"] && stored() == ["Basement Burner", "Laptop Burner"],
                "Once it can be read, a save after an unreadable load must merge into the stored list, not replace it")
        h.check(SpoolPairedServerStore.update(laptop, in: defaults, vault: vault)?.map(\.name) == ["Laptop Burner"],
                "After a successful merge, saves replace the list again (so forgetting a server works)")
    }

    /// One paired server as `SpoolPairedServer`'s `Codable` writes it.
    static func pairedServerJSON(nodeID: String, name: String) -> Data {
        let object: [String: Any] = [
            "nodeID": nodeID, "name": name, "host": "burner.local", "port": 7420,
            "serverPin": String(repeating: "ab", count: 32), "identityKey": String(repeating: "cd", count: 32),
            "pairedAt": 0
        ]
        return (try? JSONSerialization.data(withJSONObject: [object])) ?? Data()
    }
}
