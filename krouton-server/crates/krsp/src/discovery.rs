//! How a node is found on the local network: the Bonjour service type, the default port and the
//! TXT record's hints.

use crate::capabilities;
use crate::identity::is_well_formed_node_id;
use std::collections::BTreeMap;

pub const SERVICE_TYPE: &str = "_krouton-spool._tcp";
pub const DEFAULT_PORT: u16 = 7420;

/// Unauthenticated Bonjour hints. Used to group browse results and decide whether to connect,
/// never to make a trust decision: the session's TLS pin proves who the peer is.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TxtHints {
    pub node_id: String,
    pub protocol_version: u8,
    pub capabilities: u32,
}

impl TxtHints {
    #[must_use]
    pub fn to_pairs(&self) -> Vec<(&'static str, String)> {
        vec![
            ("txtvers", "1".to_owned()),
            ("pv", self.protocol_version.to_string()),
            ("id", self.node_id.clone()),
            ("caps", format!("{:x}", self.capabilities)),
        ]
    }

    /// Strict: unknown txtvers, a malformed id or capability bits we don't know are all refused, so
    /// a hostile advertisement cannot smuggle state into the UI.
    #[must_use]
    pub fn parse(pairs: &BTreeMap<String, String>) -> Option<Self> {
        if pairs.get("txtvers").map(String::as_str) != Some("1") {
            return None;
        }
        let protocol_version: u8 = pairs.get("pv")?.parse().ok()?;
        let node_id = pairs.get("id")?.clone();
        let capabilities = u32::from_str_radix(pairs.get("caps")?, 16).ok()?;
        (is_well_formed_node_id(&node_id) && capabilities & !capabilities::KNOWN == 0).then_some(Self {
            node_id,
            protocol_version,
            capabilities,
        })
    }
}
