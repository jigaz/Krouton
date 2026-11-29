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
//! tests). [`drive_connection`] decodes them into `krsp` frames and feeds them to a [`Session`],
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
//! | [`fsutil`] | free-space queries |

pub mod backend;
pub mod clients;
pub mod config;
pub mod disc;
pub mod extract;
pub mod fsutil;
pub mod jobs;
pub mod pairing_window;
pub mod session;
pub mod store;
#[doc(hidden)]
pub mod testutil;
pub mod x509;

pub use session::{Ephemeral, NodeCrypto, Peer, ServerContext, Session};

use krsp::frame::{Frame, FrameDecoder};
use std::io::{self, Read, Write};
use std::time::{Duration, Instant};

/// Writes one log line to stderr (systemd's journal, launchd's log file or the Windows task's
/// log), with control characters escaped so a client-chosen name cannot forge log lines.
pub fn log(message: &str) {
    let mut clean = String::with_capacity(message.len());
    for c in message.chars() {
        if c.is_control() {
            clean.extend(c.escape_default());
        } else {
            clean.push(c);
        }
    }
    eprintln!("{} {clean}", timestamp(pairing_window::unix_now()));
}

/// `YYYY-MM-DDTHH:MM:SSZ` from Unix seconds (proleptic Gregorian, no time-zone database needed).
#[must_use]
pub fn timestamp(secs: u64) -> String {
    let days = i64::try_from(secs / 86_400).unwrap_or(0);
    let rem = secs % 86_400;
    // Howard Hinnant's civil-from-days.
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let y = yoe + era * 400 + i64::from(m <= 2);
    format!("{y:04}-{m:02}-{d:02}T{:02}:{:02}:{:02}Z", rem / 3600, rem % 3600 / 60, rem % 60)
}

/// Owner-only permissions for keys and pairing files (Unix). On Windows the installer puts the
/// state directory under an ACL that only SYSTEM and Administrators can read.
pub fn secure_permissions(path: &std::path::Path) {
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let mode = if path.is_dir() { 0o700 } else { 0o600 };
        let _ = std::fs::set_permissions(path, std::fs::Permissions::from_mode(mode));
    }
    #[cfg(not(unix))]
    let _ = path;
}

/// The connection's byte layer: TLS in the binary, plain TCP in tests.
pub trait Transport {
    /// Turns bytes read from the socket into application bytes (decrypting, for TLS), appended to
    /// `plaintext`, a buffer the caller reuses from one read to the next.
    fn open(&mut self, raw: &[u8], plaintext: &mut Vec<u8>) -> io::Result<()>;
    /// Sends application bytes (encrypting, for TLS) and flushes them to the socket.
    fn send(&mut self, data: &[u8]) -> io::Result<()>;
}

/// Plain TCP, for tests and for tools that terminate TLS elsewhere.
#[derive(Debug)]
pub struct PlainTransport(pub std::net::TcpStream);

impl Transport for PlainTransport {
    fn open(&mut self, raw: &[u8], plaintext: &mut Vec<u8>) -> io::Result<()> {
        plaintext.extend_from_slice(raw);
        Ok(())
    }

    fn send(&mut self, data: &[u8]) -> io::Result<()> {
        self.0.write_all(data)?;
        self.0.flush()
    }
}

// MARK: - Inbox

/// What reaches a connection's thread: bytes from the reader thread, the end of the stream, a
/// read error, or a wake-up because a job event was queued for the session.
#[derive(Debug)]
pub enum Incoming {
    Data(Vec<u8>),
    Closed,
    Failed(io::Error),
    Wake,
}

/// Bytes per socket read.
const READ_CHUNK: usize = 64 * 1024;
/// Reads that may wait for the connection's thread (1 MiB). When the inbox is full the reader
/// stops reading, and TCP flow control slows the sender: a slow spool disk never lets received
/// bytes pile up in memory.
const INBOX_DEPTH: usize = 16;
/// How long a connection must be quiet before its read buffers go back to the allocator.
const REST_AFTER: Duration = Duration::from_secs(2);

/// One connection's inbox: a bounded channel from its reader thread, plus the read buffers the
/// two threads pass back and forth so a steady stream allocates none.
#[derive(Debug)]
pub struct Inbox {
    rx: std::sync::mpsc::Receiver<Incoming>,
    tx: std::sync::mpsc::SyncSender<Incoming>,
    pool: std::sync::Arc<std::sync::Mutex<Vec<Vec<u8>>>>,
}

impl Inbox {
    fn new() -> Self {
        let (tx, rx) = std::sync::mpsc::sync_channel(INBOX_DEPTH);
        Self { rx, tx, pool: std::sync::Arc::default() }
    }

    /// Wakes this connection's thread; used for job events. Never blocks: a full inbox already
    /// means the thread is about to run.
    #[must_use]
    pub fn notifier(&self) -> jobs::Notify {
        let tx = self.tx.clone();
        jobs::Notify::new(move || {
            let _ = tx.try_send(Incoming::Wake);
        })
    }

    fn give_back(&self, buffer: Vec<u8>) {
        give_back(&self.pool, buffer);
    }

    /// Frees the idle read buffers.
    fn rest(&self) {
        if let Ok(mut pool) = self.pool.lock() {
            *pool = Vec::new();
        }
    }
}

fn give_back(pool: &std::sync::Mutex<Vec<Vec<u8>>>, buffer: Vec<u8>) {
    if let Ok(mut pool) = pool.lock()
        && pool.len() < INBOX_DEPTH + 2
    {
        pool.push(buffer);
    }
}

/// Reads `reader` on its own thread with plain blocking reads (no timeouts: on Windows a timed-out
/// receive leaves the socket in an undefined state) and forwards what arrives. The thread ends
/// at end of stream, on an error, or when the inbox is dropped and the socket is shut down.
pub fn spawn_reader<R: Read + Send + 'static>(mut reader: R) -> Inbox {
    let inbox = Inbox::new();
    let (tx, pool) = (inbox.tx.clone(), std::sync::Arc::clone(&inbox.pool));
    // The thread holds a 64 KiB heap buffer and no deep calls: a small stack keeps a 32-bit
    // board's address space free for many connections.
    let spawned = std::thread::Builder::new().name("conn-reader".into()).stack_size(256 * 1024).spawn(move || {
        loop {
            let mut buffer = pool.lock().ok().and_then(|mut p| p.pop()).unwrap_or_default();
            buffer.resize(READ_CHUNK, 0);
            match reader.read(&mut buffer) {
                Ok(0) => {
                    let _ = tx.send(Incoming::Closed);
                    return;
                }
                Ok(n) => {
                    buffer.truncate(n);
                    if tx.send(Incoming::Data(buffer)).is_err() {
                        return;
                    }
                }
                Err(e) if e.kind() == io::ErrorKind::Interrupted => give_back(&pool, buffer),
                Err(e) => {
                    let _ = tx.send(Incoming::Failed(e));
                    return;
                }
            }
        }
    });
    if let Err(e) = spawned {
        log(&format!("could not start a reader thread: {e}"));
        let _ = inbox.tx.try_send(Incoming::Failed(e));
    }
    inbox
}

/// Runs a session until either side closes or the peer is silent for `idle`. Bytes arrive in
/// `inbox` (see [`spawn_reader`]); this thread owns the transport (and so the TLS state), so no
/// lock is needed and the socket is never read with a timeout.
///
/// The thread sleeps until bytes or a job event arrive: an idle connection costs no wake-ups
/// between the app's pings (only a pairing waiting for the operator is polled). After
/// `REST_AFTER` of quiet the read and payload buffers are freed.
pub fn drive_connection<T: Transport>(
    transport: &mut T,
    inbox: &Inbox,
    mut session: Session,
    first: &[Frame],
    idle: Duration,
) -> io::Result<()> {
    send_frames(transport, first)?;
    if session.is_closed() {
        return Ok(());
    }
    session.set_notify(inbox.notifier());
    let mut decoder = FrameDecoder::new();
    let mut plaintext = Vec::new();
    let mut last_heard = Instant::now();
    let mut resting = false;
    loop {
        let quiet = last_heard.elapsed();
        let mut wait = idle.saturating_sub(quiet);
        if let Some(tick) = session.tick_interval() {
            wait = wait.min(tick);
        }
        if !resting {
            wait = wait.min(REST_AFTER.saturating_sub(quiet));
        }
        match inbox.rx.recv_timeout(wait) {
            Ok(Incoming::Data(raw)) => {
                last_heard = Instant::now();
                resting = false;
                plaintext.clear();
                let opened = transport.open(&raw, &mut plaintext);
                inbox.give_back(raw);
                opened?;
                let frames = match decoder.push(&plaintext) {
                    Ok(frames) => frames,
                    Err(e) => {
                        let reply = krsp::control::Control::Error {
                            code: krsp::control::ErrorCode::BadRequest,
                            message: e.to_string(),
                            job: None,
                        };
                        let _ = send_frames(transport, &[reply.to_frame()]);
                        return Err(io::Error::new(io::ErrorKind::InvalidData, e.to_string()));
                    }
                };
                for frame in frames {
                    let out = session.on_frame(&frame);
                    decoder.recycle(frame.payload);
                    send_frames(transport, &out)?;
                    if session.is_closed() {
                        return Ok(());
                    }
                }
            }
            Ok(Incoming::Wake) => {}
            Ok(Incoming::Closed) | Err(std::sync::mpsc::RecvTimeoutError::Disconnected) => return Ok(()),
            Ok(Incoming::Failed(e)) => return Err(e),
            Err(std::sync::mpsc::RecvTimeoutError::Timeout) => {
                if !resting && last_heard.elapsed() >= REST_AFTER {
                    decoder.reclaim_unused_resources();
                    inbox.rest();
                    plaintext = Vec::new();
                    resting = true;
                }
            }
        }
        let out = session.tick();
        send_frames(transport, &out)?;
        if session.is_closed() || last_heard.elapsed() >= idle {
            return Ok(());
        }
    }
}

fn send_frames<T: Transport>(transport: &mut T, frames: &[Frame]) -> io::Result<()> {
    if frames.is_empty() {
        return Ok(());
    }
    let bytes: Vec<u8> = frames.iter().flat_map(Frame::encode).collect();
    transport.send(&bytes)
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod tests {
    use super::*;
    use std::sync::Arc;
    use std::sync::atomic::{AtomicUsize, Ordering};

    /// A peer that always has more to send.
    struct Firehose(Arc<AtomicUsize>);

    impl Read for Firehose {
        fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
            self.0.fetch_add(1, Ordering::SeqCst);
            buf.fill(0x5A);
            Ok(buf.len())
        }
    }

    #[test]
    fn the_reader_stops_when_the_inbox_is_full() {
        let reads = Arc::new(AtomicUsize::new(0));
        let inbox = spawn_reader(Firehose(Arc::clone(&reads)));
        std::thread::sleep(Duration::from_millis(300));
        // INBOX_DEPTH reads queued, one more waiting to be queued: 1 MiB, however fast the peer.
        assert!(reads.load(Ordering::SeqCst) <= INBOX_DEPTH + 1, "{} reads", reads.load(Ordering::SeqCst));
        // Taking reads out (and giving their buffers back) lets it go on, reusing the buffers.
        for _ in 0..4 * INBOX_DEPTH {
            let Ok(Incoming::Data(buffer)) = inbox.rx.recv() else { unreachable!() };
            assert_eq!(buffer.len(), READ_CHUNK);
            inbox.give_back(buffer);
        }
        assert!(reads.load(Ordering::SeqCst) >= 4 * INBOX_DEPTH);
        assert!(inbox.pool.lock().unwrap().len() <= INBOX_DEPTH + 2);
    }

    #[test]
    fn timestamps() {
        assert_eq!(super::timestamp(0), "1970-01-01T00:00:00Z");
        assert_eq!(super::timestamp(1_795_604_719), "2026-11-25T11:05:19Z");
        assert_eq!(super::timestamp(951_782_400), "2000-02-29T00:00:00Z");
    }
}
