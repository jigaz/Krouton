// MARK: - pairing.rs

//! First-time pairing (`SpoolPairing.swift`): commit-then-reveal numeric comparison.
//!
//! The server (responder) commits to its hello before seeing the app's, so a man in the middle
//! cannot grind ephemeral keys until the 6-digit codes match: it gets one guess, a 1-in-a-million
//! chance, and a mismatch is visible to both people comparing codes.
//!
//! The transcript is bound to the TLS session and to both identity keys:
//!
//! * the transcript hash covers the connection's TLS exporter (`identity::EXPORTER_LABEL`, no
//!   context, 32 bytes: the same secret the session proof signs), so a relay between two TLS
//!   sessions ends up with two different codes;
//! * each side signs `"krouton-spool-pairing-v1|" ‖ role ‖ "|" ‖ transcript hash` with its
//!   Ed25519 identity, and the other side verifies it against the identity key in the hello before
//!   accepting. Without it a client could present another Mac's identity key and take over that
//!   Mac's record (and its jobs) once the operator confirmed the code.
//!
//! The elliptic-curve parts (X25519 agreement, Ed25519 identities) live in the binary crate; this
//! module is the transcript, commitment and key derivation, pinned by `Vectors/krsp-pairing-v1.txt`.

use crate::hkdf::hkdf_sha256;
use crate::sha256::Sha256;

const COMMIT_LABEL: &[u8] = b"krouton-spool-commit-v1";
const TRANSCRIPT_LABEL: &[u8] = b"krouton-spool-pairing-v1";
const SIGNATURE_PREFIX: &[u8] = b"krouton-spool-pairing-v1|";

/// Length of an encoded [`PairingHello`]: Ed25519 identity ‖ X25519 ephemeral ‖ 16-byte nonce.
pub const PAIRING_HELLO_LEN: usize = 80;

/// `identity (Ed25519, 32) ‖ ephemeral (X25519, 32) ‖ nonce (16)`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct PairingHello {
    pub identity_key: [u8; 32],
    pub ephemeral_key: [u8; 32],
    pub nonce: [u8; 16],
}

impl PairingHello {
    #[must_use]
    pub fn encode(&self) -> [u8; PAIRING_HELLO_LEN] {
        let mut out = [0u8; PAIRING_HELLO_LEN];
        let (id, rest) = out.split_at_mut(32);
        let (eph, nonce) = rest.split_at_mut(32);
        id.copy_from_slice(&self.identity_key);
        eph.copy_from_slice(&self.ephemeral_key);
        nonce.copy_from_slice(&self.nonce);
        out
    }

    #[must_use]
    pub fn decode(bytes: &[u8; PAIRING_HELLO_LEN]) -> Self {
        let mut hello = Self { identity_key: [0; 32], ephemeral_key: [0; 32], nonce: [0; 16] };
        let (id, rest) = bytes.split_at(32);
        let (eph, nonce) = rest.split_at(32);
        hello.identity_key.copy_from_slice(id);
        hello.ephemeral_key.copy_from_slice(eph);
        hello.nonce.copy_from_slice(nonce);
        hello
    }
}

/// `SHA256("krouton-spool-commit-v1" ‖ hello)`.
#[must_use]
pub fn commitment(hello: &PairingHello) -> [u8; 32] {
    Sha256::digest(&[COMMIT_LABEL, &hello.encode()])
}

/// `SHA256("krouton-spool-pairing-v1" ‖ TLS exporter ‖ initiator hello ‖ responder hello)`: the
/// transcript hash, used as the HKDF salt and signed by both identities.
#[must_use]
pub fn transcript_salt(exporter: &[u8; 32], initiator: &PairingHello, responder: &PairingHello) -> [u8; 32] {
    Sha256::digest(&[TRANSCRIPT_LABEL, exporter, &initiator.encode(), &responder.encode()])
}

/// `"krouton-spool-pairing-v1|" ‖ role ‖ "|" ‖ transcript hash`, what each side signs with its
/// Ed25519 identity (`identity::ROLE_NODE` for the server, `ROLE_WORKSTATION` for the app). The
/// role stops one side's signature being reflected back as the other's.
#[must_use]
pub fn transcript_signature_message(transcript: &[u8; 32], role: &str) -> Vec<u8> {
    [SIGNATURE_PREFIX, role.as_bytes(), b"|", transcript].concat()
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PairingSecrets {
    /// Six digits, zero-padded, shown on both screens.
    pub code: String,
    /// Long-term pairing key (reserved for PSK resumption; not needed by the pinned-TLS flow).
    pub key: [u8; 32],
}

/// Derives the code and key from the X25519 shared secret, exactly like CryptoKit's
/// `hkdfDerivedSymmetricKey(using: SHA256, salt:, sharedInfo:, outputByteCount:)`.
#[must_use]
pub fn derive(shared_secret: &[u8; 32], salt: &[u8; 32]) -> PairingSecrets {
    let mut code_key = [0u8; 8];
    hkdf_sha256(salt, shared_secret, b"sas", &mut code_key);
    let mut key = [0u8; 32];
    hkdf_sha256(salt, shared_secret, b"pairing-key", &mut key);
    let code = u64::from_be_bytes(code_key) % 1_000_000;
    PairingSecrets { code: format!("{code:06}"), key }
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod tests {
    use super::*;
    use crate::hkdf::ct_eq;

    #[test]
    fn hello_round_trip() {
        let hello = PairingHello { identity_key: [1; 32], ephemeral_key: [2; 32], nonce: [3; 16] };
        assert_eq!(PairingHello::decode(&hello.encode()), hello);
        assert!(ct_eq(&[1, 2], &[1, 2]) && !ct_eq(&[1, 2], &[1, 3]) && !ct_eq(&[1], &[1, 2]));
    }
}
