import Foundation
import XCTest
@testable import KroutonApp

/// A preference store in memory, standing in for `UserDefaults` and iCloud's key-value store.
final class MemoryPreferenceStore: PreferenceStore {
    var values: [String: Any] = [:]

    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
    func removeObject(forKey key: String) { values[key] = nil }
}

/// This Mac's store and iCloud's, both in memory, made fresh for each test.
struct LocalAndCloudStores {
    let local = MemoryPreferenceStore()
    let cloud = MemoryPreferenceStore()
    var storage: PreferenceStorage { PreferenceStorage(local: local, cloud: { [cloud] in cloud }) }

    func cloudValue(_ key: DefaultsKey) -> Any? { cloud.values[key.rawValue] }
}
