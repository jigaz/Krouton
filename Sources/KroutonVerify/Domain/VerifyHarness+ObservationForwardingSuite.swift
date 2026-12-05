import Foundation
import Observation
import os

// MARK: - Observation Granularity Probes (var + WritableKeyPath vs let + ReferenceWritableKeyPath)

@Observable
final class VerifyProbeLeaf {
    var a: Int = 0
    var b: Int = 0
}

@Observable
@dynamicMemberLookup
final class VerifyProbeCoarseStore {
    var leaf = VerifyProbeLeaf()
    subscript<T>(dynamicMember keyPath: WritableKeyPath<VerifyProbeLeaf, T>) -> T {
        get { leaf[keyPath: keyPath] }
        set { leaf[keyPath: keyPath] = newValue }
    }
}

@Observable
@dynamicMemberLookup
final class VerifyProbeFineStore {
    let leaf = VerifyProbeLeaf()
    subscript<T>(dynamicMember keyPath: ReferenceWritableKeyPath<VerifyProbeLeaf, T>) -> T {
        get { leaf[keyPath: keyPath] }
        set { leaf[keyPath: keyPath] = newValue }
    }
}

// MARK: - VerifyHarness — Suite 24: Leaf-Granular @Observable Forwarding

extension VerifyHarness {
    mutating func runVerifyObservationForwardingSuite() {
        self.runSuite("24. Leaf-Granular @Observable Forwarding (let Sub-Store + ReferenceWritableKeyPath)") { h in
            let coarse = VerifyProbeCoarseStore()
            h.check(Self.observationNotifiesReader({ _ = coarse.b }, after: { coarse.a = 1 }),
                    "Baseline: var sub-store + WritableKeyPath falsely invalidates readers of sibling leaves")
            let fine = VerifyProbeFineStore()
            h.check(!Self.observationNotifiesReader({ _ = fine.b }, after: { fine.a = 1 }),
                    "let sub-store + ReferenceWritableKeyPath must NOT invalidate readers of sibling leaves")
            h.check(Self.observationNotifiesReader({ _ = fine.a }, after: { fine.a = 2 }),
                    "let sub-store + ReferenceWritableKeyPath must invalidate readers of the mutated leaf")
        }
    }

    static func observationNotifiesReader(_ read: () -> Void, after write: () -> Void) -> Bool {
        let fired = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking(read) {
            fired.withLock { $0 = true }
        }
        write()
        return fired.withLock { $0 }
    }
}
