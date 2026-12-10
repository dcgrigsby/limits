---
schema: gc.build.implementation-summary.v1
title: "li-an0: OpenDisplay commands, config parser, frame encoder"
workflow:
  id: li-vvxh
  formula: do-work
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: do-work
  stage: implement
  attempt: 1
status: approved
source_anchor: li-an0
step_bead: li-369o
worktree: /Users/dan/limits/worktrees/li-an0
base_revision: 3ae423e1b6f4da0c9f1971df0d5395fda56d8f60
implementation_commit: 7b7fb4bdb266c1f3b7ae0501547f95a6ef202c70
created_at: "2026-12-10T18:05:00Z"
trace:
  upstream:
    - path: beads/li-an0
      hash: "bead:li-an0"
      ids: [REQ-001, REQ-002, REQ-003, REQ-004, REQ-005, REQ-006, REQ-007, REQ-008, AC-001, AC-002, AC-003]
    - path: plans/epaper-usage-display/implementation-plan.md
      hash: "git:3ae423e"
    - path: plans/epaper-usage-display/tasks.md
      hash: "git:3ae423e"
    - path: helper/Fixtures/opendisplay/manifest.json
      hash: "git:3ae423e"
    - path: docs/opendisplay-protocol.md
      hash: "sha256:95b3080556a0975c11b5d63e1af89dd6923152737fb30ebcc3f30b16dd15827f"
    - path: helper/Sources/LimitsCore/OpenDisplay/ODCommand.swift
      hash: "sha256:b8a23af8f978147edbffe7f6ae2b3f0b2849c44dd7e22392cf58335ba682a807"
    - path: helper/Sources/LimitsCore/OpenDisplay/ODConfig.swift
      hash: "sha256:3d2d3887682e1759354a923a55cf6dbcb07493fff7b2eec3f01333a3605dadf4"
    - path: helper/Sources/LimitsCore/OpenDisplay/ODFrameEncoder.swift
      hash: "sha256:151f05959ba8c47c846ae8d1442c04572cb509b264bc183347309eb8235fb749"
    - path: helper/Tests/LimitsCoreTests/OpenDisplayTests.swift
      hash: "sha256:777362e14e17d8fbcbd5bba2af7e5ae0333524374d1eb75351473c4d68c694b2"
  coverage:
    - {id: REQ-001, status: covered}
    - {id: REQ-002, status: covered}
    - {id: REQ-003, status: covered}
    - {id: REQ-004, status: covered}
    - {id: REQ-005, status: covered}
    - {id: REQ-006, status: covered}
    - {id: REQ-007, status: covered}
    - {id: REQ-008, status: covered}
    - {id: AC-001, status: covered}
    - {id: AC-002, status: covered}
    - {id: AC-003, status: covered}
---

# li-an0: OpenDisplay commands, config parser, frame encoder

## Summary

Adds `LimitsCore/OpenDisplay`, which covers the plan's "Current System" OpenDisplay protocol:

- `ODCommand` and `ODReply` frame commands and decode replies.
- `ODConfigReader` and `ODConfig` read the config (`0x0040`) and parse its `0x20` display packet.
- `ODFrameEncoder` builds MONO frames and the `0x0070`/`0x0071`/`0x0072` upload, with zlib (window bits 9, through CZlib) when the display allows it.

`docs/opendisplay-protocol.md` settles the plan's two open conflicts against Firmware_Unified `72568c5` and cites the source of each answer.

Implementation commit `7b7fb4b` is in worktree `/Users/dan/limits/worktrees/li-an0`, on top of master `3ae423e`.

This step was started once before, by session gc-wisp-3argzv (step li-pied, run retired by the mayor). The mayor saved that session's uncommitted sources to `worktrees/_abandoned-li-an0-20261210T1750Z/OpenDisplay/`. This step adopted those three files after reviewing them against the firmware header. They are unchanged except for being committed. The tests and the protocol note are new.

## Intended Behavior

- **REQ-001 Commands:** opcodes are 2 bytes, big-endian (`configRead` → `00 40`). START has no payload when uncompressed and `[size:4 LE][zlib…]` when compressed. END is `00 72 <refresh>` (0 = full, 1 = fast). `ODCommand(decoding:)` reads commands back for transcripts and fakes. It refuses a START with 1–3 payload bytes (rule 11.1 (7)).
- **REQ-002 Replies:** `00 cmd [data]` is an ACK. `FF cmd …` maps to `ODRefusal`, following rule 11.2 (12):
  - refused or unknown;
  - no config (`FF 40 00 00`);
  - needs config update (`FF 70 08 00`);
  - panel busy (`FF 70 09 00`);
  - read-only (`FF 41|42 02 00`);
  - frame too long (`FF cmd FE`);
  - claim mode (`FF cmd FD`);
  - claimed (`00 cmd FE`, and the older `FE cmd` `RESP_AUTH_REQUIRED`);
  - other.

  `isSecurityRefusal` marks claim mode and claimed, the cases where rule 11.2 (5) says to stop with a message.
- **REQ-003 Config read:**
  - `ODConfigReader` reassembles chunks by number up to `total` from chunk 0. It drops an exact repeat of the previous notification.
  - It treats `FF 40 00 00` and a `total` of 0 as no config, and reports gaps, stray frames and incomplete reads.
  - CRC-16/CCITT-FALSE is computed with the length field zeroed. A mismatch shows as `crcMatches == false`, not an error (rule 11.2 (6)).
- **REQ-004 Config parse:**
  - `ODConfig` walks legacy packets by their fixed sizes and skips `0x80+` packets by their length.
  - It requires `0x01`, `0x02`, `0x04` and `0x20`, and picks the `0x20` whose payload `instance_number` is 0.
  - `ODDisplayConfig` exposes every field of the 46-byte payload: `pixel_width`, `pixel_height`, `rotation`, `color_scheme`, `transmission_modes`, `partial_update_support`, the frame layout and the reserved bytes.
- **REQ-005 Frames:**
  - `ODFrameEncoder.frame(for:display:)` checks the display. It refuses a non-MONO scheme, a non-linear layout, non-zero reserved bytes 42–45 and a zero size (rule 11.2 (8)).
  - It checks that the bitmap is the logical size, then rotates it clockwise and packs it at the native size through `MonoBitmap.frame(rotation:)` (rule 11.2 (9)).
  - `upload(for:display:)` returns an `ODUpload`: START, the DATA chunks, then END.
- **REQ-006 zlib:** compression happens only when `transmission_modes` bit 0 or 1 is set, the caller allows it, and the stream is smaller than the frame. `deflate` uses `deflateInit2(6, Z_DEFLATED, 9, 8, Z_DEFAULT_STRATEGY)` through CZlib. A compressed START carries 194 zlib bytes, so the frame is 200 bytes (the `CMD_DIRECT_WRITE_START` `@limits`). `inflate` mirrors the display for tests.
- **REQ-007 Chunking:** DATA chunks are at most 230 bytes. A caller can pass a smaller limit (`MTU − 5`); sizes outside 1–230 throw.
- **REQ-008 Conflicts:**
  - Config read frames are at most 100 bytes: rule 11.1 (5), `MAX_RESPONSE_DATA_SIZE`, `od_config_read.c`. 512 is wrong, and `CONFIG_CHUNK_SIZE` 200 applies to writes.
  - A display never ends an upload by itself (rule 11.1 (8)), so the encoder always sends END. Accepting old firmware's auto-END or late `00 72` (rule 11.2 (11)) belongs to the uploader state machine (li-eg8).
  - Both answers are recorded in `docs/opendisplay-protocol.md`.
- **AC-001:** every golden vector matches byte for byte. That covers 8 frames (2 panels × 4 rotations), uncompressed and zlib transcripts for both panels, and both config reads (with and without a repeated chunk, the CRC, packets and every `0x20` field).
- **AC-002:** the Swift deflate stream starts `18 95`, inflates with window bits 9 to the frame, and equals the generator's `.zlib` file byte for byte (same system libz 1.2.12).
- **AC-003:** the conflicts are resolved with citations (REQ-008).

| ID | Status |
| --- | --- |
| REQ-001 | covered |
| REQ-002 | covered |
| REQ-003 | covered |
| REQ-004 | covered |
| REQ-005 | covered |
| REQ-006 | covered |
| REQ-007 | covered |
| REQ-008 | covered |
| AC-001 | covered |
| AC-002 | covered |
| AC-003 | covered |

## Changed Files

- `helper/Sources/LimitsCore/OpenDisplay/ODCommand.swift`: new. `ODOpcode`, `ODEcho`, `ODRefreshMode`, `ODCommand` (encode and decode), `ODRefusal`, `ODReply`.
- `helper/Sources/LimitsCore/OpenDisplay/ODConfig.swift`: new. `ODCRC16`, `ODConfigReader`, `ODConfigPacket`, `ODConfig`, `ODDisplayConfig`.
- `helper/Sources/LimitsCore/OpenDisplay/ODFrameEncoder.swift`: new. `ODUpload`, `ODFrameEncoder` (validation, frames, uploads, deflate and inflate with window bits 9).
- `helper/Tests/LimitsCoreTests/OpenDisplayTests.swift`: new. 15 tests (19 cases): command and reply codecs, CRC check value, both config vectors, reader errors, missing packets, CRC mismatch, all 8 frames, encoder refusals, uncompressed and compressed transcripts, zlib equality and inflate, the no-zlib fallback, and smaller chunks.
- `docs/opendisplay-protocol.md`: new. The settled conflicts and a table of the protocol points the code relies on, each with its source.
- `plans/epaper-usage-display/build/task-li-an0-summary.md`: this summary.

## Verification

All commands ran in `/Users/dan/limits/worktrees/li-an0` (checked with `pwd -P`).

1. First verification command: `cd helper && swift test --filter OpenDisplay`. The first attempt failed to compile: a key-path argument inside `#expect` (`replies.allSatisfy(\.isAck)`) is a Swift Testing macro limitation. After rewriting it as a closure, the result was **pass**, "Test run with 15 tests in 1 suite passed".
2. Mutation check: computing the CRC without zeroing the length field made `od-426-mono-kit` fail on `config.crcMatches`. That shows the config tests catch the bug. The source was restored afterwards.
3. Final proof command: `cd helper && swift build && swift test`. Result: **pass**, "Build complete!" and "Test run with 146 tests in 31 suites passed".
4. Summary validation: `GC_BEAD_ID=li-369o .gc/scripts/checks/build-artifact-valid.sh`, run from the rig root and from the worktree.

## Remaining Risks

- Nothing here has run against hardware. The vectors come from py-opendisplay talking to a simulated display, and `crowpanel-42` is a synthetic config (fixtures README, Caveats).
- The byte-for-byte zlib match depends on the system libz version (1.2.12 here). The protocol only requires that the stream inflates, which a separate test checks. On a different libz, only the `stream == vector` expectation would fail.
- Old-firmware variations (auto-END, late `00 72`, NACK restart, the busy retry) and the timeouts are left to `ODUploader` (li-eg8). The encoder only produces the writes.
- PIPE_WRITE (`0x0080`), partial update (`0x0076`), IDENT parsing and `0xB1` packets are not implemented; v1 does not use them.
- A stale agent lock from the retired session gc-wisp-3argzv still names this worktree (`~/.local/state/agent-locks/claude-gc-wisp-3argzv.json`). That session is no longer running. Its lock is under 4 hours old, so it was left in place.
