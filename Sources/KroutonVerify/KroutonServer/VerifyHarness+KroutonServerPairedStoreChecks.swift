import Foundation
import NetworkSpool
import Security
import os

// MARK: - VerifyHarness — Suite 27 (Krouton Server Client): Paired Servers in the Keychain

extension VerifyHarness {
    /// `SpoolPairedServerStore` with an in-memory vault standing in for the keychain item, which
    /// can be "locked": a list loaded while it couldn't be read never replaces the stored one.
    static func verifyKroutonServerPairedStore(_ h: inout VerifyHarness) {
        let state = OSAllocatedUnfairLock<(item: Data?, locked: Bool)>(
            initialState: (pairedServerJSON(nodeID: "cms3qugcq4mrn2xcapyo7q6ita", name: "Basement Burner"), false))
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
            delete: { state.withLock { now in
                guard !now.locked else { return false }
                now.item = nil
                return true
            } }
        )
        let decode = { (data: Data?) in (try? JSONDecoder().decode([SpoolPairedServer].self, from: data ?? Data())) ?? [] }
        let stored = { decode(state.withLock { $0.item }).map(\.name).sorted() }
        let laptop = decode(pairedServerJSON(nodeID: "bbbbbbbbbbbbbbbbbbbbbbbbbb", name: "Laptop Burner"))

        h.check(SpoolPairedServerStore.load(vault: vault).map(\.name) == ["Basement Burner"],
                "The paired servers load from the keychain item")

        state.withLock { $0.locked = true }
        h.check(SpoolPairedServerStore.load(vault: vault).isEmpty, "A locked keychain loads as an empty list")
        h.check(SpoolPairedServerStore.update(laptop, vault: vault) == nil && stored() == ["Basement Burner"],
                "While the keychain still can't be read, a save must be refused and the stored list kept")

        state.withLock { $0.locked = false }
        let merged = SpoolPairedServerStore.update(laptop, vault: vault)
        h.check(merged?.map(\.name).sorted() == ["Basement Burner", "Laptop Burner"]
                && stored() == ["Basement Burner", "Laptop Burner"],
                "Once it can be read, a save after an unreadable load must merge into the stored list, not replace it")
        h.check(SpoolPairedServerStore.update(laptop, vault: vault)?.map(\.name) == ["Laptop Burner"]
                && stored() == ["Laptop Burner"],
                "After a successful merge, saves replace the list again (so forgetting a server works)")

        h.check(SpoolPairedServerStore.removeAll(vault: vault) && SpoolPairedServerStore.load(vault: vault).isEmpty
                && state.withLock { $0.item } == nil,
                "Forget All Servers must delete the keychain item")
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
