//! Burn progress samples, sent in `Telemetry` (kind 7) frames (see [`TelemetrySample::to_frame`]).
//!
//! The server's drive workers send a [`TelemetrySample`] while a job burns. The Rust field names
//! differ from the wire keys in two places: `phase` is sent as `state` and the frame's job id as
//! `batchId` (the Swift `SpoolTelemetryPacket` names).
//!
//! [`TelemetryConflator`] keeps the newest sample per drive between sends and never lets a late
//! progress sample overwrite a terminal state. Nothing in the server uses the conflator yet.

use crate::frame::{Frame, FrameHeader, FrameKind};
use crate::json::Value;
use std::collections::HashMap;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TelemetryPhase {
    Idle,
    Preheating,
    BurningProgress,
    VerifyingSectors,
    BurnCompleted,
    BurnFailed,
    /// Sent as `"CANCELLED"`: the wire string keeps its original spelling.
    Canceled,
}

impl TelemetryPhase {
    /// The exact strings the Swift `SpoolTelemetryPhase` enum encodes.
    #[must_use]
    pub fn wire_name(self) -> &'static str {
        match self {
            Self::Idle => "IDLE",
            Self::Preheating => "PREHEATING",
            Self::BurningProgress => "BURNING_PROGRESS",
            Self::VerifyingSectors => "VERIFYING_SECTORS",
            Self::BurnCompleted => "BURN_COMPLETED",
            Self::BurnFailed => "BURN_FAILED",
            Self::Canceled => "CANCELLED",
        }
    }

    #[must_use]
    pub fn is_terminal(self) -> bool {
        matches!(self, Self::BurnCompleted | Self::BurnFailed | Self::Canceled)
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct TelemetrySample {
    pub drive_id: String,
    pub phase: TelemetryPhase,
    pub fraction: f64,
    pub current_lba: u64,
    pub total_lba: u64,
    pub effective_speed_x: f64,
    pub fifo_fill: f64,
    pub drive_buffer_fill: f64,
}

impl TelemetrySample {
    /// Encodes a live burn sample as the Swift `SpoolTelemetryPacket` JSON (default `Codable` keys).
    #[must_use]
    pub fn to_frame(&self, job: &str, eta_seconds: Option<u64>) -> Frame {
        let value = Value::object([
            ("batchId", job.into()),
            ("driveId", self.drive_id.as_str().into()),
            ("state", self.phase.wire_name().into()),
            ("fraction", self.fraction.into()),
            ("currentLba", self.current_lba.into()),
            ("totalLba", self.total_lba.into()),
            ("effectiveSpeedX", self.effective_speed_x.into()),
            ("fifoFill", self.fifo_fill.into()),
            ("driveBufferFill", self.drive_buffer_fill.into()),
            ("c2Errors", 0u32.into()),
            ("etaSeconds", eta_seconds.unwrap_or(0).into()),
        ]);
        Frame::new(FrameHeader::new(FrameKind::Telemetry), value.to_json().into_bytes())
    }
}

#[derive(Debug, Default)]
pub struct TelemetryConflator {
    latest: HashMap<String, TelemetrySample>,
    order: Vec<String>,
}

impl TelemetryConflator {
    #[must_use]
    pub fn new() -> Self {
        Self::default()
    }

    pub fn offer(&mut self, sample: TelemetrySample) {
        match self.latest.get(&sample.drive_id) {
            Some(existing) if existing.phase.is_terminal() && !sample.phase.is_terminal() => return,
            Some(_) => {}
            None => self.order.push(sample.drive_id.clone()),
        }
        self.latest.insert(sample.drive_id.clone(), sample);
    }

    /// One sample per drive, in first-seen order; empties the conflator (memory returns to zero).
    pub fn drain(&mut self) -> Vec<TelemetrySample> {
        let order = std::mem::take(&mut self.order);
        let pending = order.iter().filter_map(|id| self.latest.remove(id)).collect();
        self.latest = HashMap::new();
        pending
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod tests {
    use super::*;

    #[test]
    fn telemetry_matches_swift_packet_keys() {
        let sample = TelemetrySample {
            drive_id: "drive-1".into(),
            phase: TelemetryPhase::BurningProgress,
            fraction: 0.5,
            current_lba: 10,
            total_lba: 20,
            effective_speed_x: 8.0,
            fifo_fill: 1.0,
            drive_buffer_fill: 0.75,
        };
        let frame = sample.to_frame("J", Some(30));
        assert_eq!(frame.header.kind, FrameKind::Telemetry);
        assert_eq!(
            String::from_utf8(frame.payload).unwrap(),
            r#"{"batchId":"J","driveId":"drive-1","state":"BURNING_PROGRESS","fraction":0.5,"currentLba":10,"totalLba":20,"effectiveSpeedX":8,"fifoFill":1,"driveBufferFill":0.75,"c2Errors":0,"etaSeconds":30}"#
        );
    }
}
