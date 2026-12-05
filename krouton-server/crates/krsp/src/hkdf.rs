//! HMAC-SHA256 and HKDF-SHA256 (RFC 2104 / RFC 5869) on the portable [`Sha256`], and a
//! constant-time comparison for digests, MACs and key pins. Pairing derives its code with HKDF;
//! the server compares pins with [`ct_eq`].

use crate::sha256::Sha256;

/// Constant-time equality for digests and MACs.
#[must_use]
pub fn ct_eq(a: &[u8], b: &[u8]) -> bool {
    a.len() == b.len() && a.iter().zip(b).fold(0u8, |acc, (x, y)| acc | (x ^ y)) == 0
}

/// HMAC-SHA256 (RFC 2104).
#[must_use]
pub fn hmac_sha256(key: &[u8], message: &[u8]) -> [u8; 32] {
    let mut block = [0u8; 64];
    if key.len() > 64 {
        block.get_mut(..32).unwrap_or_default().copy_from_slice(&Sha256::digest(&[key]));
    } else {
        block.get_mut(..key.len()).unwrap_or_default().copy_from_slice(key);
    }
    let ipad: Vec<u8> = block.iter().map(|b| b ^ 0x36).collect();
    let opad: Vec<u8> = block.iter().map(|b| b ^ 0x5c).collect();
    let inner = Sha256::digest(&[&ipad, message]);
    Sha256::digest(&[&opad, &inner])
}

/// Fills `out` (at most 255 × 32 bytes) with HKDF-Expand(HKDF-Extract(salt, ikm), info).
pub fn hkdf_sha256(salt: &[u8], ikm: &[u8], info: &[u8], out: &mut [u8]) {
    let prk = hmac_sha256(salt, ikm);
    let mut previous: Vec<u8> = Vec::new();
    for (i, chunk) in out.chunks_mut(32).enumerate() {
        let counter = u8::try_from(i + 1).unwrap_or(u8::MAX);
        let block = hmac_sha256(&prk, &[previous.as_slice(), info, &[counter]].concat());
        chunk.copy_from_slice(block.get(..chunk.len()).unwrap_or_default());
        previous = block.to_vec();
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod tests {
    use super::*;
    use crate::{hex, unhex};

    #[test]
    fn rfc4231_hmac_and_rfc5869_hkdf() {
        // RFC 4231 test case 2.
        assert_eq!(
            hex(&hmac_sha256(b"Jefe", b"what do ya want for nothing?")),
            "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843"
        );
        // RFC 4231 test case 6 (key longer than the block).
        assert_eq!(
            hex(&hmac_sha256(&[0xaa; 131], b"Test Using Larger Than Block-Size Key - Hash Key First")),
            "60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54"
        );
        // RFC 5869 test case 1.
        let mut okm = [0u8; 42];
        hkdf_sha256(
            &unhex("000102030405060708090a0b0c").unwrap(),
            &[0x0b; 22],
            &unhex("f0f1f2f3f4f5f6f7f8f9").unwrap(),
            &mut okm,
        );
        assert_eq!(hex(&okm), "3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865");
    }

    #[test]
    fn constant_time_equality() {
        assert!(ct_eq(&[1, 2], &[1, 2]) && !ct_eq(&[1, 2], &[1, 3]) && !ct_eq(&[1], &[1, 2]));
    }
}
