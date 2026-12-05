//! Shared by the end-to-end tests: a stand-in for the binary's crypto, a server on a real TCP
//! socket with the simulated backend, and a client that speaks the protocol to it.
#![allow(
    clippy::unwrap_used,
    clippy::expect_used,
    clippy::indexing_slicing,
    clippy::cast_possible_truncation,
    clippy::panic
)]

use krsp::control::Control;
use krsp::frame::{Frame, FrameDecoder, FrameKind};
use krsp::identity::{CLIENT_ROLE, SERVER_ROLE, session_proof_message};
use krsp::manifest::TransferManifest;
use krsp::pairing::{PairingHello, commitment, derive, transcript_salt, transcript_signature_message};
use krsp::pipeline::{SenderPhase, UploadSender};
use krsp::sha256::Sha256;
use server_core::clients::ClientStore;
use server_core::config::{BackendKind, Config};
use server_core::jobs::JobManager;
use server_core::pairing_window::PairingWindow;
use server_core::testutil::TempDir;
use server_core::{
    Ephemeral, NodeCrypto, Peer, PlainTransport, ServerContext, Session, serve_connection, spawn_reader,
};
use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

// MARK: - Stand-in crypto (structure only; the binary uses ring)

pub fn fake_sign(public: &[u8; 32], message: &[u8]) -> [u8; 64] {
    let a = Sha256::digest(&[b"sig-a", public, message]);
    let b = Sha256::digest(&[b"sig-b", public, message]);
    let mut out = [0u8; 64];
    out[..32].copy_from_slice(&a);
    out[32..].copy_from_slice(&b);
    out
}

#[derive(Debug)]
pub struct FakeCrypto {
    pub public: [u8; 32],
}

#[derive(Debug)]
pub struct FakeEphemeral([u8; 32]);

impl Ephemeral for FakeEphemeral {
    fn public(&self) -> [u8; 32] {
        self.0
    }
    fn agree(self: Box<Self>, peer: &[u8; 32]) -> Option<[u8; 32]> {
        Some(fake_shared(&self.0, peer))
    }
}

/// Symmetric in its arguments, like a real DH result.
pub fn fake_shared(a: &[u8; 32], b: &[u8; 32]) -> [u8; 32] {
    let (lo, hi) = if a < b { (a, b) } else { (b, a) };
    Sha256::digest(&[b"dh", lo, hi])
}

impl NodeCrypto for FakeCrypto {
    fn identity_public_key(&self) -> [u8; 32] {
        self.public
    }
    fn sign(&self, message: &[u8]) -> [u8; 64] {
        fake_sign(&self.public, message)
    }
    fn verify(&self, public: &[u8; 32], message: &[u8], signature: &[u8; 64]) -> bool {
        fake_sign(public, message) == *signature
    }
    fn new_ephemeral(&self) -> Box<dyn Ephemeral> {
        Box::new(FakeEphemeral([0xE5; 32]))
    }
    fn random_nonce(&self) -> Option<[u8; 16]> {
        Some([0x16; 16])
    }
}

// MARK: - Harness

pub const NODE_KEY: [u8; 32] = [0xAA; 32];

pub struct Harness {
    pub _tmp: TempDir,
    pub addr: std::net::SocketAddr,
    pub ctx: Arc<ServerContext>,
    /// The TLS pin + exporter the "TLS layer" reports for the next accepted connection.
    pub next_peer: Arc<Mutex<([u8; 32], [u8; 32])>>,
}

pub fn start_server() -> Harness {
    let tmp = TempDir::new("e2e");
    let mut config = Config::defaults(tmp.path());
    config.backend = BackendKind::Simulate;
    config.simulate_drives = 2;
    config.simulate_seconds = 1;
    config.min_free_bytes = 0;
    let backend = server_core::backend::from_config(&config);
    let jobs = JobManager::new(config, backend).unwrap();
    jobs.start_workers();
    let (clients, _) = ClientStore::load(tmp.path());
    let ctx = Arc::new(ServerContext {
        jobs,
        clients,
        crypto: Box::new(FakeCrypto { public: NODE_KEY }),
        pairing: PairingWindow::new(tmp.path()),
        pairing_busy: Mutex::new(false),
        server_name: "Test Burner".into(),
        node_id: krsp::identity::node_id(&NODE_KEY),
    });
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    let next_peer = Arc::new(Mutex::new(([0u8; 32], [0u8; 32])));
    let (c, np) = (Arc::clone(&ctx), Arc::clone(&next_peer));
    std::thread::spawn(move || {
        for stream in listener.incoming() {
            let stream = stream.unwrap();
            let (tls_pin, exporter) = *np.lock().unwrap();
            let ctx = Arc::clone(&c);
            std::thread::spawn(move || {
                let incoming = spawn_reader(stream.try_clone().unwrap());
                let peer = Peer { tls_pin, exporter, address: "test".into() };
                let (session, first) = Session::start(ctx, peer);
                let mut transport = PlainTransport(stream.try_clone().unwrap());
                let _ = serve_connection(&mut transport, &incoming, session, &first, Duration::from_secs(30));
                let _ = stream.shutdown(std::net::Shutdown::Both);
            });
        }
    });
    Harness { _tmp: tmp, addr, ctx, next_peer }
}

pub struct Client {
    pub stream: TcpStream,
    pub decoder: FrameDecoder,
    pub inbox: Vec<Frame>,
}

impl Client {
    pub fn connect(h: &Harness, tls_pin: [u8; 32], exporter: [u8; 32]) -> Self {
        *h.next_peer.lock().unwrap() = (tls_pin, exporter);
        let stream = TcpStream::connect(h.addr).unwrap();
        stream.set_read_timeout(Some(Duration::from_millis(50))).unwrap();
        // Give the accept thread time to read `next_peer` before another connect changes it.
        std::thread::sleep(Duration::from_millis(50));
        Self { stream, decoder: FrameDecoder::new(), inbox: Vec::new() }
    }

    pub fn send(&mut self, frames: &[Frame]) {
        for f in frames {
            self.stream.write_all(&f.encode()).unwrap();
        }
    }

    pub fn send_control(&mut self, c: Control) {
        self.send(&[c.to_frame()]);
    }

    pub fn pump(&mut self) -> bool {
        let mut buf = [0u8; 65536];
        match self.stream.read(&mut buf) {
            Ok(0) => false,
            Ok(n) => {
                self.inbox.extend(self.decoder.push(&buf[..n]).unwrap());
                true
            }
            Err(_) => true,
        }
    }

    /// Waits for (and removes) the first frame matching `pred`.
    pub fn expect(&mut self, what: &str, pred: impl Fn(&Frame) -> bool) -> Frame {
        let deadline = Instant::now() + Duration::from_secs(20);
        loop {
            if let Some(i) = self.inbox.iter().position(&pred) {
                return self.inbox.remove(i);
            }
            assert!(
                Instant::now() < deadline,
                "timed out waiting for {what}; inbox: {:?}",
                self.inbox
                    .iter()
                    .map(|f| Control::from_frame(f)
                        .map(|c| c.wire_name().to_owned())
                        .unwrap_or_else(|_| format!("{:?}", f.header.kind)))
                    .collect::<Vec<_>>()
            );
            if !self.pump() {
                assert!(self.inbox.iter().any(&pred), "connection closed while waiting for {what}");
            }
        }
    }

    pub fn expect_control(&mut self, what: &str, pred: impl Fn(&Control) -> bool) -> Control {
        let f = self.expect(what, |f| Control::from_frame(f).is_ok_and(|c| pred(&c)));
        Control::from_frame(&f).unwrap()
    }

    pub fn is_closed_by_server(&mut self) -> bool {
        let deadline = Instant::now() + Duration::from_secs(5);
        while Instant::now() < deadline {
            if !self.pump() {
                return true;
            }
        }
        false
    }
}

/// Pairs a Mac with identity `identity` and TLS pin `pin`; `operator_accepts` is the server-side answer.
pub fn pair(h: &Harness, identity: [u8; 32], pin: [u8; 32], operator_accepts: bool) -> Control {
    pair_signed_by(h, identity, identity, pin, operator_accepts)
}

/// Like [`pair`], but the transcript signature is made with `signer` while the hello claims
/// `identity` (a Mac pretending to be another one when they differ).
pub fn pair_signed_by(
    h: &Harness,
    identity: [u8; 32],
    signer: [u8; 32],
    pin: [u8; 32],
    operator_accepts: bool,
) -> Control {
    let window = PairingWindow::new(&h.ctx.jobs.config.state_dir);
    window.open(Duration::from_secs(60)).unwrap();
    let (seen_tx, seen_rx) = std::sync::mpsc::channel();
    let operator = std::thread::spawn(move || {
        let (code, device) = window.wait_request(Duration::from_secs(10)).expect("no pairing request");
        let _ = seen_tx.send(());
        window.decide(operator_accepts).unwrap();
        let result = window.wait_result(Duration::from_secs(10));
        window.close();
        (code, device, result)
    });

    let exporter = [1; 32];
    let mut c = Client::connect(h, pin, exporter);
    c.send_control(Control::PairStart { device_name: "Studio Mac".into() });
    let server_commit = match c.expect_control("pairCommit", |m| matches!(m, Control::PairCommit { .. })) {
        Control::PairCommit { commitment } => commitment,
        _ => unreachable!(),
    };
    let my_ephemeral = [0x42; 32];
    let mine = PairingHello { identity_key: identity, ephemeral_key: my_ephemeral, nonce: [7; 16] };
    c.send_control(Control::PairHello { hello: mine.encode(), signature: None });
    let (theirs, server_signature) = match c.expect_control("pairHello", |m| matches!(m, Control::PairHello { .. })) {
        Control::PairHello { hello, signature } => (PairingHello::decode(&hello), signature.expect("server signs")),
        _ => unreachable!(),
    };
    assert_eq!(commitment(&theirs), server_commit, "server must honor its commitment");
    assert_eq!(theirs.identity_key, NODE_KEY);
    let transcript = transcript_salt(&exporter, &mine, &theirs);
    assert_eq!(
        server_signature,
        fake_sign(&NODE_KEY, &transcript_signature_message(&transcript, SERVER_ROLE)),
        "the server signs this session's transcript with its identity"
    );
    let my_code = derive(&fake_shared(&my_ephemeral, &theirs.ephemeral_key), &transcript).code;
    // The operator has the code on screen before this Mac answers.
    seen_rx.recv_timeout(Duration::from_secs(10)).expect("the operator never saw the code");
    let proof = fake_sign(&signer, &transcript_signature_message(&transcript, CLIENT_ROLE));
    c.send_control(Control::PairConfirm { accepted: true, signature: Some(proof) });
    let result =
        c.expect_control("pairResult or refusal", |m| matches!(m, Control::PairResult { .. } | Control::Error { .. }));
    if identity != signer {
        // The operator's answer, whatever it is, comes too late: the refusal stands.
        let (_, _, outcome) = operator.join().unwrap();
        assert!(outcome.is_some_and(|o| o.contains("could not prove its identity key")), "operator is told why");
        return result;
    }
    let (operator_code, device, outcome) = operator.join().unwrap();
    assert_eq!(operator_code, my_code, "both screens must show the same code");
    assert_eq!(device, "Studio Mac");
    assert!(outcome.is_some());
    result
}

pub fn authenticate(h: &Harness, identity: [u8; 32], pin: [u8; 32], exporter: [u8; 32]) -> Client {
    let mut c = Client::connect(h, pin, exporter);
    let server_auth = c.expect_control("server auth", |m| matches!(m, Control::Auth { .. }));
    let Control::Auth { identity_key, signature } = server_auth else { unreachable!() };
    assert_eq!(identity_key, NODE_KEY);
    assert_eq!(signature, fake_sign(&NODE_KEY, &session_proof_message(&exporter, SERVER_ROLE)));
    c.send_control(Control::Auth {
        identity_key: identity,
        signature: fake_sign(&identity, &session_proof_message(&exporter, CLIENT_ROLE)),
    });
    c.send_control(Control::Hello { app: "Krouton test".into(), device_name: "Studio Mac".into() });
    c
}

pub fn test_image() -> Vec<u8> {
    (0..600usize * 2048).map(|i| ((i * 13) ^ (i >> 10)) as u8).collect()
}

/// Uploads until `stop_after` extents are acked (or completion); returns the sender.
pub fn upload(c: &mut Client, image: &[u8], manifest: &TransferManifest, stop_after: Option<usize>) -> UploadSender {
    let mut sender = UploadSender::new(manifest.clone(), 4);
    let first = sender.connect();
    c.send(&first);
    let extent = |i: usize| {
        let r = manifest.byte_range(i);
        image[r.start as usize..r.end as usize].to_vec()
    };
    let deadline = Instant::now() + Duration::from_secs(30);
    while !matches!(sender.phase(), SenderPhase::Complete) {
        assert!(Instant::now() < deadline, "upload stalled in {:?}", sender.phase());
        if stop_after.is_some_and(|n| sender.acknowledged().committed_count() >= n) {
            return sender;
        }
        c.pump();
        let pipeline: Vec<Frame> = {
            let (keep, take): (Vec<Frame>, Vec<Frame>) = c
                .inbox
                .drain(..)
                .partition(|f| f.header.kind == FrameKind::Control || f.header.kind == FrameKind::Telemetry);
            c.inbox = keep;
            take
        };
        let bytes: Vec<u8> = pipeline.iter().flat_map(Frame::encode).collect();
        if !bytes.is_empty() {
            let out = sender.receive(&bytes, extent).unwrap();
            c.send(&out);
        }
        if let Some(err) = c.inbox.iter().find_map(|f| match Control::from_frame(f) {
            Ok(Control::Error { message, .. }) => Some(message),
            _ => None,
        }) {
            panic!("server error during upload: {err}");
        }
    }
    sender
}
