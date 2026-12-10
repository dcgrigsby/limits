# OpenDisplay protocol notes

The points `helper/Sources/LimitsCore/OpenDisplay` depends on, and where each one comes from. The reference is `OpenDisplay/Firmware_Unified` at `72568c570813e67022e0bcc7d2791eac149cd5a4`: `shared/protocol/opendisplay_protocol.h` (SECTION 11, "OpenDisplay, the standard"), `shared/protocol/opendisplay_structs.h` and `shared/core/od_config_read.c`. "Rule 11.1 (5)" means rule 5 of section 11.1 in `opendisplay_protocol.h`. The golden vectors in `helper/Fixtures/opendisplay` were generated against the same commit (see the README there).

## Conflicts the plan left open

The implementation plan ("Current System", OpenDisplay protocol) asked for two points to be settled against the firmware headers before any code was written.

### Config read chunk size: 100 bytes, not 512 (and not 200)

A config read (`0x0040`) is answered in notifications of **at most 100 bytes each, headers included**:

```
chunk 0:  00 40 | 00 00 | total:2 LE | data   (94 data bytes when full)
chunk n:  00 40 | n:2 LE |              data   (96 data bytes when full)
```

- Rule 11.1 (5): "ANSWER 0x0040 with the stored config ... frames of at most 100 bytes, [0x00][0x40][chunk:2][total:2 on chunk 0][data]. No config: [0xFF][0x40][0x00][0x00]."
- `CMD_CONFIG_READ` `@limits`: "each frame's data <= MAX_RESPONSE_DATA_SIZE (100) minus its header", with `#define MAX_RESPONSE_DATA_SIZE 100u`.
- `od_config_read.c` splits the config this way.
- `CONFIG_CHUNK_SIZE` (200) applies to config **writes** (`0x0041`/`0x0042`), not to reads. The 512 figure appears nowhere in the header.

The reader does not depend on the chunk size anyway: it reassembles by chunk number until `total` bytes have arrived, and drops an exact repeat of the previous notification (rule 11.2 (6)). It treats `FF 40 00 00` and a `total` of 0 as "no config" (rule 11.2 (6), and the 2.x note in `CMD_CONFIG_READ`).

### Does a display end an uncompressed upload by itself? No.

- Rule 11.1 (8): "NEVER END AN UPLOAD BY ITSELF: wait for the client's 0x72."
- Rule 11.2 (10): the client sends `[00 70]`, then exactly the frame size in DATA chunks, then `[00 72 00]`.

So `ODFrameEncoder` always ends an upload with `0x0072`. Old firmware may still answer the last DATA with `00 72` (auto-END) or send a late `00 72` just before `00 73`. Rule 11.2 (11) says a client accepts both: after an auto-END it sends no END and waits for `0x73`/`0x74`. Handling those replies belongs in the upload state machine (`ODUploader`, li-eg8), not in the encoder.

## Other points the code relies on

| Point | Answer | Source |
| --- | --- | --- |
| Opcode byte order | 2 bytes, big-endian (`0x0040` → `00 40`); replies echo only the low byte | `opendisplay_protocol.h` UNIVERSAL FRAMING |
| Reply shapes | `00 cmd [data]` success; `FF cmd [err...]` refusal | rule 11.2 (12) |
| Refusal mapping | `FF 70 08 00` needs config update; `FF 70 09 00` busy (retry once after ≥ 5 s); `FF 41/42 02 00` config read-only; `FF cmd FE` (3 bytes) frame too long; `FF cmd` refused or unknown; anything else fails | rule 11.2 (12) |
| Security refusals | `FF cmd FD` claim mode (try later); `00 cmd FE` claimed (needs the owner's key). Pre-3.x firmware sends `FE cmd` (`RESP_AUTH_REQUIRED`) instead. | rules 11.1 (12), 11.2 (5); "AUTH GATING" in `opendisplay_protocol.h` |
| Config CRC | CRC-16/CCITT-FALSE over the config without its CRC, length field (bytes 0–1) taken as zero, stored LE. A mismatch is logged, not fatal. | rule 11.2 (6); fixtures README |
| Required packets | `0x01`, `0x02`, `0x04`, `0x20`; mode 0 uses the `0x20` whose payload has `instance_number` 0 | rule 11.2 (6) |
| `0x20` fields | `pixel_width` @4, `pixel_height` @6, `rotation` @14, `partial_update_support` @20, `color_scheme` @21, `transmission_modes` @22, frame layout @33–41, reserved @42–45 | `struct DisplayConfig`, rule 11.2 (7) |
| Refuse rather than guess | non-MONO scheme (v1), non-linear frame layout, any non-zero byte in 42–45 | rule 11.2 (8) |
| Frame packing | rotate clockwise by `rotation × 90°`, pack MSB-first at native size, rows padded with 0 bits, 1 = white | rule 11.2 (9), 11.6 |
| DATA chunk size | at most 230 bytes on BLE; a smaller MTU chunks at `MTU − 5` | rules 11.1 (7), 11.2 (2), (10) |
| Compression | only when `transmission_modes` bit 0 (or its deprecated alias, bit 1) is set; zlib RFC 1950, window ≤ 9 bits, no dictionary; START is `[00 70][size:4 LE][zlib…]` | rule 11.1 (10), 11.1 MAY "COMPRESSION" |
| START size | ≤ 200 bytes, so a compressed START carries 194 zlib bytes | `CMD_DIRECT_WRITE_START` `@limits` |
| Refresh result | `00 73` done, `00 74` BUSY never released; within 120 s of END | rule 11.1 (7) |
