//! Node identity encodings: the node ID, the mTLS key pin and the session proof that binds a
//! connection to both. Only hashing and encoding here; key generation and signatures live in the
//! `krouton-server` crate.

use crate::sha256::Sha256;

// MARK: - Node ID and Key Pin

const BASE32: &[u8; 32] = b"abcdefghijklmnopqrstuvwxyz234567";

/// Lowercase RFC 4648 base32 without padding.
#[must_use]
pub fn base32_lower(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len().div_ceil(5) * 8);
    let mut buffer: u32 = 0;
    let mut bits: u32 = 0;
    for byte in bytes {
        buffer = ((buffer & ((1 << bits) - 1)) << 8) | u32::from(*byte);
        bits += 8;
        while bits >= 5 {
            out.push(BASE32.get(((buffer >> (bits - 5)) & 31) as usize).map_or('?', |b| char::from(*b)));
            bits -= 5;
        }
    }
    if bits > 0 {
        out.push(BASE32.get(((buffer << (5 - bits)) & 31) as usize).map_or('?', |b| char::from(*b)));
    }
    out
}

/// 26 characters: base32 of the first 16 bytes of SHA-256 over the raw 32-byte Ed25519 public key.
#[must_use]
pub fn node_id(ed25519_public: &[u8; 32]) -> String {
    let digest = Sha256::digest(&[ed25519_public]);
    base32_lower(digest.get(..16).unwrap_or(&[]))
}

#[must_use]
pub fn is_well_formed_node_id(id: &str) -> bool {
    id.len() == 26 && id.bytes().all(|b| BASE32.contains(&b))
}

/// The mTLS pin: SHA-256 over the 65-byte X9.63 uncompressed P-256 public key (`04 || X || Y`),
/// the same bytes `SecKeyCopyExternalRepresentation` returns on the Swift side.
#[must_use]
pub fn tls_key_pin(p256_x963: &[u8]) -> Option<[u8; 32]> {
    (p256_x963.len() == 65 && p256_x963.first() == Some(&0x04)).then(|| Sha256::digest(&[p256_x963]))
}

// MARK: - Session Proof (channel binding)

/// TLS 1.3 exporter label both sides use for the session proof (`SpoolTLS.exporterLabel`).
pub const EXPORTER_LABEL: &[u8] = b"EXPORTER-krouton-spool-session";
/// Role the server signs as (Swift `SpoolPairing.serverRole`). The wire strings keep their
/// original names, `"node"` and `"workstation"`: they are signed bytes, pinned by
/// `Vectors/krsp-pairing-v1.txt` (`message_node`, `message_workstation`).
pub const SERVER_ROLE: &str = "node";
/// Role the Krouton app signs as (Swift `SpoolPairing.clientRole`).
pub const CLIENT_ROLE: &str = "workstation";

/// `"krouton-spool-session-v1|" ‖ role ‖ "|" ‖ exporter`, the bytes each side signs with its
/// Ed25519 identity. The role stops a signature being reflected back at its author.
#[must_use]
pub fn session_proof_message(exporter: &[u8], role: &str) -> Vec<u8> {
    [b"krouton-spool-session-v1|".as_slice(), role.as_bytes(), b"|", exporter].concat()
}
