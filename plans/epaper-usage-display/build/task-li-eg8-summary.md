---
schema: gc.build.implementation-summary.v1
title: "li-eg8: OpenDisplay upload state machine"
workflow:
  id: li-x1x7
  formula: do-work
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: do-work
  stage: implement
  attempt: 1
status: approved
source_anchor: li-eg8
step_bead: li-gmcl
worktree: /Users/dan/limits/worktrees/li-eg8
base_revision: dac6aff97d439a38e26958d1dec7e0fcc898eeaf
implementation_commit: 3a92356d53416c00b5a7d64b06846feb38a68aa5
created_at: "2026-12-10T18:12:29Z"
trace:
  upstream:
    - path: beads/li-eg8
      hash: "bead:li-eg8"
      ids: [REQ-001, REQ-002, REQ-003, REQ-004, REQ-005, REQ-006, REQ-007, AC-001, AC-002]
    - path: plans/epaper-usage-display/implementation-plan.md
      hash: "git:dac6aff"
    - path: docs/opendisplay-protocol.md
      hash: "sha256:95b3080556a0975c11b5d63e1af89dd6923152737fb30ebcc3f30b16dd15827f"
    - path: helper/Sources/LimitsCore/OpenDisplay/ODTransport.swift
      hash: "sha256:15b5ee0beac556165bd6ad885300fe37376b07c746607898317bb553b5c4f6f1"
    - path: helper/Sources/LimitsCore/OpenDisplay/ODUploader.swift
      hash: "sha256:f3c0745822a3b3bdd58e4e5d4d2bee54a5defe2aab7b2f49db1f35876af4f261"
    - path: helper/Tests/LimitsCoreTests/FakeODTransport.swift
      hash: "sha256:b94f50951f5a74bd05626a1d67921f14ac5041b277aa3073f9b5fcfc419ed594"
    - path: helper/Tests/LimitsCoreTests/ODUploaderTests.swift
      hash: "sha256:490dae631385699c26e4f73fe961adc788adacffc352f36007b08b63b5569510"
  coverage:
    - {id: REQ-001, status: covered}
    - {id: REQ-002, status: covered}
    - {id: REQ-003, status: covered}
    - {id: REQ-004, status: covered}
    - {id: REQ-005, status: covered}
    - {id: REQ-006, status: covered}
    - {id: REQ-007, status: covered}
    - {id: AC-001, status: covered}
    - {id: AC-002, status: covered}
---

# li-eg8: OpenDisplay upload state machine

## Summary

This change adds the `ODTransport` protocol and `ODUploader`. Together they implement step 4, "Upload", of the plan's data flow, on top of li-an0's commands, config reader and frame encoder.

`ODUploader` runs one attempt per call:

1. Connect, retrying with backoff.
2. Enable notifications.
3. Optionally send READ_IDENT.
4. Read the config, or take it from the per-device cache.
5. Send START, the DATA chunks and END.
6. Wait for the refresh result.
7. Disconnect.

It sends one command at a time and waits for each reply with that step's timeout. The test target gets a scripted `FakeTransport`.

Implementation commit `3a92356` is in worktree `/Users/dan/limits/worktrees/li-eg8`, on top of master `dac6aff`.

## Intended Behavior

- **REQ-001 Transport:** `ODTransport` has five methods:
  - `connect()`;
  - `enableNotifications() -> AsyncStream<Data>`, whose stream finishes when the link drops;
  - `write(_:)`, which throws `ODTransportError.disconnected` once the link is down;
  - `disconnect()`;
  - `maximumDataChunk()`, which defaults to 230. The BLE transport (li-f97) returns `maximumWriteValueLength − 2`, and the uploader uses the smaller of that value and 230.
- **REQ-002 Sequence:** the steps run in this order:
  1. Connect (3 attempts, with backoff of 1 s and then 2 s).
  2. Enable notifications.
  3. Optionally send READ_IDENT `0x0046` and wait 2 s. Silence or a plain refusal continues without it; a claimed or claim-mode reply stops.
  4. Read the config with `0x0040`, through `ODConfigReader`/`ODConfig`. It is cached per device in `ODConfigCache`.
  5. Build the upload with `ODFrameEncoder` (`push(_:)`), or with a caller closure (`send(_:)`).
  6. Send START, then each DATA chunk, then END.
  7. Wait for `0x73`.

  Old firmware variations from rule 11.2 (11) are accepted:
  - An auto-END (`00 72` answering the last DATA) means no END is sent.
  - A refresh result that arrives without an END ACK is accepted.
  - A late `00 72` while waiting for the refresh is skipped.

  Stray ACKs for other commands are skipped. Replies already buffered when the next command is written are dropped, so a repeated ACK is never taken as the answer to the next command.
- **REQ-003 Timeouts:** `ODUploadTiming.standard` sets these limits:
  - START: 10 s;
  - each DATA chunk: 30 s;
  - END: 90 s;
  - refresh: 130 s;
  - READ_IDENT: 2 s;
  - each config-read notification: 10 s.

  Each limit is measured from the write, as a deadline, so stray frames do not extend it. A timeout throws `.timedOut(phase, after:)`.
- **REQ-004 Busy:** `FF 70 09 00` on START makes the uploader wait `busyRetryDelay` (5 s) through the injectable `sleep`, then send START again once. A second busy fails with `.refused(.panelBusy, during: .start)`.
- **REQ-005 Claim:** claim mode (`FF cmd FD`) and claimed (`00 cmd FE` or `FE cmd`) stop at any step with `.refused(.claimMode/.claimed, …)`. These errors have `isSecurityRefusal == true` and a plain-language `message`, and nothing is retried.
- **REQ-006 Disconnect:** a stream that finishes, or a write that finds the link down, fails the attempt with `.disconnected(during: phase)`. A `Session` holds all of an attempt's state and is discarded afterwards, so the next call starts again from connect and START. Every exit path disconnects.
- **REQ-007 FakeTransport:** `helper/Tests/LimitsCoreTests/FakeODTransport.swift` is an actor that behaves as a healthy display by default. A per-command responder can override any reply with:
  - specific replies;
  - silence;
  - a dropped link;
  - a failed write.

  It also logs the transcript and counts writes made while the previous write had no reply yet.
- **AC-001:** fake-transport tests cover:
  - the normal path, byte for byte against the uncompressed and zlib golden transcripts;
  - one busy retry, and busy twice;
  - 21 refusal codes across config read, START, DATA, END and refresh, including `00 74`;
  - each timeout: config read, START, DATA, END and refresh, plus a stalled config read and a late chunk;
  - a disconnect mid-transfer followed by a clean restart;
  - a failed write, connect backoff and giving up, cancellation, the config cache, auto-END and a repeated ACK.
- **AC-002:** the normal-path, busy-retry and compressed tests assert `writesInFlightTogether == 0`, and the logged transcript alternates write and reply.

| ID | Status |
| --- | --- |
| REQ-001 | covered |
| REQ-002 | covered |
| REQ-003 | covered |
| REQ-004 | covered |
| REQ-005 | covered |
| REQ-006 | covered |
| REQ-007 | covered |
| AC-001 | covered |
| AC-002 | covered |

## Changed Files

- `helper/Sources/LimitsCore/OpenDisplay/ODTransport.swift`: new. The `ODTransport` protocol, its contract and `ODTransportError`.
- `helper/Sources/LimitsCore/OpenDisplay/ODUploader.swift`: new. It contains:
  - `ODUploadPhase`, `ODUploadTiming`, `ODUploadError` (with `message` and `isSecurityRefusal`), `ODUploadResult` and `ODConfigCache`;
  - `ODUploader` (`push`, `send`);
  - the private `Session` state machine and `ReplyInbox`, which waits for notifications against a deadline.
- `helper/Tests/LimitsCoreTests/FakeODTransport.swift`: new. The scripted fake display.
- `helper/Tests/LimitsCoreTests/ODUploaderTests.swift`: new. The `Uploader` suite: 27 tests, 51 cases in all.
- `plans/epaper-usage-display/build/task-li-eg8-summary.md`: this summary.

## Verification

All commands ran in `/Users/dan/limits/worktrees/li-eg8` (checked with `pwd -P`).

1. First verification command: `cd helper && swift test --filter Uploader`. The first run failed to compile: test closures were inferred as `throws(any Error)` against a typed-throws helper parameter, and `Task` cannot carry typed throws. I changed the helpers to untyped `throws` with `as? ODUploadError`. After that the result was **pass**, "Test run with 27 tests in 1 suite passed after 0.158 seconds".
2. Flakiness check: `swift test --filter Uploader` five more times. Every run passed (0.17 to 0.22 s). The timeout tests use 80 ms limits.
3. `swift build --build-tests` with all three new files touched produced 0 warnings.
4. Final proof command: `cd helper && swift build && swift test`. Result: **pass**, "Test run with 185 tests in 33 suites passed".
5. Summary validation: `GC_BEAD_ID=li-gmcl .gc/scripts/checks/build-artifact-valid.sh`, run from the rig root.

## Remaining Risks

- None of this has run against hardware or CoreBluetooth. The real transport, and its behavior when a write fails or the link drops, comes in li-f97. The protocol contract is documented in `ODTransport.swift`.
- Writes are not covered by a timeout; only the wait for a reply is. A transport whose `write` never returns would hang the upload. The contract says writes must not block on replies, and CoreBluetooth writes without response return at once.
- Dropping buffered replies before each write is best effort. A duplicate ACK that is still in the stream, not yet in the inbox, when the next command is written can still be taken as that command's ACK. The upload stays correct, because each chunk is still written in order and the final `0x73` decides success. The real ACK is then dropped before the next write.
- The config-read timeout (10 s per notification) and the connect policy (3 attempts, 1 s/2 s backoff) are my choices. The plan says only "connect, retrying with backoff" and gives no config-read figure.
- READ_IDENT is off by default, as in py-opendisplay. Its answer is returned as raw bytes and not parsed.
- One uploader must not run two uploads at once. Serializing them is left to the push coordinator (li-498).
