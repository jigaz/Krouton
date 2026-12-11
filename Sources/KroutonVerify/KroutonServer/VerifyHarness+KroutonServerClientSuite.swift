import Foundation

// MARK: - VerifyHarness — Suite 27: Krouton Server Client

/// The steps are in the `VerifyHarness+KroutonServer…Checks.swift` files beside this one; the
/// fixtures they share are in `VerifyHarness+KroutonServerFixtures.swift`.
extension VerifyHarness {
    mutating func runVerifyKroutonServerClientSuite() {
        self.runSuite("27. Krouton Server Client: Framing, Resumable Upload, Pairing, Control Channel & Folder Bundles") { h in
            Self.verifyKroutonServerFraming(&h)
            Self.verifyKroutonServerManifestAndJournal(&h)
            Self.verifyKroutonServerLoopbackFaults(&h)
            Self.verifyKroutonServerEndpointPolicy(&h)
            Self.verifyKroutonServerPairingAndTelemetry(&h)
            Self.verifyKroutonServerPairedStore(&h)
            Self.verifyKroutonServerControlChannel(&h)
            Self.verifyKroutonServerBundles(&h)
        }
    }
}
