// MARK: - frame.rs

//! KRSP v1 framing: a fixed 64-byte big-endian header followed by `payload_length` bytes.
//! Byte-for-byte identical to `SpoolWireFrame.swift`; `Vectors/krsp-golden-v1.txt` pins it.
//!
//! ```text
//!  0 magic u32 "KRSP" | 4 version u8 | 5 kind u8 | 6 flags u16 | 8 extent_index u32
//! 12 first_lba u64 | 20 sector_size u16 | 22 reserved u16 | 24 payload_length u32
//! 28 reserved u32 | 32 digest [u8; 32]
//! ```

use std::fmt;

pub const HEADER_LEN: usize = 64;
pub const MAGIC: u32 = 0x4B52_5350;
pub const PROTOCOL_VERSION: u8 = 1;
/// Upper bound on any single payload: a hostile length can never make us allocate more.
pub const MAX_PAYLOAD: u32 = 8 * 1024 * 1024;
/// Sector sizes accepted on `ExtentData` frames (Mode 1, Mode 2 formless, CD-DA/raw, raw + 96 B subchannel).
pub const SECTOR_SIZES: [u16; 4] = [2048, 2336, 2352, 2448];

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
#[repr(u8)]
pub enum FrameKind {
    BitmapQuery = 1,
    BitmapReply = 2,
    ExtentData = 3,
    ExtentAck = 4,
    ExtentReject = 5,
    Credit = 6,
    Telemetry = 7,
    Control = 8,
    ManifestMismatch = 9,
    /// Contract v1.1 proposal (not yet in the Swift client): carries the manifest's leaf digests
    /// so a node can verify extents. See `manifest::ManifestOffer`.
    ManifestOffer = 10,
}

impl FrameKind {
    #[must_use]
    pub fn from_u8(value: u8) -> Option<Self> {
        Some(match value {
            1 => Self::BitmapQuery,
            2 => Self::BitmapReply,
            3 => Self::ExtentData,
            4 => Self::ExtentAck,
            5 => Self::ExtentReject,
            6 => Self::Credit,
            7 => Self::Telemetry,
            8 => Self::Control,
            9 => Self::ManifestMismatch,
            10 => Self::ManifestOffer,
            _ => return None,
        })
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum WireError {
    BadMagic,
    UnsupportedVersion(u8),
    UnknownKind(u8),
    PayloadTooLarge(u32),
    MalformedExtentFrame,
    Truncated,
}

impl fmt::Display for WireError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::BadMagic => write!(f, "bad magic: stream is not KRSP or lost alignment"),
            Self::UnsupportedVersion(v) => write!(f, "unsupported KRSP version {v}"),
            Self::UnknownKind(k) => write!(f, "unknown frame kind {k}"),
            Self::PayloadTooLarge(n) => write!(f, "payload length {n} exceeds {MAX_PAYLOAD}"),
            Self::MalformedExtentFrame => write!(f, "extent payload is not whole sectors of a supported size"),
            Self::Truncated => write!(f, "fewer than {HEADER_LEN} bytes"),
        }
    }
}

impl std::error::Error for WireError {}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FrameHeader {
    pub kind: FrameKind,
    pub flags: u16,
    pub extent_index: u32,
    pub first_lba: u64,
    pub sector_size: u16,
    pub payload_length: u32,
    pub digest: [u8; 32],
}

impl FrameHeader {
    #[must_use]
    pub fn new(kind: FrameKind) -> Self {
        Self { kind, flags: 0, extent_index: 0, first_lba: 0, sector_size: 0, payload_length: 0, digest: [0; 32] }
    }

    #[must_use]
    pub fn encode(&self) -> [u8; HEADER_LEN] {
        let mut out = [0u8; HEADER_LEN];
        let fields: [(usize, &[u8]); 9] = [
            (0, &MAGIC.to_be_bytes()),
            (4, &[PROTOCOL_VERSION]),
            (5, &[self.kind as u8]),
            (6, &self.flags.to_be_bytes()),
            (8, &self.extent_index.to_be_bytes()),
            (12, &self.first_lba.to_be_bytes()),
            (20, &self.sector_size.to_be_bytes()),
            (24, &self.payload_length.to_be_bytes()),
            (32, &self.digest),
        ];
        for (offset, bytes) in fields {
            if let Some(dst) = out.get_mut(offset..offset + bytes.len()) {
                dst.copy_from_slice(bytes);
            }
        }
        out
    }

    /// Decodes the first 64 bytes of `bytes`. Reserved fields are ignored, exactly like Swift.
    pub fn decode(bytes: &[u8]) -> Result<Self, WireError> {
        let h: &[u8; HEADER_LEN] =
            bytes.get(..HEADER_LEN).and_then(|s| s.try_into().ok()).ok_or(WireError::Truncated)?;
        let [
            m0,
            m1,
            m2,
            m3,
            version,
            kind_byte,
            f0,
            f1,
            i0,
            i1,
            i2,
            i3,
            l0,
            l1,
            l2,
            l3,
            l4,
            l5,
            l6,
            l7,
            s0,
            s1,
            _,
            _,
            p0,
            p1,
            p2,
            p3,
            ..,
        ] = *h;
        if u32::from_be_bytes([m0, m1, m2, m3]) != MAGIC {
            return Err(WireError::BadMagic);
        }
        if version != PROTOCOL_VERSION {
            return Err(WireError::UnsupportedVersion(version));
        }
        let kind = FrameKind::from_u8(kind_byte).ok_or(WireError::UnknownKind(kind_byte))?;
        let payload_length = u32::from_be_bytes([p0, p1, p2, p3]);
        if payload_length > MAX_PAYLOAD {
            return Err(WireError::PayloadTooLarge(payload_length));
        }
        let mut digest = [0u8; 32];
        digest.copy_from_slice(h.get(32..64).ok_or(WireError::Truncated)?);
        let header = Self {
            kind,
            flags: u16::from_be_bytes([f0, f1]),
            extent_index: u32::from_be_bytes([i0, i1, i2, i3]),
            first_lba: u64::from_be_bytes([l0, l1, l2, l3, l4, l5, l6, l7]),
            sector_size: u16::from_be_bytes([s0, s1]),
            payload_length,
            digest,
        };
        if kind == FrameKind::ExtentData
            && (!SECTOR_SIZES.contains(&header.sector_size)
                || payload_length == 0
                || !payload_length.is_multiple_of(u32::from(header.sector_size)))
        {
            return Err(WireError::MalformedExtentFrame);
        }
        Ok(header)
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Frame {
    pub header: FrameHeader,
    pub payload: Vec<u8>,
}

impl Frame {
    /// Builds a frame and sets `payload_length` from the payload. A payload over `MAX_PAYLOAD`
    /// produces a header every receiver refuses, so callers must not build one.
    #[must_use]
    pub fn new(mut header: FrameHeader, payload: Vec<u8>) -> Self {
        header.payload_length = u32::try_from(payload.len()).unwrap_or(u32::MAX);
        Self { header, payload }
    }

    #[must_use]
    pub fn signal(kind: FrameKind, extent_index: u32) -> Self {
        let mut header = FrameHeader::new(kind);
        header.extent_index = extent_index;
        Self::new(header, Vec::new())
    }

    /// Header + payload in one buffer (tests and small control frames). Production sends the header
    /// and the payload as two writes so a 4 MiB extent is never copied to join them.
    #[must_use]
    pub fn encode(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(HEADER_LEN + self.payload.len());
        out.extend_from_slice(&self.header.encode());
        out.extend_from_slice(&self.payload);
        out
    }
}

/// Payloads up to this size get their exact buffer up front; larger ones grow as bytes arrive, so
/// a header that announces 8 MiB and then stalls costs 64 KiB, not 8 MiB.
const EAGER_PAYLOAD: usize = 64 * 1024;

/// Reassembles frames from arbitrary fragments (one byte at a time is fine).
///
/// Bytes are copied once, straight into the payload buffer of the frame they belong to, and that
/// buffer is handed out as `Frame::payload` (no staging buffer, no second copy, no `drain`
/// shuffling the tail of the stream). Memory is bounded: at most one header (64 B), one payload
/// being filled (never more capacity than its `payload_length`) and one spare buffer kept by
/// [`FrameDecoder::recycle`].
#[derive(Debug, Default)]
pub struct FrameDecoder {
    /// Bytes of the next header, while fewer than `HEADER_LEN` have arrived.
    header: Vec<u8>,
    /// The frame whose payload is being filled.
    partial: Option<(FrameHeader, Vec<u8>)>,
    /// A large payload buffer given back by the caller, reused for the next large frame.
    spare: Option<Vec<u8>>,
}

impl FrameDecoder {
    #[must_use]
    pub fn new() -> Self {
        Self::default()
    }

    /// Heap bytes the decoder holds: the header bytes, the payload being filled and the spare.
    #[must_use]
    pub fn buffered_capacity(&self) -> usize {
        self.header.capacity()
            + self.partial.as_ref().map_or(0, |(_, p)| p.capacity())
            + self.spare.as_ref().map_or(0, Vec::capacity)
    }

    /// Bytes received that are not yet part of a returned frame.
    #[must_use]
    pub fn buffered_len(&self) -> usize {
        self.header.len() + self.partial.as_ref().map_or(0, |(_, p)| p.len())
    }

    /// Gives a returned frame's payload back for reuse by the next large frame (an extent), so a
    /// steady upload allocates no new payload buffers. Small buffers are simply dropped.
    pub fn recycle(&mut self, mut payload: Vec<u8>) {
        let capacity = payload.capacity();
        if capacity <= EAGER_PAYLOAD || capacity > MAX_PAYLOAD as usize {
            return;
        }
        if self.spare.as_ref().is_none_or(|s| s.capacity() < capacity) {
            payload.clear();
            self.spare = Some(payload);
        }
    }

    /// Returns the spare buffer (and an idle header buffer) to the allocator. Call when the
    /// connection goes quiet; a payload half-received is kept.
    pub fn release_spare_buffers(&mut self) {
        self.spare = None;
        if self.header.is_empty() {
            self.header = Vec::new();
        }
    }

    /// Returns every complete frame. An error means the stream can no longer be re-synchronised:
    /// drop the connection and resume from the node's bitmap.
    pub fn push(&mut self, mut bytes: &[u8]) -> Result<Vec<Frame>, WireError> {
        let mut frames = Vec::new();
        loop {
            if let Some((header, payload)) = self.partial.as_mut() {
                let total = header.payload_length as usize;
                let (take, rest) = bytes.split_at(total.saturating_sub(payload.len()).min(bytes.len()));
                reserve_within(payload, take.len(), total);
                payload.extend_from_slice(take);
                bytes = rest;
                if payload.len() < total {
                    break;
                }
                if let Some((header, payload)) = self.partial.take() {
                    frames.push(Frame { header, payload });
                }
                continue;
            }
            if bytes.is_empty() {
                break;
            }
            let header = if self.header.is_empty() && bytes.len() >= HEADER_LEN {
                // The common case: the whole header is in this read, decode it in place.
                let header = FrameHeader::decode(bytes)?;
                bytes = bytes.get(HEADER_LEN..).unwrap_or_default();
                header
            } else {
                let (take, rest) = bytes.split_at((HEADER_LEN - self.header.len()).min(bytes.len()));
                self.header.extend_from_slice(take);
                bytes = rest;
                if self.header.len() < HEADER_LEN {
                    break;
                }
                let header = FrameHeader::decode(&self.header)?;
                self.header.clear();
                header
            };
            let payload = self.payload_buffer(header.payload_length as usize);
            self.partial = Some((header, payload));
        }
        Ok(frames)
    }

    pub fn reset(&mut self) {
        self.header.clear();
        if let Some((_, payload)) = self.partial.take() {
            self.recycle(payload);
        }
    }

    fn payload_buffer(&mut self, len: usize) -> Vec<u8> {
        if len <= EAGER_PAYLOAD {
            return Vec::with_capacity(len);
        }
        match self.spare.take() {
            Some(spare) if spare.capacity() >= len => spare,
            other => {
                self.spare = other;
                Vec::with_capacity(EAGER_PAYLOAD)
            }
        }
    }
}

/// Makes room for `incoming` more bytes, doubling as a `Vec` would but never past `total`, so a
/// finished payload has exactly the capacity its frame announced.
fn reserve_within(payload: &mut Vec<u8>, incoming: usize, total: usize) {
    if payload.capacity() - payload.len() >= incoming {
        return;
    }
    let target = total.min(payload.capacity().saturating_mul(2).max(payload.len() + incoming));
    payload.reserve_exact(target - payload.len());
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::indexing_slicing, clippy::cast_possible_truncation)]
mod tests {
    use super::*;

    fn frame(kind: FrameKind, len: usize, seed: u8) -> Frame {
        let mut header = FrameHeader::new(kind);
        if kind == FrameKind::ExtentData {
            header.sector_size = 2048;
        }
        Frame::new(header, (0..len).map(|i| (i as u8).wrapping_mul(31).wrapping_add(seed)).collect())
    }

    fn stream(frames: &[Frame]) -> Vec<u8> {
        frames.iter().flat_map(Frame::encode).collect()
    }

    #[test]
    fn any_fragmentation_yields_the_same_frames() {
        let frames = vec![
            frame(FrameKind::Control, 0, 1),
            frame(FrameKind::Control, 300, 2),
            frame(FrameKind::ExtentData, 40 * 2048, 3),
            frame(FrameKind::ExtentAck, 0, 4),
            frame(FrameKind::ExtentData, 2048, 5),
        ];
        let bytes = stream(&frames);
        for piece in [1, 7, 63, 64, 65, 1000, 4096, 65_536, bytes.len()] {
            let mut decoder = FrameDecoder::new();
            let mut out = Vec::new();
            for chunk in bytes.chunks(piece) {
                out.extend(decoder.push(chunk).unwrap());
            }
            assert_eq!(out, frames, "pieces of {piece} bytes");
            assert_eq!(decoder.buffered_len(), 0);
        }
    }

    #[test]
    fn a_payload_is_filled_in_place_with_no_slack() {
        // A 4 MiB extent arriving in 64 KiB reads, as the reader thread delivers it.
        let extent = frame(FrameKind::ExtentData, 2048 * 2048, 9);
        let bytes = extent.encode();
        let mut decoder = FrameDecoder::new();
        let mut peak = 0;
        let mut out = Vec::new();
        for chunk in bytes.chunks(64 * 1024) {
            out.extend(decoder.push(chunk).unwrap());
            peak = peak.max(decoder.buffered_capacity());
        }
        assert_eq!(out.len(), 1);
        // The payload never holds more than the frame announced (the old staging buffer grew to
        // 8 MiB by doubling and then copied the payload out, 12 MiB at the peak).
        assert_eq!(out[0].payload.capacity(), 2048 * 2048);
        assert!(peak <= HEADER_LEN + 2048 * 2048, "peak {peak}");
        assert_eq!(out[0], extent);
    }

    #[test]
    fn a_stalled_header_does_not_reserve_its_announced_length() {
        let mut header = FrameHeader::new(FrameKind::Control);
        header.payload_length = MAX_PAYLOAD;
        let mut decoder = FrameDecoder::new();
        assert!(decoder.push(&header.encode()).unwrap().is_empty());
        assert!(decoder.buffered_capacity() <= HEADER_LEN + EAGER_PAYLOAD);
        assert!(decoder.push(&[0; 100]).unwrap().is_empty());
        assert!(decoder.buffered_capacity() <= HEADER_LEN + EAGER_PAYLOAD);
    }

    #[test]
    fn a_recycled_payload_carries_the_next_extent() {
        let first = frame(FrameKind::ExtentData, 1024 * 2048, 1);
        let second = frame(FrameKind::ExtentData, 1024 * 2048, 2);
        let mut decoder = FrameDecoder::new();
        let got = decoder.push(&first.encode()).unwrap().pop().unwrap();
        let address = got.payload.as_ptr();
        decoder.recycle(got.payload);
        let again = decoder.push(&second.encode()).unwrap().pop().unwrap();
        assert_eq!(again.payload.as_ptr(), address, "the spare buffer was reused");
        assert_eq!(again, second);
        decoder.release_spare_buffers();
        assert_eq!(decoder.buffered_capacity(), 0);
    }

    #[test]
    fn errors_still_stop_the_stream() {
        let mut decoder = FrameDecoder::new();
        assert_eq!(decoder.push(&[0u8; HEADER_LEN]), Err(WireError::BadMagic));
        let mut decoder = FrameDecoder::new();
        let mut bad = FrameHeader::new(FrameKind::Control).encode();
        bad[24..28].copy_from_slice(&(MAX_PAYLOAD + 1).to_be_bytes());
        for b in &bad[..HEADER_LEN - 1] {
            assert!(decoder.push(&[*b]).unwrap().is_empty());
        }
        assert_eq!(decoder.push(&bad[HEADER_LEN - 1..]), Err(WireError::PayloadTooLarge(MAX_PAYLOAD + 1)));
    }
}
