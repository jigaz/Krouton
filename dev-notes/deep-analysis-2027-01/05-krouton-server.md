# Deep analysis, January 2027: Krouton Server and the app's client for it

Part of [`README.md`](README.md). Read at `758e19f`; line numbers drift as the code changes.
Each finding was written by one AI agent from reading the code. **Status** says how far it has been
checked since: "not verified" means nobody else has looked yet; "confirmed" and "partly confirmed"
mean a second agent tried to refute it from the code and could not; "confirmed twice" means a third
agent re-derived it from scratch. None of this was run on a Mac.
Answer by id: Confirmed, Rejected (with the line that rules it out) or Unclear.

## NetworkSpool (the app side of Krouton Server)

What was read: I read all 31 files in scope in full (19 in Sources/NetworkSpool, 12 in
Sources/KroutonVerify/KroutonServer) plus the text vectors, then traced the client's connection,
session, upload, pairing and job-wait paths by hand. I checked each suspicion against the Rust
server with grep and short reads (session.rs, serve.rs, tls.rs, events.rs, jobs) and against the
app's call sites (StateStore+NetworkBurn.swift, the server card and settings views). Nothing was
built or run; every finding is from reading the code.

- **Not covered:** Vectors/krsp-golden-v1.txt, krsp-pairing-v1.txt and krsp-bundle-v1.tar: listed
  and sized only; I did not decode their contents (the Swift suites that read them were read in
  full); Vectors/udf-bd-v1.sha256 and udf-dvd-v1.sha256: in the folder but not in the netspool scope
  list; The Rust server was checked by grep and short reads only (session.rs, serve.rs, tls.rs,
  jobs/*); krsp/src/bundle.rs, control.rs and pipeline.rs were not read in full, so byte-level
  parity rests on the shared vectors; The app shell outside the lines listed in files_read (for
  example how DriveController.isBusy behaves during a network burn, and lines 150-200 of
  StateStore+NetworkBurn.swift beyond a grep for abort, …
- **Could not be run here:** No Swift toolchain here, so nothing was compiled or run: not swift
  test, not krouton-verify Suites 27 and 29, and nothing that needs Network.framework or the
  keychain. With a Mac and a Krouton Server I would have: connected and watched for the 15-second
  cancel (finding 1); paired while waiting 20 s before confirming; uploaded a multi-gigabyte image;
  pressed Eject and Abort during an upload (findings 2 and 4); picked a server in a card's picker
  while logging connections on the server (finding …
- **Security:** 1 finding from this part (NET-06) is in the private report, not here (see
  `SECURITY.md`)

Worth keeping as it is:

- Lengths are checked before anything is allocated or parsed: frame payloads over 8 MiB and
  malformed extent frames are refused in the header (SpoolWireFrame.swift:108-123), control JSON is
  capped at 256 KiB, and keys, signatures, commitments and hellos are length-checked. I found no
  reachable force …
- Pairing is sound as written: the server commits before the client picks its ephemeral key and
  nonce, the transcript covers the TLS exporter and both hellos, the server's signature is verified
  before any code is shown (SpoolServerClient+Pairing.swift:89-93), and the node ID is checked
  against the …
- The TLS verify block completes on every path, compares SHA-256 of the leaf's X9.63 P-256 key,
  requires TLS 1.3, and fails closed when the stored pin does not decode. The server turns off
  tickets and session storage (krouton-server/crates/krouton-server/src/tls.rs:88-89), so every
  connection does a …
- Upload integrity is end to end: leaf digests with RFC 6962 prefixes under a Merkle root that the
  server checks per extent; the sender ignores acks for extents not in flight, stops after three
  rejects of one extent, and keeps at most 7 extents of 4 MiB in flight.
- The paired-server store never overwrites a list it could not read (it merges after an unreadable
  load, tested with a lockable vault), the bundle writer is byte-identical with the Rust writer and
  shares its name rules by vector, and the endpoint policy handles IPv4-mapped, NAT64, 6to4, Teredo
  and …

### NET-01: Every connection to a Krouton Server is canceled 15 seconds after it starts

- **Where:** `Sources/NetworkSpool/SpoolServerConnection.swift:132`,
  `Sources/NetworkSpool/SpoolServerClient+Burn.swift:160`,
  `Sources/NetworkSpool/SpoolServerClient+Pairing.swift:97` (at `758e19f`)
- **Severity:** high · wrong result · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** waitUntilReady schedules a time-out block that always runs. Its
  connection.cancel() sits outside the once-only guard that protects the continuation, so a
  connection that became ready after 0.1 s is still canceled at 15 s. The receive loop then fails
  and the session ends. An upload gets at most six such windows (attempt &lt; 6), under 90 s of
  connection time in total, so a DVD-size image cannot finish. Pairing fails unless both people
  confirm the code inside 15 s (the server allows 120 s, session.rs:25). The wait for the burn
  result reconnects every 15 s for the whole burn.
- **Evidence:** queue.asyncAfter(deadline: .now() + 15) { connection.cancel();
  finish(.failure(Failure.unreachable("Timed out"))) } -- only finish() checks the `resumed` flag;
  cancel() is unconditional and no work item is kept to call off.
- **Suggested fix:** Cancel only when the time-out wins: let finish return whether it was first and
  call connection.cancel() only then, or keep a DispatchWorkItem and cancel it on .ready. After
  ready, route later .failed states into the event stream. Cover it with a test through an injected
  channel.
- **Checked:** Read waitUntilReady, receiveLoop, ensureSession, runEvents, burnUpload,
  waitForTerminalState, runPairing and session.rs. Grep found no test or KroutonVerify reference to
  SpoolServerConnection. Static trace only; Swift was not run.
- **Correction:** 'A DVD-size image cannot finish' is too strong. Committed extents persist across
  the retries, so the limit is about 90 s of total transfer time: 4.7 GB needs a sustained rate of
  about 52 MB/s or more. A fast gigabit link could finish, while a Pi, an SD card or Wi-Fi likely
  could not. Say that an upload fails unless it fits in six windows of at most 15 s each. The rest
  of the finding (every session dies at 15 s, pairing must complete within 15 s, reconnects during
  the burn) is correct. The 20 s pinger also never …
- **Needs:** Nothing to fix it; a Mac with Xcode 27.2 and a Krouton Server on the network to confirm
  at run time.
- **Ask:** Connect the app to a server and watch the burn server log: does 'connection ended' appear
  about 15 s after each connect? Does pairing fail if you wait 20 s before confirming the code?
- **Related:** NET-03, SET-05, WIRE-01, WIRE-02, WIRE-07

### NET-02: A read error while hashing an image is hashed as zeros, so a damaged source can burn as a verified disc

- **Where:** `Sources/NetworkSpool/SpoolServerConnection.swift:261`,
  `Sources/NetworkSpool/SpoolServerConnection.swift:275`,
  `Sources/NetworkSpool/SpoolServerConnection.swift:303` (at `758e19f`)
- **Severity:** medium · data loss · confidence high · effort S
- **Status:** confirmed
- **How it happens:** readSpan stops at the first failed or short pread and fills the rest of the
  extent with zeros, reporting nothing. The upload pass counts on the server rejecting such an
  extent, but forImage uses the same function to compute the leaf digests. With a persistent error
  (a bad block under a staged .iso, a network share that returns EIO for a range) both passes read
  the same zeros: the digest matches, the server commits the extent, burns it and verifies the disc
  against its own zero-filled copy. Up to 4 MiB per bad spot is lost with no message.
- **Evidence:** readSpan: `} else { break }` then `(base + filled).initialize(repeating: 0, count:
  range.count - filled)`. forImage: `let chunk = SpoolServerConnection.readSpan(...)`;
  `leaves.append(leafDigest(chunk))`.
- **Suggested fix:** Make readSpan return nil (or throw the errno) when pread fails or returns 0
  before `available` bytes, and zero-fill only past fileBytes. forImage throws that error; the
  upload closure ends the upload with a read error instead of waiting for three rejects.
- **Checked:** Traced forImage, startUpload, feedUpload, readExtent, readSpan and the caller in
  StateStore+NetworkBurn.swift. It needs a persistent read error, so medium is right.
- **Related:** NET-03

### NET-05: Two callers of ensureSession open two connections that share one session state

- **Where:** `Sources/NetworkSpool/SpoolServerClient.swift:201`,
  `Sources/NetworkSpool/SpoolServerClient.swift:214`,
  `Sources/NetworkSpool/SpoolServerClient+Events.swift:36`,
  `Sources/KroutonApp/Shell/DestinationQueue/DestinationRackColumnView.swift:231`,
  `Sources/KroutonApp/Shell/DestinationQueue/DestinationRackColumnView.swift:291` (at `758e19f`)
- **Severity:** medium · race · confidence medium · effort M
- **Status:** confirmed
- **How it happens:** ensureSession checks `session`, awaits open, then assigns `session`; nothing
  marks "connecting". Choosing a server in a card's picker starts two refreshRemoteDrives (the
  setter's Task and .task(id:)), so both open a connection and the second overwrites `session`.
  handle(.auth) tests the shared session?.phase, not the connection that delivered the message: the
  first `auth` advances the shared phase, the second fails the guard and throws untrustedServer. By
  arrival order, either both callers fail with "could not prove its paired identity", or one gets an
  orphan connection the server never authenticated. A burn that starts while a refresh is connecting
  can get the orphan and wait on `accepted`.
- **Evidence:** `if let session, session.server.nodeID == server.nodeID {...}` ... `let connection =
  try await SpoolServerConnection.open(...)` ... `session = Session(server: server, connection:
  connection, phase: .awaitingAuth)`; and `guard session?.phase == .awaitingAuth,`.
- **Suggested fix:** Keep one connect in flight per server: store a Task&lt;SpoolServerConnection,
  Error> (or a .connecting session) before the first await and let later callers await it. In handle
  and runEvents, ignore events when session?.connection !== connection and close that connection.
- **Checked:** Walked the arrival orders on the main actor: each caller's path through
  ensureSession, handle and runEvents, plus both view call sites. Not run; a Mac and a server would
  show how often it happens.
- **Needs:** A Mac with Xcode 27.2 and a server to reproduce.
- **Ask:** Pick another server in a Krouton Server card's picker while watching the server's log: do
  two TLS connections arrive, and does the banner sometimes say the server could not prove its
  paired identity?
- **Related:** CONC-04, TEST-03

### NET-07: One message type or job state the app doesn't know closes the connection, and no version is compared to explain why

- **Where:** `Sources/NetworkSpool/SpoolServerConnection.swift:169`,
  `Sources/NetworkSpool/SpoolControlMessages.swift:326`,
  `Sources/NetworkSpool/SpoolControlMessages.swift:362`,
  `Sources/NetworkSpool/SpoolControlMessages.swift:311`,
  `Sources/NetworkSpool/SpoolSecureTransport.swift:41` (at `758e19f`)
- **Severity:** medium · architecture · confidence high · effort M
- **Status:** confirmed
- **How it happens:** A control frame that does not decode throws protocolError, which ends the
  event stream and the session. Decoding fails for any unknown `type`, for a `job` whose `state` is
  not one of the eight known strings, and for a `welcome` without fileSystems. A server one version
  newer that adds a state or a message kills every session on arrival (it sends `jobs` right after
  `welcome`). waitForTerminalState then reconnects every 2 s, and each successful reconnect resets
  its give-up counter. The server's `version` and the Bonjour `pv` hint are read but never compared,
  so the person sees "Unreadable control message", not "update Krouton".
- **Evidence:** `guard let message = SpoolControl(frame: frame) else { throw
  Failure.protocolError("Unreadable control message") }`; `default: return nil`; `let state =
  (o["state"] as? String).flatMap(SpoolJobState.init(rawValue:))`.
- **Suggested fix:** Before the first release, write the rule into KRSP v1 on both sides: skip
  control messages with an unknown `type`, map an unknown job state to a non-terminal .unknown case,
  and compare a protocol number from `welcome`, showing "needs a newer Krouton" when it is higher.
  Add a vector for each.
- **Checked:** Read the route, decode and job() code, the hints and welcome handling, and the
  server's handling of bad control frames.
- **Needs:** The owner's decision (a protocol rule; touches the Rust side and
  Vectors/krsp-control-v1.txt).
- **Related:** ARCH-02, WIRE-07

### NET-08: The connection and the client, where the defects above sit, have no test, and the transport seam cannot be used

- **Where:** `Sources/NetworkSpool/SpoolServerConnection.swift:57`,
  `Sources/NetworkSpool/SpoolSecureTransport.swift:132`,
  `Sources/KroutonVerify/KroutonServer/SpoolReferenceNode.swift:14`,
  `Sources/KroutonVerify/KroutonServer/VerifyHarness+KroutonServerClientSuite.swift:9` (at
  `758e19f`)
- **Severity:** medium · test gap · confidence high · effort L
- **Status:** confirmed
- **How it happens:** Suites 27 and 29 cover the value types well: frames, manifest, bitmap, the
  sender over a faulty link, pairing math, control and bundle vectors, the endpoint table, the
  store. Nothing references SpoolServerConnection, SpoolServerClient, readSpan, forImage or
  runPairing (grep over Sources/KroutonVerify and Tests finds none). SpoolTransportChannel exists
  "so tests can replace the network", but the only initializer is private and builds NWSpoolChannel
  itself. The reference node answers a bare bitmap query: no submit, manifest offer, accepted, auth
  or job events. No test runs the Swift client against the Rust server. Telemetry JSON has no shared
  vector, and a mismatch is dropped silently.
- **Evidence:** `private init(connection: NWConnection, exporter: Data, serverPin: Data) {
  self.connection = connection; self.channel = NWSpoolChannel(connection)`; `/// A byte stream the
  connection reads and writes, so tests can replace the network.`
- **Suggested fix:** Add an internal initializer taking any SpoolTransportChannel, an exporter and a
  pin, and a NetworkSpoolTests target with a scripted channel: time-out, auth, submit-accept-upload,
  stray errors, a lost final event, reconnect. Add a macOS CI step running krouton-server on
  loopback against a small Swift driver, and a telemetry vector.
- **Checked:** Grep over tests and the harness, listing of Tests/ and Vectors/, grep of the
  workflows (no step runs the Swift client against the server) and of the 24-target lint.
- **Needs:** A Mac with Xcode 27.2.

### NET-03: A server error about something else ends the app's burn as failed while the upload keeps running and the disc is burned

- **Where:** `Sources/NetworkSpool/SpoolServerClient+Events.swift:76`,
  `Sources/NetworkSpool/SpoolServerClient+Burn.swift:157`,
  `Sources/NetworkSpool/SpoolServerConnection.swift:241` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** During an upload, any `error` message that matches no accept waiter goes to
  uploadWaiter, whatever its `job`. Example: the person presses Eject on the server's drive and the
  server answers driveBusy with no job (session.rs:314: the drive is burning another job, or the
  eject failed). burnUpload returns failure and the app reports "Remote Burn Did Not Finish", but it
  sends no `cancel` and does not stop the connection's sender, which keeps answering credits. The
  server completes the upload, queues the job and burns the disc. A retry burns a second disc.
  (Today the 15-second cancel limits this to uploads that finish within that window.)
- **Evidence:** `} else if uploadWaiter != nil { uploadWaiter?.resume(throwing: failure);
  uploadWaiter = nil }` and `catch let remote as SpoolRemoteError where remote.code !=
  .internalError { return outcome(false, remote.message, server, drive, job) }`; `upload` is cleared
  only on .complete or .manifestMismatch.
- **Suggested fix:** Fail the upload only for an error whose `job` equals the job in flight; show
  other errors in the banner. On every failure return after `accepted`, send .cancel(job:) and call
  a new cancelUpload() on SpoolServerConnection that clears `upload`.
- **Checked:** Traced the error routing, burnUpload's catch clauses, feedUpload, the server's eject,
  cancel and upload completion, and both Eject buttons.
- **Correction:** The trigger is narrower than the example suggests. Both Eject buttons are disabled
  while the drive reports busy (DestinationRackColumnView.swift:284,
  SettingsWindow+BurnServersCard.swift:114). It therefore needs a stale busy flag (the drives list
  is fetched only on request) or a failed eject tool. Canceling an already finished job does not
  produce an error, because server cancel returns true for terminal jobs
  (jobs/client_actions.rs:54); only a pruned or unknown job does. As the analyst says, the 15 s
  cancel …
- **Needs:** Nothing to fix it; a Mac and a server to confirm.
- **Related:** NET-01, NET-02, WIRE-01, WIRE-02, WIRE-03, WIRE-07

### NET-04: A remote burn cannot be stopped through the client, and the wait for its result has no end while the session stays up

- **Where:** `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+NetworkBurn.swift:22`,
  `Sources/NetworkSpool/SpoolServerClient+Burn.swift:187`,
  `Sources/NetworkSpool/SpoolServerClient+Events.swift:200`,
  `Sources/KroutonApp/Shell/App/WorkspaceCommands.swift:183` (at `758e19f`)
- **Severity:** medium · reliability · confidence medium · effort M
- **Status:** partly confirmed
- **How it happens:** burnImage has no cancel: task cancellation is read only in the retry catch and
  in waitForTerminalState, which then returns "lost contact" without sending `cancel`, so the server
  still burns. The app's Abort (abortActiveBurn) runs abort handlers, and
  StateStore+NetworkBurn.swift registers none. While the session is ready, waitForTerminalState
  sends nothing and only polls `jobs`. If the final `job` event never arrives (the server drops
  events for a full subscriber queue; a `watch` answered unknownJob only sets the banner), it loops
  forever with isSpoolingImage true. A stalled server is not noticed: pongs are ignored.
- **Evidence:** `while !Task.isCancelled { if let info = jobs.first(where: { $0.job == job }),
  info.state.isTerminal { return info }; if session?.server.nodeID != server.nodeID ||
  session?.phase != .ready { ...watch... }; sleep 2 s }`. Server: `Err(TrySendError::Full(_)) =>
  true`.
- **Suggested fix:** Wrap the waits in withTaskCancellationHandler; on cancel send .cancel(job:),
  stop the sender and return a canceled outcome, and publish the job ID early so Abort can register
  a handler. In the wait loop send .watch(job:) every 30 s, treat unknownJob for this job as the
  end, and close the session after two missed pongs.
- **Checked:** Read the wait loop, the Settings job list, every isBusy assignment in DriveKit,
  executeDestinationQueue and runTargetDestination, the Abort controls and the server's event queue.
  Grep of open-questions.md found no entry about stopping network burns.
- **Correction:** The headline 'cannot be stopped through the client' is wrong.
  SpoolServerClient.cancelJob (+Events.swift:200-203) is public and wired to a Cancel button for
  each unfinished job in Settings > Burners & Network
  (SettingsWindow+BurnServersCard.swift:140-143), and a canceled job event ends the wait loop. The
  Abort gap is, however, worse than described. runNetworkBurn never calls beginDriveWork or
  beginPreparingBurn, so isBusy stays false during the upload and remote burn. The main button does
  not turn into ABORT …
- **Needs:** The owner's decision on what Abort should do to a job already on the server; a Mac and
  a server to confirm.
- **Ask:** During a Krouton Server burn, is driveController.isBusy true, and what does the Abort
  button do? I found no isBusy or abort handler in StateStore+NetworkBurn.swift (grep), but did not
  read the whole shell.
- **Related:** BRN-02, CONC-04

## Swift client against Rust server, line by line

What was read: Compared the Swift KRSP client (Sources/NetworkSpool, plus the name, cs0 and ISO-name
parts of Sources/ImageKit) line by line with the Rust server (krouton-server/crates/krsp,
server-core session/jobs/extract/disc, krouton-server tls/serve), and the Vectors files with the
tests that read them on both sides. Frame header, Merkle manifest, pairing, session proof, pin rule
and bundle archive bytes agree; the disagreements are in how the client routes server errors and
abandons uploads, in limits only one side enforces, and in what the vectors do not pin. Swift could
not be run here, so Swift behavior is reasoned from source; Rust-side claims were confirmed with a
probe test in a scratch copy.

- **Not covered:** UDF/ISO writers beyond name handling: Swift UDFImageWriter body and
  UDFDescriptors, Rust disc/layout.rs, image.rs, udf.rs, copy.rs, request.rs were not compared line
  by line; only scan order, cs0, ISO 8.3 names and sort keys were (they agree); Swift
  SpoolClientIdentity.swift, SpoolServerDirectory.swift, SpoolEndpointPolicy.swift against krsp
  endpoint.rs and the server's peer store; How the Swift browser validates the Bonjour TXT record
  (txtvers, pv, unknown caps bits) against the strict Rust TxtHints::parse; only the key names and
  caps bits were compared; Rust jobs/events.rs and jobs/model.rs (job event and queue-position
  messages), backend burn tools, krsp hkdf.rs and sha256.rs, …
- **Could not be run here:** No Swift toolchain: swift build, swift test and krouton-verify (suites
  27 and 29) were not run, and there was no live app-to-server session or
  Network.framework-to-rustls handshake. Every statement about Swift runtime behavior
  (String.hasSuffix and split working on grapheme clusters, lowercased() without the final-sigma
  rule, NSNumber bridging in `as? Bool` and uint64Value, the continuation flow in burnUpload) is
  from reading source and standard-library knowledge. What was run: one probe test …

Worth keeping as it is:

- The 64-byte frame header, Merkle tree, bitmap, pairing transcript, SAS code, session proof message
  and TLS key pin are the same on both sides line by line, and golden and pairing vectors check them
  in both test suites.
- A missing vector file fails rather than skips on both sides: Swift checks a minimum line count or
  compares against an empty string, Rust uses include_str! or expect.
- The bundle archive is pinned byte for byte three ways: the Rust writer, the Swift writer, and a
  Swift walk of a real folder must all equal Vectors/krsp-bundle-v1.tar.
- The two independent UDF writers agree on cs0 encoding, UTF-8 byte sort order, ISO 8.3 name
  mangling and sort keys, and are pinned by SHA-256 of whole images.
- The server's decoders are strict (duplicate keys, depth, 256 KiB limit, identifier rule, text
  length, TLS 1.3 with one signature scheme, pin-only trust that ignores certificate names and
  dates).

### WIRE-03: A submit the server cannot read is answered without a job id, and the client waits for 'accepted' forever

- **Where:** `Sources/NetworkSpool/SpoolServerClient+Burn.swift:127`,
  `Sources/NetworkSpool/SpoolServerClient+Events.swift:72`,
  `krouton-server/crates/server-core/src/session.rs:265`,
  `krouton-server/crates/server-core/src/session.rs:339`,
  `krouton-server/crates/krsp/src/control.rs:594`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+NetworkBurn.swift:80` (at `758e19f`)
- **Severity:** medium · wrong result · confidence medium · effort S
- **Status:** confirmed
- **How it happens:** The disc title is longer than 256 Unicode characters (pasted text; StateStore
  and burnUpload set no limit, and the client checks no lengths before sending). Rust refuses the
  label, so the whole submit fails to decode and the server replies error(BadRequest, …, no job),
  then "Send submit before the manifest" (no job) for the offer. In the client the job is nil, so no
  accept waiter is found; the session is ready and uploadWaiter is nil, so only the banner text
  changes. acceptWaiters[job] is never resumed, there is no time-out, and pings keep the connection
  alive: the burn stays at "Preparing…" until the app quits.
- **Evidence:** Scratch probe, 257-character label: `long label -> Err(MissingField("label"))`.
  Server: `Err(e) => vec![error_frame(ErrorCode::BadRequest, &e.to_string(), None)]`. Client: `if
  let job, let waiter = acceptWaiters.removeValue(forKey: job)`.
- **Suggested fix:** Cut or refuse labels over 256 scalars before submit. Give a job-less error to
  the pending accept waiter when exactly one exists, and add a time-out to the accept wait.
- **Checked:** Read both sides of the path. Grepped every discVolumeTitle binding
  (DataAndArchivalWorkspaceView+DeckControls.swift:80 and 185, VideoAuthoringWorkspaceView.swift:64,
  CarSafeAudioWorkspaceView.swift:53): no limit on any. Sole .iso and DVD-Video burns pass the title
  straight to the client. Not run on a Mac.
- **Needs:** A check of whether the title field in the UI limits length; a macOS run to confirm the
  hang.
- **Ask:** UI analyst: is discVolumeTitle length-limited in its text field?
- **Related:** CONC-04, KRSP-03, NET-03, SRV-08, WIRE-01, WIRE-02

### WIRE-01: Any server error during an upload fails that upload in the app, but the upload keeps running and the disc is burned

- **Where:** `Sources/NetworkSpool/SpoolServerClient+Events.swift:76`,
  `Sources/NetworkSpool/SpoolServerClient+Burn.swift:157`,
  `krouton-server/crates/server-core/src/session.rs:314`,
  `Sources/KroutonApp/Shell/DestinationQueue/DestinationRackColumnView.swift:284` (at `758e19f`)
- **Severity:** medium (the analyst said high) · wrong result · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** Job 2 is uploading on the one session. The user presses eject for a server
  drive that is burning job 1. The server answers error(DriveBusy, "The drive is burning", no job).
  The client finds no accept waiter, the session is ready, so the error is thrown into uploadWaiter
  without looking at its job. burnUpload returns failure at once (code is not internalError), sends
  no cancel and keeps the session. SpoolServerConnection still answers credits, so the server
  receives the whole image, queues it and burns it. The app reports "Remote Burn Did Not Finish"; a
  retry burns a second disc. "No such job" from a stale cancel or watch does the same.
- **Evidence:** Client: `} else if uploadWaiter != nil { uploadWaiter?.resume(throwing: failure)`
  with no test of `job`. Server: `Err(e) => vec![error_frame(ErrorCode::DriveBusy, &e, None)]`.
  burnUpload: `catch let remote as SpoolRemoteError where remote.code != .internalError { return
  outcome(false, …) }`.
- **Suggested fix:** Fail the upload only for an error that names the uploading job (or a job-less
  error from an upload frame). Have the server put the drive or job in eject/watch/cancel errors.
  Whenever burnUpload gives up, send cancel(job) and stop the connection's upload.
- **Checked:** Traced eject from krouton-server/crates/server-core/src/session.rs:312-315 and
  jobs/drives.rs:9-20 through the client handler, burnUpload and feedUpload. Checked the button
  guards (DestinationRackColumnView.swift:282-284, SettingsWindow+BurnServersCard.swift:111-114) and
  the backend eject errors. The temporary image is removed on return
  (StateStore+NetworkBurn.swift:74), but the open file handle keeps it readable. Not run on a Mac.
- **Correction:** Reaching it needs one of two things. Either the drive started burning after the
  client's last drive list (for example a job from another Mac; the server pushes no drive updates
  with job events), or the server's eject command itself fails on an idle drive
  (server-core/src/backend/linux.rs:133-140, macos.rs:143-151), which is also returned as driveBusy
  with no job. With job 1 already burning when job 2's upload began, the button is disabled. The
  consequence and the fix are as described.
- **Needs:** A macOS run against a server with one job burning to confirm the sequence; reasoned
  from source only.
- **Ask:** Whoever covers the Settings burn-servers card: which controls can send eject, cancel or
  watch while an upload is in flight?
- **Related:** NET-01, NET-03, WIRE-02, WIRE-03, WIRE-07

### WIRE-02: An upload the client gives up on is never canceled, and the session then refuses every later burn

- **Where:** `Sources/NetworkSpool/SpoolServerClient+Burn.swift:152`,
  `krouton-server/crates/server-core/src/session.rs:317`,
  `Sources/KroutonApp/Shell/Settings/SettingsWindow+BurnServersCard.swift:142` (at `758e19f`)
- **Severity:** medium (the analyst said high) · wrong result · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** The image file changes, or a read fails and is zero-filled, during upload.
  After three rejects of one extent the sender reports sourceChanged. burnUpload returns "The file
  changed while it was being uploaded" without sending cancel or closing the session; pings keep the
  link up. The server session still holds `self.upload`, and the job stays "receiving" with its disk
  reservation. The user burns again: the new submit is answered "Finish the current upload first"
  (with the job id), which burnUpload treats as final. Every burn to that server fails until the app
  restarts or the connection drops. The same state follows the early return in the finding above.
- **Evidence:** Client: `case .sourceChanged: return outcome(false, "The file changed while it was
  being uploaded", server, drive, job)`. Server: `if self.upload.is_some() || … { return
  vec![error_frame(ErrorCode::BadRequest, "Finish the current upload first", Some(job))]; }`.
- **Suggested fix:** On sourceChanged and on every failure return, send cancel(job) (the server then
  clears `self.upload`, session.rs:304) and clear the connection's upload. On the server, expire an
  upload that receives no extent for some minutes.
- **Checked:** Traced SpoolUploadSender.swift:105-118 and krsp/src/pipeline.rs:97-98 (a reject
  grants a new credit, so three rejects are reachable). Read feedUpload, the server submit and
  cancel arms, jobs.prune (jobs.rs:149-169, skips uploads a live connection holds) and the Settings
  job list.
- **Correction:** There is a way out in the app: Settings lists every non-terminal job with a Cancel
  button (Sources/KroutonApp/Shell/Settings/SettingsWindow+BurnServersCard.swift:140-143), and the
  server's cancel clears self.upload (session.rs:303-306). Forgetting the server or connecting to
  another one also closes the session. In the #1 case the upload runs to completion and the server
  clears self.upload (session.rs:479), so later burns are refused only until then. The trigger (the
  file changes or a read fails mid-upload) is …
- **Needs:** A macOS run: touch the image mid-upload, then burn again on the same session.
- **Related:** NET-01, NET-03, WIRE-01, WIRE-03, WIRE-07

### WIRE-05: Control, telemetry and manifest-offer vectors do not pin what each side really sends or refuses

- **Where:**
  `Sources/KroutonVerify/KroutonServer/VerifyHarness+KroutonServerControlChannelChecks.swift:28`,
  `krouton-server/crates/krsp/tests/control_vectors.rs:133`,
  `Sources/KroutonVerify/KroutonServer/VerifyHarness+KRSPGoldenVectorSuite.swift:52`,
  `Sources/NetworkSpool/SpoolControlMessages.swift:237`,
  `Sources/NetworkSpool/SpoolControlMessages.swift:277`,
  `Sources/NetworkSpool/SpoolServerConnection.swift:172`,
  `krouton-server/crates/krsp/src/telemetry.rs:64` (at `758e19f`)
- **Severity:** low (the analyst said medium) · test gap · confidence high · effort M
- **Status:** confirmed
- **How it happens:** The control vector file is the Rust encoder's output. Rust compares bytes;
  Swift compares dictionaries and does a Swift-to-Swift frame round trip. The bytes the Swift
  encoder writes (sorted keys, escaped slashes) are never parsed by Rust in any test. There are no
  reject lines, so strictness drifts unseen: Rust refuses `"verify":1`, over-long text and bad
  identifiers, while Swift's `as? Bool` and `uint64Value` take NSNumber values loosely. Telemetry
  (kind 7) has no vector and Swift drops packets it cannot decode without a log. The kind-10 offer
  check is a Swift-only round trip although its message names the Rust crate.
- **Evidence:** Swift: `if !reencoded.isEqual(to: object) || viaFrame != message`. Offer:
  `h.check(decodedOffer == manifest, "… round-trips identically to the Rust krsp crate")` reads no
  vector. Probe: `verify=1 -> Err(MissingField("verify"))`.
- **Suggested fix:** Add a Swift-written control vector file that Rust must decode to the same
  messages, a shared reject list both decoders must refuse, one telemetry line, and a ManifestOffer
  frame in krsp-golden-v1.txt.
- **Checked:** Read krsp/tests/control_vectors.rs:133-160, both Swift check files and
  golden.rs:72-75. Grepped Vectors for offer and telemetry (no hits) and the CI workflows for an
  interop job (none).
- **Needs:** A macOS run to generate the Swift-side vector bytes.

### WIRE-06: Bundle name rules use grapheme clusters in Swift and scalars in Rust, and the two lowercase rules differ

- **Where:** `Sources/NetworkSpool/SpoolBundleWriter.swift:45`,
  `Sources/NetworkSpool/SpoolBundleWriter.swift:46`,
  `Sources/NetworkSpool/SpoolBundleWriter.swift:59`, `krouton-server/crates/krsp/src/bundle.rs:135`,
  `krouton-server/crates/krsp/src/bundle.rs:146` (at `758e19f`)
- **Severity:** low · wrong result · confidence medium · effort S
- **Status:** confirmed
- **How it happens:** Swift tests `name.hasSuffix(".")` and takes the stem with
  `name.split(separator: ".")`; for non-ASCII names both work on Characters. Rust works on chars.
  "con.\u{301}txt" (dot plus combining acute is one Character) is not seen as CON by Swift, but Rust
  says ReservedName. "x\u{600}." (a Prepend character joins the dot) passes Swift; Rust says
  TrailingDotOrSpace. Collision keys: Swift `lowercased()` against Rust `to_lowercase()` with its
  final-sigma rule, so folders "ΟΔΟΣ" and "οδος" on a case-sensitive volume pass the client and
  collide on the server. Each case uploads fully, then extraction fails. The name vectors have no
  such lines.
- **Evidence:** Rust probe: `"con.\u{301}txt" -> Err(ReservedName)`, `"x\u{600}." ->
  Err(TrailingDotOrSpace)`, `collide ΟΔΟΣ οδος: true`. Swift: `name.hasSuffix(".") ||
  name.hasSuffix(" ")`, `name.split(separator: ".")`, `path.lowercased()`.
- **Suggested fix:** In Swift test `name.unicodeScalars.last` and split on unicodeScalars. Define
  the collision key as a per-scalar simple fold on both sides. Add these names and a collision-pair
  list to the vectors.
- **Checked:** Read both implementations. A rustc probe confirmed the final-sigma collision, the
  'con' stem and the trailing dot. The Swift results follow from standard-library semantics
  (grapheme-based String comparison, Prepend U+0600, per-scalar lowercaseMapping) and were not run.
- **Needs:** A macOS run to confirm the three Swift results; the Rust results are confirmed.
- **Related:** KRSP-04, WIRE-04

### WIRE-07: An older app breaks on anything new from a server: an unknown message type ends the session and an unknown error code restarts the upload

- **Where:** `Sources/NetworkSpool/SpoolControlMessages.swift:326`,
  `Sources/NetworkSpool/SpoolServerConnection.swift:165`,
  `Sources/NetworkSpool/SpoolControlMessages.swift:311`,
  `Sources/NetworkSpool/SpoolServerClient+Burn.swift:157`,
  `krouton-server/crates/server-core/src/session.rs:265` (at `758e19f`)
- **Severity:** low · architecture · confidence medium · effort S
- **Status:** confirmed
- **How it happens:** The server answers a control message it cannot read with BadRequest and
  carries on. The client treats one it cannot read (an unknown "type", or a welcome without
  "fileSystems") as a protocol error and drops the connection. An unknown error code is mapped to
  internalError, which burnUpload handles as a lost connection: it closes the session and retries up
  to six times. So a server release that adds one message type or one error code breaks every app
  not yet updated, while the frame version and the TXT "pv" both still say 1.
- **Evidence:** burnUpload: `catch let remote as SpoolRemoteError where remote.code !=
  .internalError { return … }`, everything else retries. Server side: `Err(e) =>
  vec![error_frame(ErrorCode::BadRequest, &e.to_string(), None)]` and the session continues.
- **Suggested fix:** On the client, log and skip unknown control types, and keep an unknown error
  code as its own final code. Write the rule for additive wire changes beside the vectors and add a
  vector for an unknown type.
- **Checked:** Traced decode, route, error mapping and the retry clause. Grepped dev-notes and
  server docs for a written compatibility rule and found none; nothing in the recorded-topics digest
  covers it.
- **Needs:** A decision on the compatibility rule for v1.
- **Related:** ARCH-02, NET-01, NET-03, NET-07, WIRE-01, WIRE-02

### WIRE-04: The folder pre-check passes names and folder sizes that the server refuses only after the whole upload

- **Where:** `Sources/NetworkSpool/SpoolBundleWriter.swift:24`,
  `krouton-server/crates/krsp/src/bundle.rs:80`,
  `krouton-server/crates/server-core/src/disc/tree.rs:106`,
  `krouton-server/crates/server-core/src/extract.rs:70`, `Sources/ImageKit/UDFImageWriter.swift:132`
  (at `758e19f`)
- **Severity:** low (the analyst said medium) · wrong result · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** The Swift pre-check and Rust validate_name both allow 255 UTF-8 bytes per
  name. The server's Tree::scan then applies the UDF rule (cs0 at most 255 bytes): a name over 127
  UTF-16 units with one character outside Latin-1 is refused. Example: 130 letters followed by " –
  notes.txt" (an en dash) is 144 bytes, passes both bundle checks, is uploaded and unpacked, and
  then mastering fails. A folder with more than 250,000 entries fails the same way; the client never
  counts. The app calls burnFolder only for DVD-Video today, so the exposure is the public API and
  any later use for data folders.
- **Evidence:** Scratch probe: `dash utf8=144 validate=Ok(()) cs0len=285` and `long utf8=202
  validate=Ok(()) cs0len=403`. Swift's own UDF writer has the rule, `guard UDF.cs0(name, max:
  Int.max).count <= 255`, but the bundle pre-check does not.
- **Suggested fix:** Add the cs0 ≤ 255 rule and the 250,000-entry cap to SpoolBundleFormat and to
  krsp::bundle (writer and reader), and add lines for both to Vectors/krsp-bundle-names-v1.txt.
- **Checked:** Read both rule sets and the mastering dispatch: linux.rs:148-153 always uses the
  built-in writer; macos.rs:166 and windows.rs:327 use it only when the tree has VIDEO_TS or BDMV
  (disc/mod.rs:71-80). A rustc probe gave 144 UTF-8 bytes and 142 UTF-16 units for the example name,
  so cs0 length is 285.
- **Correction:** The long-name refusal applies to all folder jobs on a Linux server, but on macOS
  and Windows servers only to VIDEO_TS or BDMV trees; plain data folders go to hdiutil or IMAPI. The
  entry cap applies everywhere. The app's DVD-Video path does send any extra staged files beside
  VIDEO_TS (StateStore+BurnInput.swift:143), so it is reachable there, but only with a very
  contrived name. The fix works; regenerate the names vector.
- **Needs:** Nothing further for the Rust side; a vector regeneration with the fix.
- **Related:** KRSP-04, WIRE-06

## The krsp crate (protocol)

What was read: The Rust `krsp` protocol crate of Krouton Server (frames, strict JSON codec, control
messages, bundle reader/writer, Merkle manifests, sans-I/O pipeline, pairing math, portable
SHA-256/HMAC/HKDF, endpoint address policy) and the shared files in `Vectors/`. All 16 source files
and 5 test files were read in full, consumers in server-core and the Swift decoder were traced for
reachability, and probe tests (targeted cases plus fuzzing) were run in a scratch copy. No panic or
memory-safety problem was found; the findings are one CPU denial of service, untested security code,
and several low-severity strictness and consistency gaps.

- **Not covered:** Vectors/ data files were not read line by line; only their key names and the
  tests that pin them. udf-bd-v1.sha256 and udf-dvd-v1.sha256 are not used by krsp; server-core and
  the krouton-server binary beyond the call sites of krsp functions (owned by other analysts); The
  Swift side of the protocol beyond a few decoder lines needed to compare limits; 32-bit targets
  (usize = 32 bits): probes ran on x86-64 Linux only; cargo clippy was not run on the scratch copy;
  SHA-256 block-boundary reference line: matched Python hashlib in an earlier run, but it did not
  appear in this session's filtered rerun, so it was not re-compared today (HMAC, HKDF, pairing
  code/key and base32 were re-compared and …
- **Could not be run here:** No Swift toolchain here: `swift test`, `swift run krouton-verify` and
  Swift's JSONSerialization behavior (duplicate keys, numbers above 2^53) were not run. The
  quadratic JSON case was timed only on a 2.3 GHz Xeon, not on a Raspberry Pi. Bundle extraction and
  mastering were run only on Linux (case-sensitive file system); the macOS and Windows server
  outcome for case-differing folders is inferred, not observed. All Rust runs were in a scratch
  copy, with three probe test files that were not kept; …
- **Security:** 3 findings from this part (KRSP-01, KRSP-05, KRSP-06) are in the private report, not
  here (see `SECURITY.md`)

Worth keeping as it is:

- No panics found: 400,000 JSON, 134,701 accepted frame headers, 150,000 bundle and 15,477 manifest
  fuzz inputs ran without a panic or invariant break in a debug build; the crate is
  `#![forbid(unsafe_code)]`, has no dependencies, and non-test code uses `get` and checked
  arithmetic instead of indexing …
- Allocation is bounded before it happens: the 8 MiB payload cap is enforced when the 64-byte header
  is decoded, and the decoder reserves only 64 KiB eagerly and grows with the bytes that actually
  arrive.
- Received extents are checked against the manifest leaf the server already holds, never against the
  digest in the sender's own frame header (pipeline.rs:86-92), and duplicate or out-of-range extents
  are refused.
- The hand-written SHA-256, HMAC and HKDF match Python hashlib byte for byte, including a 4 GiB + 5
  byte input (earlier run) and the HMAC/HKDF chains, pairing code, pairing key and base32 (re-run
  today).
- Pairing is commit-then-reveal with the transcript bound to the TLS exporter and role-separated
  signatures, and the crate's 28 unit tests plus golden, control, bundle, faulty-link and pipeline
  tests all pass on Linux x86-64; CI also runs them on ARMv7 where usize is 32 bits.

### KRSP-02: The address policy that decides who may connect has no test on the Rust side, and no negative or fuzz tests are committed for the parsers

- **Where:** `krouton-server/crates/krsp/src/endpoint.rs:137`,
  `krouton-server/crates/krouton-server/src/serve.rs:32` (at `758e19f`)
- **Severity:** low (the analyst said medium) · test gap · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** `EndpointPolicy::evaluate` is the only check before TLS (serve.rs:32):
  private, link-local, CGNAT, NAT64, 6to4, Teredo and IPv4-mapped handling. `endpoint.rs` has zero
  `#[test]` functions and no vector shared with Swift's `SpoolEndpointPolicy`, so a changed CIDR
  table or a dropped `to_ipv4_mapped` call would pass CI. The same holds for `lease.rs`,
  `discovery.rs`, `CommitRecord::replay` with torn records, `ExtentBitmap::from_wire` spare bits and
  `ManifestOffer::decode` error branches. JSON, frame and bundle tests are mostly positive cases; no
  fuzz target exists.
- **Evidence:** `#[test]` count per file: endpoint.rs 0, lease.rs 0, manifest.rs 0, pipeline.rs 0,
  discovery.rs 0, identity.rs 0. A 34-address scratch probe matched the documented policy (for
  example `::ffff:8.8.8.8` denied, `64:ff9b::c0a8:105` denied as translated), so no defect was
  found, only nothing pinning it.
- **Suggested fix:** Add a table test for `evaluate`, `evaluate_host` and `Cidr::parse`, ideally as
  a `Vectors/krsp-endpoint-v1.txt` file checked by Swift too. Commit the negative cases and a small
  deterministic fuzz loop for json, frame, bundle and manifest decode (400,000 JSON and 150,000
  bundle iterations ran in under 40 s in debug).
- **Checked:** Counted #[test] and cfg(test) per krsp source file, grepped all crates for
  EndpointPolicy, evaluate and Cidr, read the test names in store.rs and frame.rs and the
  bundle-name vector, and grepped dev-notes/deep-analysis-2027-01.
- **Correction:** Retitle to 'The Rust endpoint policy (evaluate, evaluate_host, Cidr::parse) has no
  test and no vector shared with Swift'. Drop 'no negative tests' and the CommitRecord::replay
  torn-record item. What remains true: there is no fuzz target, and I found no test of lease.rs (not
  used by the server, per lib.rs), discovery.rs or the ManifestOffer::decode error branches. Reject
  vectors for the control decoders are already asked for by WIRE-05.
- **Needs:** Agreement with the Swift owner on a shared endpoint vector format.
- **Already recorded:** WIRE-05 (adds the endpoint policy and negative cases)

### KRSP-03: The server can send a `jobs` list or job message that its own protocol limits refuse; an oversized `jobs` reply ends the app's session on every connect

- **Where:** `krouton-server/crates/krsp/src/control.rs:474`,
  `krouton-server/crates/krsp/src/control.rs:594`,
  `krouton-server/crates/server-core/src/session.rs:277`,
  `krouton-server/crates/server-core/src/jobs/mastering.rs:90`,
  `Sources/NetworkSpool/SpoolControlMessages.swift:267`,
  `Sources/NetworkSpool/SpoolServerConnection.swift:169` (at `758e19f`)
- **Severity:** low · wrong result · confidence medium · effort S
- **Status:** partly confirmed
- **How it happens:** `Control::to_frame` has no size check and `to_value` does not shorten strings,
  but decoding refuses payloads over 256 KiB and strings over 256 characters. After Hello the server
  sends every job of that Mac in one `jobs` frame. About 1,800 ordinary entries (or a few hundred
  failed folder jobs whose message quotes a path of up to 1,024 bytes, stored unshortened) exceed
  256 KiB. Swift applies the same cap and then throws "Unreadable control message", ending the
  session; this repeats on each connect until the jobs are pruned (24 to 48 hours). Rust's own
  decoder also refuses any job message over 256 characters.
- **Evidence:** Scratch test: `2000 jobs: frame 288024 bytes (cap 262144) -> Err(Json(TooLarge))`;
  `job message 300 chars: frame 409 bytes -> Err(MissingField("message"))`. Swift:
  `frame.payload.count <= 256 * 1024` then `throw Failure.protocolError("Unreadable control
  message")`.
- **Suggested fix:** Clamp `message`, `label` and names to MAX_TEXT when encoding (or when a job
  message is set), and cap or page the `jobs` list so the frame stays under MAX_JSON_BYTES (for
  example newest 500). Add an encode-then-decode test at the limits.
- **Checked:** Read to_value/to_frame and string_field in control.rs, jobs_of, prune, and the Swift
  init?(frame:), 'jobs' case and job(_:) decoder. Ran an encode-then-decode probe in a scratch copy.
- **Correction:** Drop 'Rust's decoder refuses job messages over 256 characters' as user impact: the
  server never decodes job messages, and Swift's job() decoder (SpoolControlMessages.swift job(_:))
  puts no length limit on message, so a single long message is harmless to the app. The suggested
  'newest 500' cap is not enough even with clamping: 500 jobs with a 256-character label and message
  exceed 256 KiB. Cap the list by encoded byte size. Truncating the list is not a wire change;
  paging would be.
- **Needs:** A decision on paging versus truncating the jobs list (paging is a wire change and needs
  new control vectors).
- **Ask:** Server analyst: how many job records can one Mac hold at once, and does a refused submit
  create a record?
- **Already recorded:** NET-07 (why an unreadable message ends the session)
- **Related:** SRV-08, WIRE-03

### KRSP-04: The bundle collision rule compares whole paths only, so folders that differ in case and composed/decomposed spellings of one name reach the disc

- **Where:** `krouton-server/crates/krsp/src/bundle.rs:146`,
  `krouton-server/crates/server-core/src/extract.rs:73`,
  `krouton-server/crates/krsp/src/bundle.rs:105` (at `758e19f`)
- **Severity:** low · wrong result · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** `collision_key` lowercases the full path and the extractor checks only each
  entry's own key. A bundle with `Docs/a.txt` and `docs/b.txt` and no folder entries passes, as does
  `caf\u{e9}.txt` next to `cafe\u{301}.txt` (names are not required to be NFC). On a Linux server
  both are extracted and mastered: the disc has `Docs` and `docs` (Joliet shows `docs~1`) and two
  files that both display as `café.txt`. On a macOS or Windows server the two folders would merge
  instead, so the same bundle gives different discs. The Mac app cannot produce these (it writes
  every folder entry and normalizes to NFC); a paired non-app client can.
- **Evidence:** Scratch run on Linux: `COLLIDE implicit: extract -> Ok(Extracted { files: 2,
  folders: 0 ...})`, `master -> Ok([Iso9660, Joliet, Udf])`; image lists `Docs/a.txt` and
  `docs/b.txt`. `pub fn collision_key(path: &str) -> String { path.to_lowercase() }`.
- **Suggested fix:** In the extractor, insert the key of every parent folder of each entry and
  refuse a parent whose key exists with a different spelling. Refuse names that are not NFC in
  `validate_name` (or fold to NFC in the key) and add both cases to `krsp-bundle-names-v1.txt`.
- **Checked:** Read bundle.rs:80-148 and extract.rs, and ran extract_bundle on a hand-built bundle
  in a scratch copy.
- **Correction:** The NFC half of the fix does not work as stated. krsp has zero third-party
  dependencies (lib.rs states this), server-core depends only on krsp, and Rust's std has no Unicode
  normalization. Checking or folding to NFC needs a new dependency (an owner decision) or hand-made
  tables. The parent-folder key check is local and works. I did not run mastering, so the Joliet
  'docs~1' detail is unverified. On a normalization-insensitive server volume, the second café file
  would more likely fail at File::create_new than merge.
- **Needs:** Bundle-name vectors regenerated and checked on the Swift side.
- **Already recorded:** WIRE-06 (different gap in the same rule)
- **Related:** WIRE-04, WIRE-06

## server-core (sessions, jobs, store)

What was read: I read all 27 files in scope in full (session, connection, pairing window, clients,
jobs and its submodules, store, fsutil, extract, x509, config, logging, time, and the three test
files). Calls into krsp, the binary's serve.rs and main.rs, the Linux backend and the Swift client
were followed with greps and short reads. Four findings were reproduced with probe tests in the
scratch copy; the other four are traced from the code and not run.

- **Not covered:** krouton-server/crates/server-core/tests/fixtures/ (binary DER certificates and a
  hex key used by the x509 tests): not in the scope list and not read; backend/ and disc/ belong to
  another analyst; I read only the excerpts listed in files_read; The binary crate (TLS, crypto,
  CLI) was read only where server-core's behavior depends on it: the idle, handshake and write
  limits, and the pair and unpair commands
- **Could not be run here:** No Swift toolchain: the app side of findings 3, 4 and 5 is from reading
  SpoolServerClient+Burn.swift and grepping the pairing client, not from running the app. No burner:
  finding 7 (a drive probe overlapping a burn start) and finding 8 (a drive attached after start)
  are traced in the code only. No Windows PC: the PowerShell free-space query and renames over open
  files were not exercised. The baseline cargo test, clippy and fmt runs were not repeated. What I
  ran, in the scratch copy only: four …
- **Security:** 3 findings from this part (SRV-01, SRV-05, SRV-06) are in the private report, not
  here (see `SECURITY.md`)

Worth keeping as it is:

- Ownership is checked in one place per action and under the lock: `job_info`, `cancel` and
  `jobs_of` filter by owner (jobs/client_actions.rs:11, 18, 26), events go only to the owner's
  subscribers (jobs/events.rs:75), and a foreign or case-variant job id is answered as if it did not
  exist …
- Upload durability is careful and tested: extent data is flushed before its journal record, a torn
  journal tail is truncated on reopen, and the final rename is followed by a directory sync
  (store.rs:112-151). The takeover protocol (jobs/uploads.rs) makes the newest connection win
  without mixing …
- A slow or silent peer cannot stall a burn or grow memory: the inbox is bounded and pushes back
  through TCP (connection.rs:54), events use `try_send` on a bounded channel (jobs/events.rs:78-86),
  and the state lock is not held across tool runs, fsyncs or directory deletion.
- The surface before authentication is small: an unknown key outside a pairing window gets one error
  frame and is closed (session.rs:153-160), a pinned key can only send Auth, pairing is one at a
  time with commit-then-reveal and an identity proof over the TLS exporter, and x509.rs parses with
  …
- Panics are designed out, which matters because release builds abort on panic
  (krouton-server/Cargo.toml:41): `#![forbid(unsafe_code)]`, lints that deny unwrap, panic and
  indexing, poisoned locks recovered with `into_inner`, and client-supplied times guarded
  (extract.rs:121-123). Bundle extraction …

### SRV-02: A folder job resubmitted under the same id with changed contents burns the image built from the old folder

- **Where:** `krouton-server/crates/server-core/src/jobs/mastering.rs:56`,
  `krouton-server/crates/server-core/src/store.rs:47`,
  `krouton-server/crates/server-core/src/jobs/burning.rs:133`,
  `krouton-server/crates/server-core/src/jobs/submission.rs:137` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort S
- **Status:** confirmed
- **How it happens:** A folder job whose burn failed or was canceled keeps `disc.iso` (it is deleted
  only on Done, burning.rs:133-137). The same job id may be submitted again (submission.rs:137).
  With a different manifest, `StagedImage::open` discards the journal, `image.part` and `image.iso`
  (store.rs:47-50) but not `disc.iso`. After the new bundle is uploaded, `master_job` sees
  `disc.exists()` and skips the build (mastering.rs:56). The drive burns the image of the old folder
  and the job ends as Done. Today's app creates a new UUID per burn
  (Sources/NetworkSpool/SpoolServerClient+Burn.swift:98), so this needs another client or a future
  same-id retry.
- **Evidence:** mastering.rs:56 `let outcome = if disc.exists() { Ok(Vec::new()) } else {
  self.build(job, &dir, &cancel) };`. Scratch end-to-end test: the new 321,536-byte bundle was
  staged, yet disc.iso kept its 71,680 bytes and old modification time (a rebuild gives 360,448)
  while the job was Burning.
- **Suggested fix:** When `begin_upload` finds that the stored manifest differs or is missing,
  remove `disc.iso`, `mastering.iso` and `tree/` before opening the staging files. Alternatively
  store the manifest root beside `disc.iso` and reuse the image only on a match. Add the end-to-end
  test.
- **Checked:** Traced the code and ran an end-to-end test in the scratch copy (zz_verify.rs,
  v2_stale_disc): submit a 4,000-byte folder bundle, cancel during the burn, resubmit the same id
  with a 900,000-byte bundle. disc.iso stayed 43,008 bytes, the log printed 'built 43008 bytes' with
  no file-system summary (the build was skipped), and the job went to Burning.
- **Related:** CONC-01, ERR-03

### SRV-03: Failed and canceled uploads hold spool space for 48 hours, the app cannot reuse or discard them, and retries are refused for lack of space

- **Where:** `krouton-server/crates/server-core/src/jobs.rs:159`,
  `krouton-server/crates/server-core/src/jobs/client_actions.rs:44`,
  `krouton-server/crates/server-core/src/jobs/submission.rs:85`,
  `Sources/NetworkSpool/SpoolServerClient+Burn.swift:98` (at `758e19f`)
- **Severity:** medium · reliability · confidence high · effort M
- **Status:** confirmed
- **How it happens:** A failed, canceled or abandoned job keeps its staged image for
  `keep_incomplete_hours` (48 by default, jobs.rs:159-161). Cancel only changes the state
  (client_actions.rs:44-48), and no protocol message deletes a job. The kept copy is meant for a
  retry under the same job id, but the app makes a new UUID for every burn, so a retry uploads again
  as a new job while the old copy still counts against free space (submission.rs:85-88). Example: on
  a 64 GB card with a 23 GB Blu-ray image, after two failed burns the third attempt gets "Not enough
  space on the server" for two days. A folder job needs three times its size, so one failure can be
  enough.
- **Evidence:** jobs.rs:159 `JobState::Failed | JobState::Canceled | JobState::Receiving => {
  now.saturating_sub(j.updated_at) > keep }`. submission.rs:87 `if free < needed { return
  Err(SubmitError::NoSpace { free, needed }); }`. Burn.swift:98 `let job = UUID().uuidString`.
- **Suggested fix:** Before answering NoSpace, delete the oldest failed, canceled and unheld
  receiving jobs (the submitter's own first) until the submission fits. Delete a job's staged files
  on Cancel. Then either let the app retry a failed job under its id, or stop keeping failed jobs'
  images.
- **Checked:** Read jobs.rs, client_actions.rs, submission.rs, burning.rs, session.rs and
  SpoolServerClient+Burn.swift, and searched dev-notes and README. The 64 GB card example is
  arithmetic from the code; I did not run it on a small disk.
- **Needs:** the owner's decision (which kept uploads may be evicted, and whether the app should
  retry under the same id)
- **Ask:** A person with a Mac: after a remote burn fails, does any path in the app resubmit with
  the same job id? I found only the new UUID at SpoolServerClient+Burn.swift:98.
- **Related:** CONC-01, CONC-02, CONC-04, ERR-03, SBURN-04

### SRV-08: Drives are discovered once at start: a burner attached or switched on later is never seen

- **Where:** `krouton-server/crates/server-core/src/jobs.rs:70`,
  `krouton-server/crates/server-core/src/jobs.rs:115`,
  `krouton-server/crates/server-core/src/session.rs:288`,
  `krouton-server/crates/krouton-server/src/main.rs:164` (at `758e19f`)
- **Severity:** medium · reliability · confidence high · effort M
- **Status:** confirmed
- **How it happens:** `JobManager::new` calls `backend.discover()` once and stores the result in a
  field that never changes (jobs.rs:57, 70). `start_workers` spawns one worker per drive, once
  (jobs.rs:115-121). If the service starts before a USB burner is plugged in, switched on or
  enumerated (a Raspberry Pi at boot, for example), it only logs "no drives found"
  (main.rs:164-165). Every Welcome and Drives answer is then empty (session.rs:288, 295) until
  someone restarts the service; the app has no way to ask for a rescan. A drive that comes back
  under another device name is likewise unknown, and the old id keeps accepting jobs that fail in
  the tool.
- **Evidence:** jobs.rs:70 `let drives = backend.discover();` is the only call outside the `check`
  command (main.rs:303). jobs.rs:57 `drives: Vec<Drive>` has no interior mutability. Not run on
  hardware.
- **Suggested fix:** Re-run `discover()` when a client lists drives and the last discovery is older
  than the media cache. Keep the drives behind the state lock, spawn a worker for each new drive,
  and mark a missing drive as absent so its queued jobs fail with a clear message.
- **Checked:** Read jobs.rs, backend/linux.rs:39-67 and session.rs:276-295, searched every
  discover() call in the crates, and listed krouton-server/deploy. Not run on hardware.
- **Needs:** a Raspberry Pi or Linux computer with a USB burner to confirm; nothing to fix
- **Ask:** The backend analyst: does any backend's `discover()` or the service unit wait for the
  drive to enumerate at boot?
- **Related:** KRSP-03, OPS-08, WIRE-03

### SRV-04: A pairing that waits more than 70 seconds for a person is cut off by the idle limit, not by the 120-second decision time

- **Where:** `krouton-server/crates/server-core/src/connection.rs:166`,
  `krouton-server/crates/server-core/src/connection.rs:216`,
  `krouton-server/crates/server-core/src/connection.rs:175`,
  `krouton-server/crates/server-core/src/session.rs:25`,
  `krouton-server/crates/krouton-server/src/serve.rs:16` (at `758e19f`)
- **Severity:** medium · reliability · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** `serve_connection` closes a connection once nothing has arrived from the peer
  for `idle` (connection.rs:216; the binary passes 70 s), and only received bytes reset that clock
  (connection.rs:175). During pairing the Mac is silent while people compare codes, and it cannot
  ping: any other message ends pairing (session.rs:577). So 70 s after the Mac's last frame the
  connection closes, `Session::drop` posts "disconnected before pairing finished" and the window
  closes (session.rs:659-660). `PAIRING_DECISION_TIMEOUT` (120 s) is never reached, and the Mac gets
  no PairResult.
- **Evidence:** connection.rs:216 `if session.is_closed() || last_heard.elapsed() >= idle {`.
  Scratch test with a 2 s idle limit: the Mac confirmed and the operator stayed silent; the server
  closed after 2.00 s, sent no frame, and the result file read "Studio Mac disconnected before
  pairing finished."
- **Suggested fix:** Skip the idle check while `session.tick_interval()` is `Some`: a pairing
  waiting for a decision has its own deadline. When that deadline passes, send the refusal before
  closing. Add a test that runs a pairing with a short idle limit.
- **Checked:** Read connection.rs, session.rs, serve.rs and the Swift pairing flow. Ran zz_verify.rs
  v4_idle in the scratch copy with a 2 s idle limit: after the Mac confirmed and the operator stayed
  silent, the server closed after 2.00 s, sent no frame, and the result file read 'M disconnected
  before pairing finished.' The busy loop follows from the arithmetic; I did not run a patched loop.
- **Correction:** The limit is 70 s since the Mac's last frame, not 'the 120 s timeout is never
  reached'. Fix: skipping only the check at connection.rs:216 is not enough. Once quiet >= idle,
  'wait = idle.saturating_sub(quiet)' at connection.rs:166 is zero, and min(tick) and the REST_AFTER
  clamp keep it zero, so the loop would spin, reading the pairing files, until the deadline. While
  tick_interval() is Some, wait on the tick alone. The second part of the fix (send the refusal
  before closing) already happens: advance_pairing returns …
- **Needs:** nothing to fix; a Mac with Xcode 27.2 to see what the app shows when it happens

### SRV-07: A drive probe or eject started from a connection can overlap the start of a burn on the same drive

- **Where:** `krouton-server/crates/server-core/src/jobs/drives.rs:80`,
  `krouton-server/crates/server-core/src/jobs/drives.rs:11`,
  `krouton-server/crates/server-core/src/jobs/burning.rs:98`,
  `krouton-server/crates/server-core/src/backend/linux.rs:76` (at `758e19f`)
- **Severity:** low (the analyst said medium) · race · confidence medium · effort M
- **Status:** partly confirmed
- **How it happens:** `drive_infos` reads `busy` under the state lock, releases it, then runs
  `backend.probe` on the connection's thread (drives.rs:35-51, 80). `eject` follows the same pattern
  (drives.rs:11-20). Nothing excludes the drive worker. Sequence: a second Mac connects (Hello) or
  lists drives while the 10-second cache is stale, and its probe starts. The first Mac's upload
  completes; the worker marks the job Burning, probes and starts the burn (burning.rs:27, 98, 102)
  while the other xorriso still holds the drive. On Linux both calls acquire the drive, so the burn
  or its pre-burn probe should fail with a busy drive. I could not run this without hardware.
- **Evidence:** drives.rs:80 `let probe = self.backend.probe(drive);` runs with no lock held. The
  comment at drives.rs:66-67, "A drive that is burning is never queried", holds only for probes that
  start after the state change. linux.rs:78 probes with `-outdev DEV -list_profiles out`.
- **Suggested fix:** Give each drive a mutex in `JobManager`. `run_job` holds it from its own probe
  to the end of the burn. `cached_probe` uses `try_lock` and returns the cached probe when the drive
  is taken. `eject` refuses when the lock is held.
- **Checked:** Read jobs/drives.rs, jobs/burning.rs, backend/linux.rs:69-141 and backend/probe.rs.
  Nothing was run against a drive.
- **Correction:** State it as 'a probe or eject can run at the same time as the burn start; effect
  on a real drive untested'. Note that a failed pre-burn probe does not refuse the burn
  (backend/probe.rs:25-26: unknown facts never refuse), so any failure would come from the burn
  command itself. The per-drive mutex fix is workable: run_job ejects through backend.eject, not
  JobManager::eject, so it does not deadlock.
- **Needs:** a burner on a Linux computer with xorriso, and two clients
- **Ask:** With a burner: start `xorriso -outdev /dev/sr0 -list_profiles out` and, while it runs,
  `xorriso -as cdrecord -dummy dev=/dev/sr0 image.iso`. Does the second fail because the drive is
  busy?
- **Related:** SBURN-01, SBURN-04, SBURN-06

## server-core (burn backends and disc mastering)

What was read: I read all 20 files in scope in full (burn backends, tool runner, probe, read-back
verify, simulated backend, and the built-in ISO 9660 / Joliet / UDF writer with its tests and the CI
mount script), plus the burn and mastering callers in jobs/. In a scratch copy I built the writer
and mastered awkward trees (case collisions, 254-character and CJK and emoji names, 10 levels deep,
300-entry directories, an empty tree, a multi-extent file just over 1 GiB, a dvdauthor-made DVD
folder), then checked the images with isoinfo, 7z, udfinfo, xorriso, lsdvd and genisoimage, and ran
xorriso's cdrecord emulation on a stdio pseudo-drive. No burner, Mac or Windows PC was available, so
anything that depends on real drive or hdiutil/IMAPI2 behavior is marked as such.

- **Not covered:** Every file in scope was read in full. Not exercised at run time: macos.rs and
  windows.rs (no Mac or Windows PC), and the burn paths of linux.rs (no optical drive);
  scripts/check_disc_images.py could not be run: this kernel has no udf module (mount: unknown
  filesystem type 'udf'), so I used isoinfo, 7z, udfinfo and xorriso instead of the kernel drivers
- **Could not be run here:** With a burner on Linux: a burn onto a CD-R or DVD+R with an open
  session, a burn onto a used DVD+RW, a cancel in mid-write, and a read-back verify straight after a
  burn without reloading the tray. With a Mac: hdiutil burn with an empty tray, with two burners,
  and with `drive =` set; hdiutil makehybrid; non-English output of hdiutil and drutil. With a
  Windows PC: the IMAPI2 script (burn, status, master). With a DVD player: a disc built from a
  VIDEO_TS whose IFOs declare gaps. No Swift toolchain, …
- **Security:** 1 finding from this part (SBURN-03) is in the private report, not here (see
  `SECURITY.md`)

Worth keeping as it is:

- Every outside tool is started with an explicit argument array and no shell. The Windows script
  takes parameters instead of spliced text, drive letters are validated (windows.rs:165,
  windows.rs:191-194) and the label is reduced to safe characters with no leading dash
  (windows.rs:180-187).
- The built-in writer held up under independent readers: for a tree with case-colliding names,
  254-character, CJK and emoji names, 10 nested levels, 300-entry directories and empty folders,
  isoinfo listed 392 ISO and 392 Joliet entries for 392 on disk, 7z tested the UDF side clean, and
  udfinfo, …
- Sector and block numbers go through `to_u32` with an error (ecma.rs:39, layout.rs:44-88), so BD-50
  and BDXL sizes cannot narrow silently; files of 4 GiB or more switch the disc to UDF only, and a
  DVD-Video folder with such a file is refused with a clear message (layout.rs:32-34).
- A failed or canceled build removes the partial image (disc/mod.rs:62-64, tool.rs:148-154), a full
  disk surfaces as an error from the copy (copy.rs:36-37), and the image is synced to disk before it
  is renamed into place (disc/mod.rs:186).
- The read-back compares every byte of the image's length, names the first differing sector and
  honors cancel (verify.rs:42-53); the simulated backend can only be chosen by the operator in
  server.conf (backend/mod.rs:120-123), and the tree scan skips links and special files
  (tree.rs:98-105).

### SBURN-01: The server never requires a blank disc: on Linux an open write-once disc gets a second, unreadable session, and a used rewritable disc is overwritten without a word

- **Where:** `krouton-server/crates/server-core/src/backend/probe.rs:41`,
  `krouton-server/crates/server-core/src/jobs/burning.rs:100`,
  `krouton-server/crates/server-core/src/backend/linux.rs:84`,
  `krouton-server/crates/server-core/src/backend/windows.rs:81` (at `758e19f`)
- **Severity:** high · data loss · confidence medium · effort M
- **Status:** partly confirmed
- **How it happens:** run_job probes the drive and asks only `refusal(image_bytes)`, which checks
  the drive's disc family and the free space. The media state (NoDisc, Complete, Appendable) never
  refuses a burn and nothing waits for a blank. Linux then runs `xorriso -as cdrecord dev=...
  image`. xorriso's help says a track "can be burnt to blank, appendable or overwritable media". So
  a CD-R or DVD+R with an open session gets the image as a later session at a non-zero address,
  where its file systems cannot be read; with Verify off the job ends Done. A used DVD+RW or BD-RE
  is overwritten from block 0 (reproduced on a stdio pseudo-drive reporting "is written , is
  appendable": exit 0, old volume gone). A queued job also starts on the previous job's finished
  disc.
- **Evidence:** probe.rs:41 `if matches!(self.media, MediaState::Blank | MediaState::Appendable)`
  guards only the size check. burning.rs:100-102 `match fresh.refusal(job.image_bytes) {
  Some(reason) => Err(reason), None => self.backend.burn(...) }`. Only Windows checks: windows.rs:81
  `if (-not $f.MediaHeuristicallyBlank) { throw 'The disc in the drive is not blank' }`.
- **Suggested fix:** In DriveProbe::refusal refuse NoDisc and Complete, and refuse Appendable unless
  the disc's profile is an overwritable one (DVD-RAM, DVD+RW, BD-RE, restricted-overwrite DVD-RW);
  for those, require an explicit overwrite option from the client. Add probe tests for each media
  state.
- **Checked:** Read probe.rs, burning.rs, linux.rs, windows.rs:23-86 and the Swift drive-fit code;
  grepped all callers of refusal(). Reproduced with xorriso 1.5.6 in scratch: a stdio pseudo-drive
  with an ISO volume reported 'is written , is appendable'; -as cdrecord exited 0 and only the new
  volume remained. The appended-session case on real CD-R or DVD+R was not run.
- **Correction:** Fix: overwritable media cannot be classified by MediaState alone. On a stdio
  pseudo-drive holding non-ISO data, xorriso 1.5.6 reports 'is written , is closed' (Complete), and
  -as cdrecord still overwrote it with exit 0. 'Refuse Complete' outright would therefore block
  reuse of such a DVD+RW or BD-RE (for example a UDF-only disc; not verified on real media) with no
  override. Decide by profile first: on an overwritable profile, require an explicit overwrite
  option unless the disc is blank. DriveProbe keeps only the …
- **Needs:** A burner on Linux and a CD-R or DVD+R with an open session to confirm the
  appended-session case; nothing to confirm the code path or the overwrite of rewritable media.
- **Ask:** On Linux, with a CD-R or DVD+R that holds one open session, burn any ISO through the
  server with Verify off: does the job end Done, and does the disc still mount?
- **Already recorded:** DRV-07 is the same gap in the Mac app's own burn policy; the server side was
  not reported.
- **Related:** DRV-07, SBURN-04, SBURN-06, SRV-07

### SBURN-02: DVD-Video discs are laid out back to back, ignoring the sector positions the IFO files declare; the backup IFO lands right beside the IFO

- **Where:** `krouton-server/crates/server-core/src/disc/tree.rs:170`,
  `krouton-server/crates/server-core/src/disc/layout.rs:81`,
  `krouton-server/crates/server-core/src/disc/tests.rs:426`,
  `Sources/ImageKit/UDFImageWriter.swift:244` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort L
- **Status:** confirmed
- **How it happens:** file_order sorts VIDEO_TS into IFO, VOBs, BUP, and Layout gives each file the
  next free sector. DVD-Video IFOs hold sector addresses counted from the IFO's start. For a folder
  I authored with dvdauthor (no menu), VIDEO_TS.IFO is 3 sectors and says the set ends at sector 31
  and the IFO at sector 2, so VIDEO_TS.BUP belongs at IFO+29. Krouton wrote the IFO at 275 and the
  BUP at 278, inside one 16-sector ECC block, so one bad block loses both copies. `genisoimage
  -dvd-video` wrote them at 277 and 306. A folder copied from a pressed disc whose IFOs declare gaps
  before the VOBs would get VOBs at sectors its IFOs do not point to (not tested on a player).
- **Evidence:** tree.rs:168 "one file after another". layout.rs:84-85 `file_block[i] =
  to_u32(cursor)?; cursor += sector_count(size);`. tests.rs:427-433 asserts each file "must be
  followed directly by" the next. Measured: IFO bytes 0x0C = 31, 0x1C = 2; ours 275/278, genisoimage
  277/306.
- **Suggested fix:** Read each IFO header (big-endian: 0x0C last sector of the set, 0x1C last sector
  of the IFO, 0xC0 menu VOBs, 0xC4 title VOBs) and place the menu VOB, title VOBs and BUP at those
  offsets from the IFO, padding between files. Make the same change in UDFImageWriter.swift and
  regenerate Vectors/udf-dvd-v1.sha256.
- **Checked:** Authored a folder with ffmpeg and dvdauthor in scratch, built it with a small example
  calling disc::master_folder (release build) and with genisoimage -dvd-video, then compared with
  isoinfo -l. IFO fields: VMG_EA=31, VMGI_EA=2, TT_SRPT VTS start=32. Krouton: VIDEO_TS.IFO 275, BUP
  278, VTS_01_0.IFO 281. genisoimage: 277, 306, 309.
- **Needs:** Nothing to confirm the layout difference (dvdauthor, genisoimage and isoinfo are
  enough). A burner, a hardware DVD player and a VIDEO_TS copied from a pressed disc to judge the
  playback effect.
- **Ask:** Take a VIDEO_TS copied from a pressed DVD whose VTS IFO has a title-VOB start (offset
  0xC4) larger than the IFO's size in sectors, build it with Krouton, and play it on a hardware
  player.
- **Already recorded:** dev-notes/deep-analysis-2027-01/08-questions-for-reviewers.md, 'VideoKit and
  RescueKit' question 1 asks this and is unanswered; this measurement answers it for the Rust
  writer.
- **Related:** CONF-01

### SBURN-05: On macOS `drive =` lines do not restrict the drives; they are handed to hdiutil by position, so a drive can be checked as one burner and burned on another

- **Where:** `krouton-server/crates/server-core/src/backend/macos.rs:52`,
  `krouton-server/crates/server-core/src/backend/macos.rs:63`,
  `krouton-server/crates/server-core/src/backend/macos.rs:99`,
  `krouton-server/crates/server-core/src/config.rs:85`, `krouton-server/README.md:85` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort S
- **Status:** confirmed
- **How it happens:** The configuration and README say `drive =` means "only use these drives".
  MacBackend::discover never filters `drutil list`; when `drive` lines exist it uses them as hdiutil
  device paths, paired with the listed drives by position. On a Mac with two burners and one line
  naming the second burner's IOService path, both drives are still offered; mac-1 is probed and
  ejected with `drutil -drive 1` (the first burner) but burned with `hdiutil burn -device <second
  burner>`, and mac-2 gets no -device at all. Two drive workers can then use one burner at once, and
  the disc that was checked is not the one written. Any other value, such as /dev/disk4, makes every
  burn on mac-1 fail.
- **Evidence:** macos.rs:52-56 `let paths = if self.only_drives.is_empty() && listed.len() > 1 {
  self.burn_device_paths() } else { self.only_drives.clone() };` then macos.rs:63 `device:
  paths.get(i).cloned().unwrap_or_default()`. Media checks use macos.rs:70 `["status", "-drive",
  Self::drive_index(drive)]`.
- **Suggested fix:** Always take device paths from `hdiutil burn -list`. Treat `drive =` as a filter
  on the listed drives (by drutil index, name or IOService path) and say in the README which forms
  macOS accepts. Add a unit test with two listed drives and one `drive` line.
- **Checked:** Read discover, probe, burn and eject in macos.rs, grepped every use of only_drives,
  and compared with the Linux and Windows discover code (windows.rs:251-254 does filter). No Mac, so
  hdiutil was not run.
- **Needs:** Nothing to confirm the code path; a Mac with two burners to see what hdiutil does with
  the mismatched or missing -device.
- **Ask:** On a Mac with two burners: is the order of `hdiutil burn -list` always the order of
  `drutil list`, and which burner does `hdiutil burn image.iso` pick with no -device?
- **Related:** SBURN-06

### SBURN-06: No test ever runs a backend's burn(): the xorriso, hdiutil and IMAPI2 command lines, exit handling, cancel and the hand-off to read-back are untested

- **Where:** `krouton-server/crates/server-core/src/backend/linux.rs:82`,
  `krouton-server/crates/server-core/src/backend/linux.rs:303`,
  `krouton-server/crates/server-core/src/backend/macos.rs:87`,
  `krouton-server/crates/server-core/src/backend/windows.rs:271`,
  `krouton-server/crates/server-core/src/jobs/burning.rs:102` (at `758e19f`)
- **Severity:** medium · test gap · confidence high · effort M
- **Status:** confirmed
- **How it happens:** The backend tests cover output parsers, sysfs discovery and image building;
  the job tests use the simulated backend. A search for `.burn(` in krouton-server/crates finds one
  call, in burning.rs:102, and no test builds a Linux, macOS or Windows backend to burn. So a wrong
  argument, a changed exit-code rule, the cancel path or the missing blank-disc check (first
  finding) cannot fail CI. The tool path is already a parameter (`LinuxBackend::new(xorriso, ...)`,
  `MacBackend::new(hdiutil, ...)`), so a stand-in program can take the tool's place.
- **Evidence:** linux.rs tests: probes_a_dvd_burner_with_a_blank_dvd, probes_an_empty_tray,
  media_status_lines, progress_lines, discovers_drives_from_sysfs. macos.rs: drutil_probe,
  puppetstrings, drutil_output, hdiutil_builds_a_disc. windows.rs: parses_helper_output,
  parses_the_status_probe, volume names, imapi2fs_builds_a_disc. None calls burn.
- **Suggested fix:** Add Unix tests that point `xorriso` and `hdiutil` at a stub that records its
  arguments and prints canned progress, and assert the argument list, progress mapping, failure
  text, cancel behavior, and that verify_readback runs against a file standing in for the device.
- **Checked:** Grepped all Rust files for .burn( and for backend construction, listed the crates'
  tests directories, grepped .github/workflows, and read the test module in linux.rs.
- **Related:** SBURN-01, SBURN-04, SBURN-05, SRV-07

### SBURN-04: Canceling a burn kills xorriso with SIGKILL, so libburn cannot end the write cleanly or release the drive

- **Where:** `krouton-server/crates/server-core/src/backend/tool.rs:42`,
  `krouton-server/crates/server-core/src/backend/linux.rs:96`,
  `krouton-server/crates/server-core/src/jobs/client_actions.rs:33` (at `758e19f`)
- **Severity:** medium · reliability · confidence medium · effort M
- **Status:** partly confirmed
- **How it happens:** A client cancels a job that is Burning; the flag is set and run_streaming sees
  it within 200 ms and calls `child.kill()`, which on Unix sends SIGKILL. xorriso installs libburn's
  signal handler so that SIGTERM or SIGINT cancels the session and releases the drive; libburn's own
  abort text says "Wait the normal burning time before any kill -9". With SIGKILL none of that runs:
  the drive can be left in mid-track with its tray locked, and the drive worker goes straight on to
  the next queued job, whose probe and burn then meet a busy drive. The same code kills hdiutil and
  PowerShell. The Mac app already sends SIGTERM first (dev-notes/open-questions.md:338).
- **Evidence:** tool.rs:41-46 `if cancel.load(Ordering::SeqCst) { let _ = child.kill(); let _ =
  child.wait(); ... return Ok(None); }`. Strings in the installed xorriso and libburn: "ABORT :
  Trying to shut down busy drives", "ABORT : Wait the normal burning time before any kill -9",
  "xorriso : ABORT : Drive is released and library is shut down now."
- **Suggested fix:** On Unix send SIGTERM first through a safe wrapper (rustix or nix `kill`, so the
  crate stays free of `unsafe`), keep draining output, and call `child.kill()` only after a grace
  period long enough for libburn to release the drive. Then eject, or say that the disc is unusable.
- **Checked:** Read tool.rs, client_actions.rs, burning.rs, linux.rs:96-109, server-core/Cargo.toml
  and the README; checked the abort strings in the installed libburn. Did not run a signal test
  against a burner.
- **Correction:** Do not add rustix or nix: krouton-server/README.md:237-240 states that krsp and
  server-core have no third-party dependencies and the binary adds only rustls, ring and rcgen, and
  unsafe code is forbidden. Within those rules, send SIGTERM by running /bin/kill -TERM &lt;pid>
  through std::process::Command (no shell), keep draining the output, and call child.kill() after a
  grace period. That covers Unix only; Windows IMAPI2 needs a separate answer.
- **Needs:** A burner on Linux to see what state the drive is left in and how long libburn needs
  after SIGTERM.
- **Ask:** On Linux, start a DVD burn with `xorriso -as cdrecord`, send `kill -9` halfway, then try
  the eject button and `xorriso -outdev /dev/sr0`: is the tray locked, and does the next xorriso get
  the drive?
- **Already recorded:** OPS-03 (stopping the service kills a burn) is a different trigger for the
  same missing graceful stop.
- **Related:** CONC-01, CONC-02, ERR-03, SBURN-01, SBURN-06, SRV-03, SRV-07

## Server binary, installers and operations

What was read: I read all 24 files in scope and followed calls into server-core and krsp for the
client store, pairing window, session start, connection loop, config and endpoint filter. In a
scratch copy with the simulated backend I reproduced the revocation, slow-handshake, root-run
command, checksum and `init --name` problems.

- **Not covered:** krouton-server/Cargo.lock: only package names and versions were extracted; it is
  committed
- **Could not be run here:** No Windows (installer ACLs, scheduled task stop behavior), no Mac
  (installer, Homebrew formula), no systemd host or Raspberry Pi (unit sandboxing, upgrade,
  hot-plug), no burner (effect of SIGTERM on a live xorriso burn). This container has no IPv6, so
  the dual-stack bind could not be tried. The MSRV (Rust 1.88) was not built.
- **Security:** 3 findings from this part (OPS-01, OPS-02, OPS-04) are in the private report, not
  here (see `SECURITY.md`)

Worth keeping as it is:

- TLS is 1.3 only, with mandatory client certificates, real CertificateVerify signature checks and
  no resumption or tickets (tls.rs:61-90).
- A failed RNG yields no nonce instead of zeros, with a test (crypto.rs:101-105).
- The source-address filter runs before TLS and unwraps IPv4-mapped IPv6
  (krsp/src/endpoint.rs:139-143).
- Log lines escape control characters, key files sit in a 0700 directory with atomic writes, and
  `unsafe`, `unwrap` and truncating casts are denied workspace-wide.
- CI unpacks each package as a user would and checks the executable bit and installer dry run;
  Cargo.lock is committed and linted with --locked.

### OPS-05: Running admin commands with the wrong user breaks pairing or silently hides every paired Mac

- **Where:** `krouton-server/crates/krouton-server/src/main.rs:209`,
  `krouton-server/crates/krouton-server/src/main.rs:264`,
  `krouton-server/crates/server-core/src/clients.rs:65`,
  `krouton-server/crates/server-core/src/pairing_window.rs:100` (at `758e19f`)
- **Severity:** medium · data loss · confidence high · effort S
- **Status:** confirmed
- **How it happens:** On Linux, `clients` without sudo prints "No paired Macs", so operators add
  sudo. `sudo krouton-server unpair X` rewrites clients.list as root, mode 0600. After a restart the
  service cannot read it, loads zero clients without a warning, and the next pairing overwrites the
  others. `sudo ... pair` before any correct pairing leaves pairing/ root-owned 0700, blocking later
  attempts.
- **Evidence:** `if let Ok(text) = std::fs::read_to_string(&path)` ignores every error. Reproduced
  with uid 65534 as service user: after root `unpair`, `-rw------- root root clients.list` and `No
  paired Macs.`; after root `pair`, `Permission denied (os error 13)`.
- **Suggested fix:** Treat only NotFound as an empty client list; report other errors and refuse to
  save. In the CLI, compare the home directory's owner with the caller and refuse with the exact
  `sudo -u krouton` command.
- **Checked:** Read clients.rs, pairing_window.rs, fsutil.rs:58-95 and main.rs. In scratch: running
  `unpair Old` as root on a home owned by uid 65534 left `-rw------- 1 root root clients.list`, and
  `clients` against a home the caller cannot read printed `No paired Macs.` with exit 0 and no
  warning. The sandbox's scratch path cannot be entered by other uids, so the service-side read of
  the root-owned file, the overwrite by the next pairing and the root-owned pairing/ case were
  traced from the code rather than run.
- **Related:** OPS-03, OPS-08

### OPS-07: Linux installer aborts where sudo is absent (Proxmox VE), and re-running it does not restart an upgraded server

- **Where:** `krouton-server/deploy/linux/install.sh:2`,
  `krouton-server/deploy/linux/install.sh:42`, `krouton-server/deploy/linux/install.sh:47` (at
  `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort S
- **Status:** confirmed
- **How it happens:** (1) On a stock Proxmox VE or minimal Debian, the root user runs install.sh;
  `sudo` is not installed, so `set -e` stops at line 42, before the unit is installed. (2) To
  upgrade, the user reruns it: the binary and unit are replaced, but `enable --now` does nothing to
  an already active service. The old version keeps serving, including after a security fix.
- **Evidence:** `sudo -u krouton KROUTON_SERVER_HOME="$HOME_DIR" /usr/local/bin/krouton-server
  init`; `systemctl enable --now krouton-server`; the header names Proxmox VE as supported.
- **Suggested fix:** Use `runuser -u krouton --` (also in the printed commands and README). After
  `daemon-reload`, run `systemctl enable` and then `systemctl restart`, refusing or asking first if
  a burn is active.
- **Checked:** Read install.sh, the unit file, and the macOS and Windows installers for comparison;
  confirmed `runuser` exists in this Debian-family environment (/usr/sbin/runuser). Not run: it
  needs a systemd host without sudo. That Proxmox VE ships without sudo and that `enable --now` does
  not restart an active unit are from general knowledge of those systems, not from the repository.
- **Ask:** Confirm on a fresh Proxmox VE install that `sudo` is absent.

### OPS-03: Restarting or stopping the service kills a burn in progress; nothing drains or warns

- **Where:** `krouton-server/crates/krouton-server/src/main.rs:191`,
  `krouton-server/deploy/linux/krouton-server.service:12`,
  `krouton-server/crates/krouton-server/src/main.rs:267`, `krouton-server/README.md:187` (at
  `758e19f`)
- **Severity:** medium · reliability · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** Mac A is burning. The operator unpairs Mac B, or edits server.conf, and
  follows the instruction to restart. The server has no signal handling. With systemd's default
  KillMode=control-group, SIGTERM also reaches xorriso, so the disc is cut off mid-write.
  `uninstall.sh`, and the macOS `kickstart -k` instruction, likewise stop without checking for an
  active job.
- **Evidence:** `for t in threads { let _ = t.join(); }` is the only lifecycle code; the unit sets
  `ExecStart` and `Restart` but no KillMode or stop handling. `println!("Removed {n}. Restart the
  service so open connections are dropped.")`
- **Suggested fix:** Remove the need to restart for revocation. Add a busy marker or `status`
  command that installers and docs check before stopping. On systemd use KillMode=mixed plus a
  SIGTERM path that waits for active burns, with a matching TimeoutStopSec.
- **Checked:** Read main.rs in full, the unit file, both uninstall scripts, backend/tool.rs spawn
  and kill sites, and grepped the three crates for signal handling (none for the server process
  itself). Not run: it needs systemd and a burner.
- **Correction:** The fix's `SIGTERM path that waits for active burns` does not fit the crate's
  rules as written: std has no signal API, unsafe code is forbidden, and the README (lines 237-240)
  limits the binary's dependencies to rustls, ring and rcgen. `KillMode=mixed` alone changes nothing
  without a handler. A version within the rules: a `status` or `drain` CLI command that talks to the
  running service through a small file in the home folder (the pattern pairing_window.rs already
  uses), called from `ExecStop=` with a matching …
- **Needs:** a burner and discs
- **Related:** OPS-05, OPS-08

### OPS-08: Listening on both 0.0.0.0 and [::], as the README suggests, likely stops the server on Linux

- **Where:** `krouton-server/README.md:94`, `krouton-server/crates/krouton-server/src/main.rs:184`
  (at `758e19f`)
- **Severity:** medium · wrong result · confidence medium · effort S
- **Status:** partly confirmed
- **How it happens:** The user keeps the starter line `listen = 0.0.0.0:7420` and adds `listen =
  [::]:7420`. With Linux's default `net.ipv6.bindv6only=0`, the IPv6 socket also claims IPv4, so the
  second bind returns EADDRINUSE. `run` exits with an error and systemd restarts it every 5 seconds.
- **Evidence:** README: `repeat the line to listen on several (for example [::]:7420)`. main.rs:
  `TcpListener::bind(addr).map_err(...)?` for each address, with no IPV6_V6ONLY. config.rs tests
  only parse this pair and never bind it.
- **Suggested fix:** Document that `[::]:7420` alone serves both families on Linux, and tolerate
  AddrInUse for an IPv6 wildcard or IPv4 wildcard already covered on the same port (log it). Add a
  bind test that runs where IPv6 exists.
- **Checked:** Read main.rs:181-194, config.rs listen parsing and its test, and README.md:91-94. Ran
  the built server in scratch with both listen lines; it bound 0.0.0.0 and then exited on the `[::]`
  line, with EAFNOSUPPORT rather than EADDRINUSE because the sandbox kernel has no IPv6.
- **Correction:** The suggested tolerance is wrong in one order: if `0.0.0.0` is bound first and the
  failed `[::]` bind is then ignored, IPv6 is not served at all, because an IPv4 wildcard socket
  does not cover IPv6. Within the rules (std only), bind IPv6 wildcard entries first and, on Linux,
  skip or tolerate AddrInUse for an IPv4 wildcard on the same port; also decide what to do when IPv6
  is unavailable (error 97). Correct README.md:94 either way.
- **Ask:** Run the two-line config on a Linux host with IPv6 (this sandbox has none) and on macOS.
- **Related:** OPS-03, OPS-05, SRV-08

### OPS-06: The documented checksum check always fails on an unpacked release package

- **Where:** `.github/workflows/krouton-server.yml:134`, `.github/workflows/krouton-server.yml:146`,
  `krouton-server/README.md:43` (at `758e19f`)
- **Severity:** low (the analyst said medium) · build and CI · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** CI writes SHA256SUMS from `dist/`, so entries read
  `krouton-server-<name>/krouton-server`. README tells the user to `cd krouton-server-linux-arm64`
  and then run `sha256sum -c SHA256SUMS`, which looks for a nonexistent nested path. CI's smoke test
  verifies from the parent directory, so it passes.
- **Evidence:** `(cd dist && ... sha256sum "$pkg"/krouton-server*) > "$out/SHA256SUMS"`. Reproduced
  from inside the folder: `krouton-server-linux-x86_64/krouton-server: FAILED open or read`.
- **Suggested fix:** Generate inside the package folder (`cd "$out" && sha256sum krouton-server*`),
  include the deploy scripts that run as root, and have the smoke test run the check from inside the
  folder exactly as the README does.
- **Checked:** Reran the workflow's exact packaging commands in scratch with a built binary: from
  the parent folder `krouton-server-linux-x86_64/krouton-server: OK`; from inside the folder, as the
  README says, `krouton-server-linux-x86_64/krouton-server: FAILED open or read` and exit 1.
- **Correction:** Severity low rather than medium. The suggested fix (generate the sums inside the
  package folder and have the smoke test run the README's exact command from inside it) works as
  written.
- **Related:** CI-06

## Experiment: the server's disc images read back with independent tools

What was read: I read all nine source files of krouton-server/crates/server-core/src/disc/, built a
small driver (examples/master.rs in a scratch copy, release mode) around
server_core::disc::master_folder, and mastered every test tree: empty, one-empty-file, boundaries,
deep, names (its 255-byte name is refused, so the views were compared on a copy without it), many,
video-dvd, bdmv, symlinks, special (under timeout 60) and big (last, deleted after checking), plus
variants I made: a real DVD-Video folder authored with ffmpeg + dvdauthor 0.7.2 (with and without
menus), a 4 GiB-1 file alone, 70,000 directories, odd names and nine volume labels. Images were read
with isoinfo/isovfy/genisoimage 1.1.11, iso-info (libcdio 2.1.0), udfinfo/mkudffs (udftools 2.3),
xorriso 1.5.6 (Joliet and plain ISO 9660 extraction), 7-Zip 23.01 (UDF test and extraction), pycdlib
(all three namespaces), lsdvd 0.17 and dvdbackup 0.4.2 (libdvdread 6.1.3), bd_info (libbluray
1.3.4); names and SHA-256 were compared with the input. Loop mounting is not possible here (the
kernel has no udf or iso9660 driver). The script that checks a DVD-Video image against its own IFO
files, and the small driver, are printed in `10-tasks-not-run.md`.

- **Not covered:** krouton-server/crates/server-core/src/disc/tests.rs: read in parts only (the DVD
  fixture, the DVD test's first lines, the vector constants); I ran the writer instead of reading
  its tests; Mounted views: mount -o loop,ro -t udf and -t iso9660 both fail here with 'unknown
  filesystem type', so no kernel driver saw the images. CI does this already
  (krouton-server/scripts/check_disc_images.py) for three small test images; bd_info could not list
  titles: the bdmv/ tree holds random bytes, so libbluray stops at 'invalid signature'. It did read
  index.bdmv, its backup and the playlist through the UDF 2.50 metadata partition (the four bytes it
  complained about, d8 97 3c 58, are the file's first four); …
- **Could not be run here:** Swift: UDFImageWriter on the same folders (to confirm it lays DVD-Video
  files out exactly as the Rust writer does), swift test and krouton-verify. Hardware: burning the
  dvdauthor folder to a DVD±R and playing it in a standalone player; reading back a burned
  DVD-R/BD-R to see where the end anchor lands after the drive pads the last ECC block. Operating
  systems: mounting the images with the Linux, macOS and Windows drivers.

Worth keeping as it is:

- Every tree came back identical through three independent paths: UDF (7-Zip), Joliet and plain ISO
  9660 (xorriso), with equal SHA-256 for every file: sizes 1 to 1,048,576 bytes around the 2048-byte
  boundary, 5,300 files in 302 directories, 12 nested levels, 56 awkward names (the UDF view kept
  all of …
- The 4 GiB boundary is right: a file of 4 GiB - 1 is recorded in ISO 9660, Joliet and UDF with the
  same hash in each view; a file just over 4 GiB switches the disc to UDF only and reads back intact
  across its extents, 'TAILEND' included.
- Same tree, label and time give the same bytes (cmp on two builds of names and bdmv), and the
  writer needed 6 seconds for an 8 GiB image.
- Limits are refused with clear messages and no partial image: a 255-byte name (names the file and
  the limit), a name that is not Unicode, a 4 GiB file on a DVD-Video disc. A FIFO does not hang the
  scan and links are never followed, so nothing from outside the folder enters an image.
- Independent readers accept each profile: libdvdread (lsdvd, dvdbackup) reads the UDF 1.02 DVD
  image, libbluray reads files through the UDF 2.50 metadata partition, udfinfo reports the right
  revision and a closed integrity descriptor. CI already mounts the three test images with the
  Linux, macOS and …

### CONF-01: DVD-Video images ignore the sector numbers inside the IFO files: for a dvdauthor folder without a main menu, the title set is not where VIDEO_TS.IFO points and VIDEO_TS.BUP shares an ECC block with its IFO

- **Where:** `krouton-server/crates/server-core/src/disc/layout.rs:80`,
  `krouton-server/crates/server-core/src/disc/tree.rs:170`,
  `Sources/ImageKit/UDFImageWriter.swift:228`, `Sources/VideoKit/DVDVideoIFORelinker.swift:121` (at
  `758e19f`)
- **Severity:** high · wrong result · confidence high · effort L
- **Status:** partly confirmed
- **How it happens:** ffmpeg -target ntsc-dvd, then dvdauthor -t and -T (no menus) gives a 3-sector
  VIDEO_TS.IFO that records the set's last sector as 31 and title set 1 at +32: dvdauthor expects a
  gap before the BUP. Layout::new places every file straight after the previous one, so the BUP is
  at +3 (same 16-sector ECC block) and VTS_01_0.IFO at +6. lsdvd and dvdbackup (which open files by
  name) read it; a player following the IFO's addresses lands inside VTS_01_1.VOB. genisoimage
  -dvd-video on the same folder matches every pointer. With menus the layouts agree. The Swift
  writer orders files the same way (read, not run). Player behavior not tested.
- **Evidence:** repro/dvd-bup-not-where-ifo-says.sh prints: "VIDEO_TS.IFO says title set 1 starts at
  sector +32 (LBA 307); VTS_01_0.IFO is at +6 (LBA 281)" and "IFO says last sector of set = 31, real
  = 5". layout.rs:84-85: `file_block[i] = to_u32(cursor)?; cursor += sector_count(size);`
- **Suggested fix:** For Profile::DvdVideo read each IFO header (set's last sector at 0x0C, IFO's at
  0x1C, VOB starts at 0xC0 and 0xC4) and VIDEO_TS.IFO's title table, and leave gaps so every file
  starts where the IFO says; refuse a folder that cannot fit. Mirror it in UDFImageWriter.swift,
  regenerate Vectors/udf-dvd-v1.sha256, add a fixture with real IFO headers.
- **Checked:** Built the server-core writer from my own copy of the unmodified server and ran a copy
  of repro/dvd-bup-not-where-ifo-says.sh, with matching output (3 problems for Krouton, OK for
  genisoimage). Ran two extra cases: two title sets without menus (4 problems) and a dvdauthor
  folder with a VMG menu (OK for both tools). Read layout.rs, tree.rs, the Swift writer's layout and
  the relinker. The Swift writer was read, not run.
- **Correction:** The fix as written would break Krouton's own relinked output.
  relinkVideoManagerIFO writes VMG_EA (0x0C of VIDEO_TS.IFO) as the last sector of the WHOLE
  VIDEO_TS (Sources/VideoKit/DVDVideoIFORelinker.swift:121) while TT_SRPT assumes contiguous files
  (lines 108-119). A writer that reads 'set's last sector at 0x0C' would put VIDEO_TS.BUP near the
  end of the disc, conflicting with the title-set pointers, and 'refuse a folder that cannot fit'
  would reject shrunk or menu-less copies. Fix VMG_EA in the relinker in the …
- **Needs:** Nothing to confirm the layout (the script does). A burner, a DVD±R and a standalone DVD
  player to confirm the playback failure; a Mac with Xcode 27.2 for the Swift writer.
- **Ask:** On a Mac, build the same dvdauthor folder with UDFImageWriter
  (StateStore+BurnInput.swift:55) and run repro/dvd-layout.py on the image. Also check whether
  DVDVideoIFORelinker (Sources/VideoKit/DVDVideoIFORelinker.swift:103) writes the set end and
  title-set start sectors assuming files follow one another with no gap.
- **Related:** SBURN-02

### CONF-02: Blu-ray (UDF 2.50) images keep both volume descriptor sequences, and both metadata file entries, inside one 64 KiB ECC block each

- **Where:** `krouton-server/crates/server-core/src/disc/mod.rs:41`,
  `krouton-server/crates/server-core/src/disc/mod.rs:168`,
  `Sources/ImageKit/UDFImageWriter.swift:335` (at `758e19f`)
- **Severity:** low (the analyst said medium) · reliability · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** A Blu-ray ECC block is 32 sectors (mod.rs:47 says so). The main descriptor
  sequence is at sectors 32-47 and the reserve at 48-63: one block. The metadata file's entry is at
  sector 257 and its mirror's at 258, in the block that also holds the first anchor (256). One
  unreadable block at 32-63 loses both sequences; one at 256-287 loses both ways into the metadata
  partition, although its contents are mirrored 32 sectors apart. mkudffs --media-type=bdr puts the
  sequences at 96 and 224 and starts the partition at 288. It needs a defect in one of those two
  blocks. On DVD (AVCHD, 16-sector blocks) only the two entries share a block.
- **Evidence:** repro/bd-redundant-copies-share-ecc-block.sh prints: "sector 257: tag 266 extended
  file entry (metadata file) -> Blu-ray ECC block 8" and "sector 258: ... (metadata mirror file) ->
  Blu-ray ECC block 8". mod.rs:41-42: `const MAIN_VDS: u32 = 32; const RESERVE_VDS: u32 = 48;`
- **Suggested fix:** For Profile::BluRay put the reserve sequence in a different 32-sector block
  from the main one (mkudffs uses 96 and 224) and record the mirror's file entry at least 32 sectors
  from the main entry, for example in the partition's last block. Regenerate
  Vectors/udf-bd-v1.sha256 and change UDFImageWriter.swift with it.
- **Checked:** Ran a copy of repro/bd-redundant-copies-share-ecc-block.sh with my own build of the
  writer on the bdmv test tree. Output matched: sectors 32 and 48 in block 1; 256, 257 and 258 in
  block 8; mkudffs MVDS 96, RVDS 224, PSPACE 288. Read mod.rs, layout.rs and the Swift writeVolume
  loop. grep of dev-notes and CHANGELOG.md for 'ECC block' and 'descriptor sequence' found no record
  of this.
- **Correction:** Severity low rather than medium: this is hardening of redundancy. Nothing is wrong
  on a sound disc, and loss requires an uncorrectable defect in one of two particular 64 KiB blocks.
  The fix scope should not be limited to Profile::BluRay: a data folder with a file of 4 GiB or more
  is also written UDF-only (UDF 2.01, no ISO 9660 fallback, layout.rs:29-31), and on a BD blank its
  two sequences share the same block. The mkudffs run is a reference for the sequence and partition
  positions only, not for where a metadata …
- **Needs:** The owner's decision (it changes both writers and a shared vector); nothing to confirm
  the layout.
- **Ask:** Check the wording of UDF 2.50 on where the Metadata Mirror File's entry and the reserve
  sequence should be recorded (section 2.2.13 and the Blu-ray recommendations); I state the observed
  layout and mkudffs's, not the specification text.
- **Related:** CONC-01
