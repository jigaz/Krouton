//! Real TLS 1.3 end to end: a rustls client with a P-256 client certificate (what Krouton's
//! Keychain identity presents) connects, both sides check key pins, both derive the same
//! exporter and verify each other's Ed25519 session proof, then Hello → Welcome.
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::indexing_slicing, clippy::panic)]

use super::*;
use krsp::control::Control;
use krsp::frame::FrameDecoder;
use krsp::identity::{CLIENT_ROLE, EXPORTER_LABEL, SERVER_ROLE, session_proof_message};
use ring::signature::{ED25519, Ed25519KeyPair, KeyPair, UnparsedPublicKey};
use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::pki_types::{CertificateDer, PrivateKeyDer, PrivatePkcs8KeyDer, ServerName, UnixTime};
use rustls::{ClientConfig, ClientConnection, DigitallySignedStruct, SignatureScheme, StreamOwned};
use server_core::clients::ClientRecord;
use std::io::{Read, Write};
use std::net::TcpStream;

#[derive(Debug)]
struct PinnedServer {
    pin: [u8; 32],
    algorithms: rustls::crypto::WebPkiSupportedAlgorithms,
}

impl ServerCertVerifier for PinnedServer {
    fn verify_server_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &ServerName<'_>,
        _ocsp: &[u8],
        _now: UnixTime,
    ) -> Result<ServerCertVerified, rustls::Error> {
        if server_core::x509::certificate_pin(end_entity) == Some(self.pin) {
            Ok(ServerCertVerified::assertion())
        } else {
            Err(rustls::Error::General("server key pin mismatch".into()))
        }
    }
    fn verify_tls12_signature(
        &self,
        _: &[u8],
        _: &CertificateDer<'_>,
        _: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        Err(rustls::Error::General("TLS 1.2".into()))
    }
    fn verify_tls13_signature(
        &self,
        m: &[u8],
        c: &CertificateDer<'_>,
        d: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls13_signature(m, c, d, &self.algorithms)
    }
    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        vec![SignatureScheme::ECDSA_NISTP256_SHA256]
    }
}

fn read_control(tls: &mut StreamOwned<ClientConnection, TcpStream>, decoder: &mut FrameDecoder) -> Control {
    let mut buf = [0u8; 65536];
    loop {
        let n = tls.read(&mut buf).unwrap();
        assert!(n > 0, "server closed the connection");
        if let Some(frame) =
            decoder.push(&buf[..n]).unwrap().into_iter().find(|f| f.header.kind == krsp::frame::FrameKind::Control)
        {
            return Control::from_frame(&frame).unwrap();
        }
    }
}

#[test]
fn pinned_mutual_tls_session() {
    let tmp = server_core::testutil::TempDir::new("tls");
    let home = tmp.path();
    let mut config = Config::defaults(home);
    config.backend = BackendKind::Simulate;
    crypto::ensure_keys(home, "TLS Test").unwrap();
    let server_pin = tls::server_pin(home).unwrap();
    let identity = crypto::load_identity(home).unwrap();
    let node_key = server_core::NodeCrypto::identity_public_key(&identity);

    // The Mac's keys: a P-256 TLS certificate and an Ed25519 identity, already paired.
    let client_key = rcgen::KeyPair::generate_for(&rcgen::PKCS_ECDSA_P256_SHA256).unwrap();
    let client_cert =
        rcgen::CertificateParams::new(vec!["studio-mac".to_string()]).unwrap().self_signed(&client_key).unwrap();
    let client_pin = server_core::x509::certificate_pin(client_cert.der()).unwrap();
    let mac_identity = Ed25519KeyPair::from_seed_unchecked(&[0x5A; 32]).unwrap();
    let mac_public: [u8; 32] = mac_identity.public_key().as_ref().try_into().unwrap();
    let (clients, _) = ClientStore::load(home);
    clients
        .upsert(ClientRecord { tls_pin: client_pin, identity: mac_public, paired_at: 1, name: "Studio Mac".into() })
        .unwrap();

    let backend = server_core::backend::from_config(&config);
    let jobs = JobManager::new(config, backend).unwrap();
    let ctx = Arc::new(ServerContext {
        jobs,
        clients,
        crypto: Box::new(identity),
        pairing: PairingWindow::new(home),
        pairing_busy: Mutex::new(false),
        server_name: "TLS Test".into(),
        node_id: krsp::identity::node_id(&node_key),
    });
    let listener = Arc::new(serve::Listener {
        ctx,
        tls: tls::server_config(home).unwrap(),
        active_connections: Arc::new(AtomicUsize::new(0)),
    });
    let socket = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = socket.local_addr().unwrap();
    std::thread::spawn(move || listener.run(&socket));

    let provider = Arc::new(rustls::crypto::ring::default_provider());
    let client_config = ClientConfig::builder_with_provider(Arc::clone(&provider))
        .with_protocol_versions(&[&rustls::version::TLS13])
        .unwrap()
        .dangerous()
        .with_custom_certificate_verifier(Arc::new(PinnedServer {
            pin: server_pin,
            algorithms: provider.signature_verification_algorithms,
        }))
        .with_client_auth_cert(
            vec![client_cert.der().clone()],
            PrivateKeyDer::Pkcs8(PrivatePkcs8KeyDer::from(client_key.serialize_der())),
        )
        .unwrap();
    let conn =
        ClientConnection::new(Arc::new(client_config), ServerName::try_from("krouton-server.local").unwrap()).unwrap();
    let sock = TcpStream::connect(addr).unwrap();
    sock.set_read_timeout(Some(Duration::from_secs(10))).unwrap();
    let mut tls = StreamOwned::new(conn, sock);
    while tls.conn.is_handshaking() {
        tls.conn.complete_io(&mut tls.sock).unwrap();
    }
    let exporter = tls.conn.export_keying_material([0u8; 32], EXPORTER_LABEL, None).unwrap();
    let mut decoder = FrameDecoder::new();

    // The server proves its identity over this very TLS session.
    let Control::Auth { identity_key, signature } = read_control(&mut tls, &mut decoder) else {
        panic!("expected auth")
    };
    assert_eq!(identity_key, node_key);
    UnparsedPublicKey::new(&ED25519, identity_key)
        .verify(&session_proof_message(&exporter, SERVER_ROLE), &signature)
        .expect("server session proof must verify against the client's exporter");

    let proof: [u8; 64] =
        mac_identity.sign(&session_proof_message(&exporter, CLIENT_ROLE)).as_ref().try_into().unwrap();
    let mut out = Control::Auth { identity_key: mac_public, signature: proof }.to_frame().encode();
    out.extend(Control::Hello { app: "test".into(), device_name: "Studio Mac".into() }.to_frame().encode());
    tls.write_all(&out).unwrap();
    tls.flush().unwrap();
    let welcome = read_control(&mut tls, &mut decoder);
    let Control::Welcome { server_name, drives, .. } = welcome else { panic!("expected welcome, got {welcome:?}") };
    assert_eq!(server_name, "TLS Test");
    assert!(!drives.is_empty());
}
