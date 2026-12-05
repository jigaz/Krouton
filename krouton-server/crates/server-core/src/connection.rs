//! The connection loop: a reader thread fills a bounded [`Inbox`], and the connection's own
//! thread decodes frames, feeds them to its [`Session`] and sends the replies through a
//! [`Transport`].

use crate::jobs;
use crate::log;
use crate::session::Session;
use krsp::frame::{Frame, FrameDecoder};
use std::io::{self, Read, Write};
use std::time::{Duration, Instant};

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
    pub fn waker(&self) -> jobs::Waker {
        let tx = self.tx.clone();
        jobs::Waker::new(move || {
            let _ = tx.try_send(Incoming::Wake);
        })
    }

    fn give_back(&self, buffer: Vec<u8>) {
        return_to_pool(&self.pool, buffer);
    }

    /// Frees the idle read buffers.
    fn release_idle_buffers(&self) {
        if let Ok(mut pool) = self.pool.lock() {
            *pool = Vec::new();
        }
    }
}

fn return_to_pool(pool: &std::sync::Mutex<Vec<Vec<u8>>>, buffer: Vec<u8>) {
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
                Err(e) if e.kind() == io::ErrorKind::Interrupted => return_to_pool(&pool, buffer),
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
pub fn serve_connection<T: Transport>(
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
    session.set_waker(inbox.waker());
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
                    decoder.release_spare_buffers();
                    inbox.release_idle_buffers();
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
}
