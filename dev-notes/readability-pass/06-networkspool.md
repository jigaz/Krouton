# NetworkSpool (Sources/NetworkSpool, 19 files, 3,643 lines; Swift client of KRSP v1)

## Summary
The area is in good shape: every public type has a doc comment, the wire files (`SpoolWireFrame`, `SpoolTransferManifest`, `SpoolUploadSender`) read top to bottom, and the Rust names mostly line up (`SpoolFrameKind`/`FrameKind`, `ExtentBitmap`, `SpoolEndpointPolicy`/`EndpointPolicy`).
The biggest problems are (1) three files that hold several unrelated subjects (`SpoolSecureTransport`, `SpoolServerDirectory`, `SpoolControlMessages`) and two misplaced pieces (`forImage(at:)` and `readSpan` sit in the connection file, telemetry decoding sits in the control file); (2) one concept with several names: node / server / workstation / client, and forget / removeAll / update-that-saves; (3) misleading member names (`discoveredNodes` returns only paired servers, `fifoClamp`/`driveClamp` are fill levels, `SpoolPairedServerStore.update` saves, `Self.drives(_:)` and `Self.job(_:)` shadow the enum cases `.drives`/`.job`); (4) `SpoolRemoteNodeClient+Events.swift` mixes event dispatch, status text, telemetry and the public drive commands.
Nothing here is saved on disk except `SpoolPairedServer` (keychain JSON) and the wire (JSON keys, raw values), so almost every rename below is safe; the exceptions are marked.
Names kept in line with Rust are marked "both sides": rename them in the same PR as the Rust audit's matching change, or leave them.

## Top 10 (most help to a reader first)
1. **Split `SpoolSecureTransport.swift` (173 lines, five subjects)**: Bonjour hints, `SpoolNodeCapabilities`, `SpoolTLS`, an extension of `SpoolIPAddress`, and the transport channel. Name says "secure transport"; a reader looking for capability bits or the channel protocol won't find them. Proposed: `SpoolNodeCapabilities.swift`, `SpoolBonjour.swift`, `SpoolTLS.swift`, `SpoolTransportChannel.swift` (see placement table).
2. **Split `SpoolServerDirectory.swift` (227 lines, five subjects)**: paired server, its keychain store, discovered node, pairing prompt, exported log. "Directory" names none of them. Proposed `SpoolPairedServer.swift`, `SpoolPairedServerStore.swift`, `SpoolDiscoveredNode.swift`; `SpoolPairingPrompt` and `SpoolExportedArtifact` go next to the client.
3. **`SpoolControlMessages.swift` / `SpoolControlMessages+DriveFit.swift` are named for a type that does not exist** (the type is `SpoolControl`; rule 5). The +DriveFit file extends `SpoolNodeCapabilities` and `SpoolDriveInfo`, not `SpoolControlMessages`. Proposed: `SpoolControl.swift` (the enum, encode, decode), `SpoolControlModels.swift` (job/media/error enums, drive, job, options, welcome), `SpoolDriveInfo+Fit.swift`, `SpoolNodeCapabilities+DiscFamilies.swift`.
4. **Static helpers named like enum cases**: `SpoolControl.drives(_:)` (SpoolControlMessages.swift:344) and `job(_:)` (:358) are JSON readers, but `.drives([...])` and `.job(...)` are cases of the same enum; `Self.drives(o["drives"])` next to `self = .drives(d)` (lines ~300-320) makes the reader stop. Rename `driveList(from:)`, `jobInfo(from:)`; also `driveObject`/`jobObject` -> `json(of:)` pair.
5. **`discoveredNodes` returns only paired servers** (SpoolRemoteNodeClient.swift:80) while `nearbyUnpaired` holds the discovered ones. Rename `pairedNodes` (or `burnableServers`), and the `SpoolDiscoveredNode` type that serves both is the real "node in a picker". 2 call sites (1 in KroutonApp/Shell/NavigationAndRack).
6. **Wrong-file code**: `SpoolTransferManifest.forImage(at:)` (SpoolServerConnection.swift:283-310) and the file readers `readExtent`/`readSpan` (:254-285) belong to the manifest/file side, not the actor that owns the socket; `SpoolTelemetryPacket.init?(frame:)` (SpoolControlMessages.swift:369) belongs in `SpoolTelemetry.swift`. Move to `SpoolTransferManifest+File.swift` and `SpoolTelemetry.swift`; `SpoolServerConnection.swift` then reads as one actor.
7. **One concept, several names**: "node" (`SpoolRemoteNodeClient`, `SpoolNodeID`, `SpoolNodeCapabilities`, `SpoolDiscoveredNode`, `nodeID`) vs "server" (`SpoolPairedServer`, `SpoolServerWelcome`, `serverID`, `connectedServerID`, which holds a node ID). Rust also mixes ("node"/"workstation" in roles, "server" elsewhere). Pick: wire/identity terms stay `node`, everything the app shows is `server`. Minimum: `connectedServerID` -> `connectedNodeID`, and use `SpoolPairing.serverRole`/`clientRole` instead of the literals `"node"`/`"workstation"` at SpoolRemoteNodeClient+Events.swift:39,42 (the same concept spelled twice, once as a constant).
8. **`SpoolRemoteNodeClient+Events.swift` (212 lines, four jobs)**: event dispatch, job/error status text (`describe` x2), telemetry mapping, and the public commands `refreshRemoteDrives`/`ejectRemoteDrive`/`cancelJob`, plus `SpoolRemoteError`. `runEvents` lives in the main file (:243) though it is the loop for this file. Proposed split: keep dispatch + `upsert` here; `+Status.swift` (describe), `+Telemetry.swift` (applyTelemetry), `+Drives.swift` (the three public commands); `SpoolRemoteError` into `SpoolControlModels.swift`.
9. **Misleading telemetry names**: `SpoolTelemetrySanitizer.sanitizeProgressTransition(previousState:previousFraction:incomingFrame:)` returns `fifoClamp`/`driveClamp` that are the clamped *fill levels* (the client multiplies `driveClamp * 100` into `bufferFillPercent`), takes a *packet* called `incomingFrame`, and "clamp" is the operation. Rename to `SpoolTelemetrySanitizer.sanitized(_ packet:, after previous:)` returning `(state, fraction, fifoFill, driveBufferFill)`. 8 call sites (2 files in KroutonVerify, which also reads `.fifoClamp`/`.driveClamp`).
10. **`SpoolPairedServerStore` verbs disagree**: `update(_:)` saves and returns the stored list; `removeAll` deletes; `SpoolClientIdentity.forget()` deletes the keys; the client has `forgetServer`; the nested `Vault` type uses the word rule 4 bans and is just the storage backend. Proposed `save(_:)`, keep `removeAll`, `SpoolClientIdentity.deleteAll()`, `Vault` -> `Storage`.

## Member renames
Counts are `grep -rnw` over Sources, Tests, XcodeHost (lines, incl. the declaration and doc mentions), then the files outside NetworkSpool. "Both sides" = also a Rust name.
| File | Current | Proposed | Why | Call sites (count; other modules) | Saved/Codable? |
|---|---|---|---|---|---|
| SpoolControlMessages.swift:344 | `SpoolControl.drives(_:)` | `driveList(from:)` | shadows case `.drives` | 2; none | no |
| SpoolControlMessages.swift:358 | `SpoolControl.job(_:)` | `jobInfo(from:)` | shadows case `.job` | 3; none | no |
| SpoolControlMessages.swift:~231,~239 | `driveObject`, `jobObject` | `json(of: SpoolDriveInfo)` / `json(of: SpoolJobInfo)` | name says "object", is a JSON dictionary builder paired with the readers above | 4; none | no (wire unchanged) |
| SpoolControlMessages.swift (adding) | `adding(_:_:_:)` | `setting(_:to:in:)` or inline | reads as an adder of numbers; sets an optional key | 3; none | no |
| SpoolControlMessages.swift:411 | `Double.clamped01` | `unitIntervalOrNil` (and make it `fileprivate`/private) | internal extension on Double leaks module-wide; name hides that NaN becomes nil | 2; none | no |
| SpoolControlMessages.swift:99,120 | `SpoolServerWelcome.nodeID` vs wire `nodeId` | keep; note | same concept `nodeID`/`nodeId`/`id`; fine in Swift, but see telemetry row | n/a | wire |
| SpoolTelemetry.swift:19 | `SpoolTelemetryPacket.batchId` | `jobID` (add `CodingKeys` `case jobID = "batchId"`) | doc says "the job"; everywhere else it is `job`; Swift style `ID` | 9; 2 files in KroutonVerify | Codable wire: keep the key via CodingKeys. Rust name `batch_id`? (check in Rust audit) |
| SpoolTelemetry.swift:20 | `driveId`, `currentLba`, `totalLba` | `driveID`, `currentLBA`, `totalLBA` (CodingKeys) | rest of module uses `firstLBA`, `driveID`, `nodeID` | ~6 each; KroutonVerify, RemoteNodeClient+Events | Codable wire: keep keys via CodingKeys |
| SpoolTelemetry.swift:73 | `sanitizeProgressTransition(previousState:previousFraction:incomingFrame:)` -> `fifoClamp`, `driveClamp` | `sanitized(_ packet:after:)` -> `fifoFill`, `driveBufferFill` | see Top 9 | 8 (+2 `fifoClamp`, 3 `driveClamp`); KroutonVerify x2 files | no |
| SpoolUploadSender.swift:75 | `disconnected()` | `connectionDropped()` | a method named like the state `Phase.disconnected` (same file, same word) | 7; KroutonApp/Shell/Services (1, is a different symbol), KroutonVerify (1) | no. Both sides: Rust `UploadSender::disconnected` too |
| SpoolUploadSender.swift:68 | `connect()` | `openingFrames()` (or `beginConnection()`) | returns the bitmap query, opens nothing; reads as I/O | 5; KroutonVerify (4) | no. Both sides (`connect`) |
| SpoolUploadSender.swift | `receive(_ bytes:extent:)` / `receive(frames:extent:)` | keep; but `extent:` closure -> `readExtent:` | the closure reads an extent's bytes; `extent:` reads as a value | 4; KroutonVerify | no |
| SpoolUploadSender.swift | `maxInFlight` (property) and `maxInFlight(forMemoryBudget:manifest:)` (static) | static -> `maxInFlight(fitting:)` or `inFlightLimit(forMemoryBudget:...)` | same base name for a stored limit and a calculation | 3 | no |
| SpoolTransferManifest.swift:152 | `encodeManifestOffer()` / `init?(manifestOffer:)` | `offerFrame()` / keep init | `encode` returns a frame, not bytes; Rust `ManifestOffer::encode` returns `Frame` too | 3; KroutonVerify (1) | no. Both sides |
| SpoolServerConnection.swift:288 | `SpoolTransferManifest.forImage(at:)` | `init(imageFileAt:sectorsPerExtent:) throws` and rename the in-memory `init?(image:)` to `init?(imageBytes:...)` | rule 7: not a `for…` factory; an init that hashes a whole file; two inits with the same label but different cost | 3; none | no |
| SpoolTransferManifest.swift:146 | `allowedSectorSizes` (private, in the offer extension) | delete; use `SpoolFrameHeader.supportedSectorSizes` | same set spelled twice in one module | 3 + 2 | no |
| SpoolTransferManifest.swift | `ExtentBitmap.missing` | `missingExtents` | reads as a Bool | ~4; Both sides (`missing()`) | no |
| SpoolWireFrame.swift:35-46 | `SpoolFrameHeader.byteCount/magic/currentVersion/maxPayloadBytes/supportedSectorSizes` | keep; note Rust `HEADER_LEN/MAGIC/VERSION/MAX_PAYLOAD/SECTOR_SIZES` | the same constants have different words: `byteCount`/`HEADER_LEN`, `currentVersion`/`VERSION`. Pick `headerLength`, `version`, `maxPayloadLength`, `sectorSizes` both sides, or leave | 9; KroutonVerify | no |
| SpoolWireFrame.swift | `SpoolFrameDecoder.bufferedByteCount` | keep (Rust `buffered_len`) | note only | 1 | no |
| SpoolRemoteNodeClient.swift:120 | `startZeroConfDiscovery()` | `startBonjourBrowsing()` | "ZeroConf" appears nowhere else; the doc and `SpoolBonjour` say Bonjour | 3; KroutonApp/Shell/ModalsAndSettings | no |
| SpoolRemoteNodeClient.swift:80 | `discoveredNodes` | `pairedNodes` | returns only paired servers | 2; Shell/NavigationAndRack | no |
| SpoolRemoteNodeClient.swift | `isSpoolingImage` | `isUploading` | "spooling" is the module's theme word; the property is the upload flag (also set for folder bundles) | 4; Shell/NavigationAndRack | no |
| SpoolRemoteNodeClient.swift | `spoolProgressFraction` | `uploadProgress` | as above | 6; Shell/NavigationAndRack | no |
| SpoolRemoteNodeClient.swift | `connectedServerID` | `connectedNodeID` | it holds `server.nodeID` | 7; Settings, NavigationAndRack | no |
| SpoolRemoteNodeClient.swift | `jobs` | `remoteJobs` | pairs with `remoteDrives`; plain `jobs` is ambiguous beside the app's own burn jobs | ~12; Shell/ModalsAndSettings | no |
| SpoolRemoteNodeClient.swift:~95 | `server(withID:)` | `pairedServer(matching:)` | takes a node ID *or* "host:port"; name hides the second | ~9; Shell/NavigationAndRack (1), Burn files | no |
| SpoolRemoteNodeClient.swift | `remember(_:)`, `persistPairedServers()` | `addPairedServer(_:)`, `savePairedServers()` | `remember` hides "add and save"; `persist` vs store's `update` | 5 (persist) | no |
| SpoolRemoteNodeClient.swift | `forgetServer(_:)` | keep; align `SpoolClientIdentity.forget()` -> `deleteAll()` | forget/removeAll/delete all mean "remove"; see Top 10 | 3 (+3 forget); Settings, Services | no |
| SpoolRemoteNodeClient+Events.swift:11,31 | two `handle(...)` overloads | `process(_ event:...)` / `process(control:...)` | same verb for two layers (event vs message) | 3 | no |
| SpoolRemoteNodeClient+Events.swift:100,116 | `static describe(_ job:)`, `describe(_ error:)` | `statusLine(for:)`, `explanation(of:)` | `describe` hides what is made (a banner line vs an error message) | ~8 | no |
| SpoolRemoteNodeClient+Events.swift | `upsert(_:)` | `record(_ job:)` | jargon | 2 | no |
| SpoolRemoteNodeClient+Events.swift | `refreshRemoteDrives(serverID:)` | `refresh(serverID:)` or `refreshDrivesAndJobs` | also lists jobs | 5; Settings, NavigationAndRack | no |
| SpoolRemoteNodeClient+Events.swift | `cancelJob(_:)` | `cancelRemoteJob(_:)` | pairs with `ejectRemoteDrive` | 2; Settings | no |
| SpoolRemoteNodeClient+Burn.swift:84 | `burnUpload(of image:...)` | `of source:` | it is also a folder bundle | 3 | no |
| SpoolRemoteNodeClient+Burn.swift:~200 | `outcome(_:_:_:_:_:)` | `finish(succeeded:message:...)` | positional Bools hide meaning; it also sets the banner and log (side effects) | 8 | no |
| SpoolRemoteNodeClient+Pairing.swift | `require(_:)`, `pairingControl(from:)` | `unwrapMessage(_:)`, keep | `require` hides that it throws `.closed` | 3 | no |
| SpoolControlMessages+DriveFit.swift | `refusal(imageBytes:needs:)` | `refusalReason(imageBytes:requiredFamilies:)` | `needs` is "disc families the format takes" | 24 lines with the word; precise: 12 (KroutonVerify 8) | no |
| SpoolControlMessages+DriveFit.swift | `SpoolDriveInfo.choose(from:requested:imageBytes:needs:)` | `chooseDrive(from:requestedID:imageBytes:requiredFamilies:)` | static `choose` on a drive type returns a drive; verb alone hides what | 10; KroutonVerify (8) | no |
| SpoolControlMessages+DriveFit.swift | `holding(bytes:)`, `families(of:)`, `family(ofDisc:)` | `families(holdingBytes:)`, `families(forMedia:)`, `family(ofDiscNamed:)` | three `families`/`family` overloads with different meanings | 6; Shell/StateAndModels/StateStore+NetworkBurn, KroutonVerify | no |
| SpoolServerDirectory.swift:103 | `SpoolPairedServerStore.update(_:vault:)` | `save(_:storage:)` | it saves (and merges when the keychain was unreadable) | ~12; KroutonVerify (8), Services/StorageAndReset (1) | no |
| SpoolServerDirectory.swift:48 | `SpoolPairedServerStore.Vault` | `Storage` | "Vault" is on rule 4's banned word list; 4 members (`read/write/delete/unreadSinceLoad`) | 10; KroutonVerify; the Label "Vault" hits are unrelated | no |
| SpoolServerDirectory.swift | `SpoolDiscoveredNode.isPaired`, `capabilities` (periphery:ignore) | keep, fix comments | see stale docs | 5 | no |
| SpoolClientIdentity.swift | `signingKey()`, `tlsIdentity(deviceName:)` | `loadOrCreateSigningKey()`, `loadOrCreateTLSIdentity(deviceName:)` | rule 7: getter-shaped names that create keychain items | 3 each; none | no |
| SpoolClientIdentity.swift | `identity(for:)`, `existingCertificate()`, `createCertificate` | `secIdentity(for:)`, `storedCertificate()`, `makeCertificate` | `identity` collides with the type's own subject and `SpoolPairing.complete(identity:)`; rule 7 `make` | 1-2 each | no |
| SpoolClientIdentity.swift:65 | `forget()` | `deleteAll()` | see Top 10 | 3; Services/StorageAndReset | no |
| SpoolPairing.swift:105 | `SpoolPairing.complete(isInitiator:ownHello:...)` | `deriveSecrets(...)` | it verifies the commitment, checks the keys and derives the code; "complete" says nothing | 11; KroutonVerify (10) | no |
| SpoolPairing.swift:190 | `SpoolSessionProof.message(exporter:role:)` | `signedMessage(exporter:role:)` | matches `SpoolPairing.signedMessage` (public there, internal here) | 3 | no |
| SpoolPairing.swift | `SpoolNodeID.base32` | `base32Lowercase` | matches Rust `base32_lower` | 2 | no |
| SpoolBundleWriter.swift:11,13 | `SpoolBundleFormat.block`, `.sector` | `blockSize`, `sectorSize` | bare nouns; Rust `BLOCK`/`SECTOR` (both sides) | ~8; KroutonVerify | no |
| SpoolBundleWriter.swift:24,36 | `problem(with:)`, `problem(withName:)` | `rejectionReason(forPath:)`, `rejectionReason(forName:)` | "problem" is a noun result; Rust `validate_path`/`validate_name` return `Result<(), NameError>` | 30 lines contain `problem` (mostly unrelated); precise ~8; KroutonVerify | no |
| SpoolBundleWriter.swift:76,82 | `directory(_:mtime:)`, `file(_:size:mtime:read:)` | `writeDirectory`, `writeFile` | rule 7: side effects take verbs (Rust has the same bare names: both sides) | ~6; KroutonVerify (6) | no |
| SpoolBundleWriter+Folder.swift:26 | `bundle(folder:to:)` | `writeBundle(ofFolder:to:)` | static verb-less name | 3; KroutonVerify, Burn | no |
| SpoolBundleWriter.swift | `SpoolBundleError.name(path:problem:)` | `invalidName(path:reason:)` | case named like a property | 3 | no |
| SpoolEndpointPolicy.swift:97 | `SpoolAddressClass.trustedStudioRange` | `trustedRange` | "Studio" is a leftover theme word; the policy field is `trustedRanges`. Both sides (`TrustedStudioRange`) | 3; KroutonVerify (1) | no |
| SpoolServerConnection.swift | `route(_:)` | `dispatch(_:)` | it forwards to events or to the upload | 1 | no |
| SpoolServerConnection.swift | `acceptPin` (open) vs `isPinnedPeerKey` (SpoolTLS) vs `serverPin` | `isTrustedPin` in both | one predicate, two names | 3 | no |
| SpoolServerConnection.swift | `Failure.unreachable(String)` | `transportFailed(String)` | also used for send failures and a 15 s timeout, not only "can't reach" | 5 | no |
| SpoolRemoteNodeClient+Events.swift:207 | `SpoolRemoteError` | `SpoolServerError` | four error types (`SpoolRemoteError`, `Failure`, `SpoolWireError`, `SpoolTransportError`); this one is "the server said so" | 12; none | no |

## File order
| File | Problem | Proposed section order |
|---|---|---|
| SpoolRemoteNodeClient.swift | Nested `Session` (:62) sits in the middle of the properties; `policy` constant (:60) between stored vars; public and internal vars interleave; `runEvents`/`failWaiters` (event loop) live here, away from +Events | nested `Session`; `shared`; constants (`policy`); stored properties public then internal; `init`; Servers For Pickers; Bonjour; Paired Server Records; Session (`ensureSession`, `closeSession`, `failWaiters`); move `runEvents` to +Events |
| SpoolRemoteNodeClient+Events.swift | Two MARKs for the same thing ("Session Events, Drives & Jobs" and "Drives & Jobs"); public commands last; status text and telemetry between | `handle(event)` -> `handle(message)` -> `upsert` -> `applyTelemetry` -> `describe` x2 (or split per Top 8) -> `refresh`, `eject`, `cancel` |
| SpoolServerConnection.swift | Private `startPump`/`receiveLoop`/`route` (:141-175) sit before the public `send`/`close`/`startUpload`; `readExtent`/`readSpan` statics are at the bottom of the actor, and the manifest extension after it | nested types; props; init; Opening (`open`, `waitUntilReady`); public `send` x2, `startUpload`, `close`; private Receiving (`startPump`, `receiveLoop`, `route`, `feedUpload`); file readers move out |
| SpoolControlMessages.swift | Models first (good), but `SpoolControl` cases mix directions (client/server/either interleaved) and pairing messages are split (`pairStart` early, `pairCommit`/`pairResult` last); Telemetry and Hex trail | Group cases: session (`auth`, `hello`, `welcome`, `ping`, `pong`, `error`), drives (`listDrives`, `drives`, `eject`), jobs (`submit`, `accepted`, `watch`, `job`, `jobs`, `cancel`, `listJobs`), pairing (`pairStart`, `pairCommit`, `pairHello`, `pairConfirm`, `pairResult`); same order in `jsonObject()` and `init?(jsonObject:)`, and ideally Rust `control.rs` |
| SpoolControlMessages.swift (decode) | `optionalText`, `optionalSignature`, `drives`, `job` helpers come after the decoder that calls them (good) but are internal statics, named like cases | rename per Top 4; keep after the init |
| SpoolPairing.swift | `SpoolNodeID` (identity) first, `SpoolSessionProof` (session auth) last, both unrelated to pairing; `complete` repeats the commitment comparison twice (:111-125) | split files per placement; in `complete`, one `verifyCommitment` private helper used by both branches |
| SpoolTransferManifest.swift | `maxManifestLeaves` and offer limits declared inside the offer extension; `ExtentBitmap` between the manifest and its offer frames | `SpoolTransferManifest` (+ Merkle); offer frames extension; `ExtentBitmap` last (or its own file) |
| SpoolUploadSender.swift | Good. One nit: public `connect`/`disconnected` before `receive`, `pump` private after: fine | none |
| SpoolEndpointPolicy.swift | Reads well; `SpoolHostCheck` (a UI-entry parser) comes last | none; optional split `SpoolIPAddress.swift` + `SpoolCIDR` |
| SpoolBundleWriter.swift | Format, Writer, Error in one file; `SpoolBundleError` last is fine | `SpoolBundleFormat` -> own file; `SpoolBundleError` -> own file; writer: init, `directory`/`file`/`finish`, private `check`, `header`, `paxRecord`, `ustarHeader`, `put`, `pad` (already so) |
| SpoolRemoteNodeClient+Burn.swift | `notPaired` defined after its first use in `burnFolder`: fine. `burnFolder` repeats `burnUpload`'s paired-server guard, and `server(withID:) ?? pairedServers.first != nil` parses as `(a ?? b) != nil`, which is correct but easy to misread | add a private `serverForBurn(id:)` returning the server, used by both |

## File and folder placement
| What | From | To | Why |
|---|---|---|---|
| `SpoolNodeCapabilities` | SpoolSecureTransport.swift:7 | `SpoolNodeCapabilities.swift` (with the DriveFit extension merged or as `+DiscFamilies`) | one subject, used by control messages, Bonjour and the app |
| `SpoolBonjour` | SpoolSecureTransport.swift | `SpoolBonjour.swift` | one subject |
| `SpoolTLS`, `SpoolIPAddress.init?(reached:)` | SpoolSecureTransport.swift | `SpoolTLS.swift` | both are Network.framework glue |
| `SpoolTransportChannel`, `SpoolTransportError`, `NWSpoolChannel` | SpoolSecureTransport.swift | `SpoolTransportChannel.swift` | byte-stream seam used by tests |
| `SpoolPairedServer` | SpoolServerDirectory.swift | `SpoolPairedServer.swift` | named for its type; it is Codable and keychain-saved, a reader should see that alone |
| `SpoolPairedServerStore` (+ `Vault`/`Storage`) | SpoolServerDirectory.swift | `SpoolPairedServerStore.swift` | 120 lines of keychain code |
| `SpoolDiscoveredNode` | SpoolServerDirectory.swift | `SpoolDiscoveredNode.swift` | one picker row type |
| `SpoolPairingPrompt` | SpoolServerDirectory.swift | `SpoolRemoteNodeClient+Pairing.swift` (top) | only the pairing flow shows it |
| `SpoolExportedArtifact` | SpoolServerDirectory.swift | `SpoolRemoteNodeClient.swift` (beside `exportEventLog`) | only the log export uses it |
| `forImage(at:)`, `readExtent`, `readSpan` | SpoolServerConnection.swift | `SpoolTransferManifest+File.swift` (`readSpan` as a file-private reader shared with `SpoolServerConnection.readExtent`) | manifest hashing is not connection code |
| `SpoolTelemetryPacket.init?(frame:)` | SpoolControlMessages.swift:369 | SpoolTelemetry.swift | telemetry subject |
| `SpoolHex` | SpoolControlMessages.swift:381 | `SpoolHex.swift` | also used by the client and pairing store (SpoolRemoteNodeClient.swift, +Events.swift) |
| `SpoolNodeID` | SpoolPairing.swift | `SpoolNodeID.swift` | identity, mirrors Rust `identity.rs` (node_id, base32, roles, session proof) |
| `SpoolSessionProof` (+ role constants) | SpoolPairing.swift:178 | `SpoolSessionProof.swift`; move `serverRole`/`clientRole` here | it is used on every connection, not only pairing |
| `SpoolControlMessages.swift` model types | same | `SpoolControlModels.swift` (JobState, MediaState, ErrorCode, DriveInfo, JobInfo, BurnOptions, UploadContent, ServerWelcome, RemoteError) | file is 413 lines; models vs codec is the natural seam |
| `SpoolBundleFormat`, `SpoolBundleError` | SpoolBundleWriter.swift | own files | rule 5; writer file keeps only the writer |
| `applyTelemetry` | +Events.swift:136 | `SpoolRemoteNodeClient+Telemetry.swift` | the telemetry-to-phase-scope mapping |
| Folder size | 19 files flat | keep flat | under the ~20 threshold; consider subfolders only after the splits above (~28 files): `Wire/` (frame, manifest, sender, control, telemetry), `Identity/` (node id, session proof, client identity, certificate, pairing), `Transport/` (TLS, Bonjour, channel, connection, endpoint policy), `Client/` (RemoteNodeClient+..., server directory files), `Bundle/`. A single `Sources/NetworkSpool` module path stays, so no import changes. |

## Stale doc comments
| File:line | Says | Actually |
|---|---|---|
| SpoolSecureTransport.swift:8-9 | The capability hint is "not yet checked before sending a job (open question #9)" | `dev-notes/open-questions.md` #9 is "Unused-code report triage"; its "Settled since" line says the client now checks writes/disc/free space before upload (`SpoolDriveInfo.refusal`). That check uses the drive's reported `writes`, not this Bonjour hint, so say "the Bonjour hint is not used for that check" and drop the reference |
| SpoolControlMessages.swift:131-134 | `fileSystems` is "empty when it only burns finished images. Absent from servers before 0.3." | `init?(jsonObject:)` (:~329) returns nil for a `welcome` with no `fileSystems`, so a pre-0.3 server fails to connect; either decode a missing key as `[]` or drop "Absent" from the doc |
| SpoolServerDirectory.swift:179,184,187 (and :~175) | `periphery:ignore - read from the disc, drive or file and kept with its record; no view shows it yet` | pasted from another module; `SpoolDiscoveredNode.hostPort/nodeID/isPaired/capabilities` are set from Bonjour/pairing data. Also the 9 `periphery:ignore` markers in this module (SpoolSecureTransport x3, ServerConnection, ServerDirectory x4, +Folder x1) could be `outskirts:ignore` per CLAUDE.md |
| SpoolUploadSender.swift:23 | `.manifestMismatch`: "The server holds a different image under this ID." | no ID is sent; the bitmap query carries the manifest root, so it is "a different image (root)" |
| SpoolRemoteNodeClient.swift:79 | `discoveredNodes`: "Paired servers, which are the ones a disc can be sent to." | accurate, but contradicts the name (see rename) |
| SpoolServerConnection.swift:5-7 | "when an image is being sent" | also folder bundles (`content: .files`); say "a file" |
| SpoolTransferManifest.swift:14 | `defaultSectorsPerExtent`: "2,048 sectors: 4 MiB extents for 2,048-byte sectors." | correct, but `SpoolServerConnection.startUpload` hard-codes `32 * 1_048_576` and `forImage` hard-codes `2048` sector size with no constant (not a doc, but a reader looks for `defaultSectorSize`) |
| SpoolBundleWriter.swift:43 | "Call `directory` for a folder before anything inside it." | enforced by the caller only (`bundle(folder:)` does); fine, but then also the source of "folders before their contents" in +Folder.swift:20: state it once |

## Cross-side names (Swift vs `krouton-server/crates/krsp/src`)
| Concept | Swift | Rust | Note |
|---|---|---|---|
| Header size | `SpoolFrameHeader.byteCount` | `HEADER_LEN` | |
| Version | `currentVersion` | `VERSION` | |
| Max payload | `maxPayloadBytes` (8*1_048_576) | `MAX_PAYLOAD` (8*1024*1024) | same value; Swift states it again as `maxOfferPayloadBytes` in the manifest |
| Sector sizes | `supportedSectorSizes` + private `allowedSectorSizes` | `SECTOR_SIZES` | duplicated in Swift |
| Upload content | `SpoolUploadContent` | `Content` | Rust name is bare; consider `UploadContent` |
| Job id in telemetry | `batchId` | check `TelemetrySample` | Swift calls it `job` everywhere else |
| Bonjour hints | `SpoolBonjour.hints(from:)` (no strict parse; ignores `txtvers`) | `TxtHints::parse` (strict, refuses unknown caps) | different behaviour, same concept; Swift accepts hostile caps bits (masked later by `.writesAny` only for drives) |
| Roles | `serverRole = "node"`, `clientRole = "workstation"` | `ROLE_NODE`, `ROLE_WORKSTATION` | Swift names them server/client, Rust node/workstation: pick one pair |
| Pairing hello | `SpoolPairingHello.encoded` | `PairingHello::encode` | property vs method |
| Manifest offer | `encodeManifestOffer()` | `ManifestOffer::encode` | |
| Bundle name check | `problem(with:)` returns `String?` | `validate_path` returns `Result<(), NameError>` | |
| Address class | `trustedStudioRange` | `TrustedStudioRange` | theme word on both sides |
| Phase | `SpoolUploadSender.Phase` | `SenderPhase` | |
| Error type | `SpoolRemoteError` / `SpoolErrorCode` | `ErrorCode` | |

## Estimate
A full pass touches 19 files in NetworkSpool (all but `SpoolWireFrame`, `SpoolSelfSignedCertificate` and `SpoolUploadSender` need real edits; those three need 1-2 renames). Outside the module: `Sources/KroutonVerify` (about 9 files; the pairing, telemetry, bundle, paired-server-store and server-client suites call most renamed members), `Sources/KroutonApp/Shell/NavigationAndRack` (2-3 files), `Shell/ModalsAndSettings` (3 files), `Shell/Services` (2), `Shell/StateAndModels/StateStore+NetworkBurn.swift`. Suite 2 checks `Type+Role.swift` pairing, so the `SpoolControlMessages*` rename and the new `+Telemetry`/`+Drives`/`+Status` extension files need to be checked against it; suite 28 (`PENDING_INTEGRATION.md`) lists no NetworkSpool types I could see affected. Conflicts with other areas: KroutonApp/KroutonVerify audits will also touch call sites (`statusBannerText` has 29 uses, `spoolClient` appears in 8 app files), so do the NetworkSpool renames in one PR that carries the call-site edits; any Rust renames ("both sides" rows, `trustedStudioRange`, `connect`/`disconnected`, roles) have to land with the Rust audit's PR and `Vectors/` regeneration (names in JSON are not changing, so vectors stay byte-identical). The telemetry `CodingKeys` change and the `SpoolPairedServer` JSON must keep their keys (rule 8; the paired-server keychain item is real user data once released). No file here is under PR #92.
