#![forbid(unsafe_code)]
//! `server-core`: everything Krouton Server does except TLS and elliptic-curve crypto.
//!
//! Zero third-party dependencies. The binary crate supplies the TLS stream and a [`NodeCrypto`]
//! implementation; everything else (protocol sessions, pairing, staging, queues, burn backends)
//! is here and tested without network or hardware.
//!
//! # How the pieces fit
//!
//! A connection's bytes go through a [`Transport`] (TLS in the binary, [`PlainTransport`] in
//! tests). [`serve_connection`] (in [`connection`]) decodes them into `krsp` frames and feeds them to a [`Session`],
//! the per-connection state machine. The session authenticates the peer against [`clients`],
//! runs pairing with the operator through [`pairing_window`], stages uploads with [`store`], and
//! hands finished jobs to [`jobs`]. The job manager keeps one queue and worker thread per drive,
//! masters folder jobs (via [`extract`] and the backend), and burns through a [`backend`].
//!
//! | Module | Role |
//! |---|---|
//! | [`config`] | `server.conf`: parsing, defaults and the starter file |
//! | [`session`] | one connection's protocol state machine |
//! | [`clients`] | paired Macs (`clients.list`) |
//! | [`pairing_window`] | the files `krouton-server pair` and the service use to agree on a pairing |
//! | [`store`] | durable, resumable staging of one upload |
//! | [`jobs`] | jobs, per-drive queues, workers and the mastering worker |
//! | [`extract`] | unpacks an uploaded folder bundle safely |
//! | [`backend`] | one burn backend per platform, plus `simulate` |
//! | [`disc`] | the built-in ISO 9660 / Joliet / UDF image writer |
//! | [`x509`] | reads the P-256 key out of a certificate, for key pins |
//! | [`connection`] | the per-connection read loop that feeds a [`Session`] |
//! | [`fsutil`] | free space, atomic writes and owner-only permissions |
//! | [`time`] | Unix time and log timestamps |
//! | [`logging`] | the log line format |

pub mod backend;
pub mod clients;
pub mod config;
pub mod connection;
pub mod disc;
pub mod extract;
pub mod fsutil;
pub mod jobs;
pub mod logging;
pub mod pairing_window;
pub mod session;
pub mod store;
#[doc(hidden)]
pub mod testutil;
pub mod time;
pub mod x509;

pub use connection::{Inbox, Incoming, PlainTransport, Transport, serve_connection, spawn_reader};
pub use fsutil::secure_permissions;
pub use logging::log;
pub use session::{Ephemeral, NodeCrypto, Peer, ServerContext, Session};
pub use time::timestamp;
