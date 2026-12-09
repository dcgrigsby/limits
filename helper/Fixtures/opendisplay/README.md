# OpenDisplay golden vectors

Reference bytes for the Swift OpenDisplay code (`MonoBitmap`, `ODFrameEncoder`, `ODConfig`, `ODUploader`). The reference client [py-opendisplay](https://github.com/OpenDisplay/py-opendisplay) produced them, pinned by `spike/uv.lock`. Do not edit them by hand. To regenerate them:

```sh
cd spike && uv run python gen_golden_vectors.py
```

The generator is deterministic: a second run writes identical files. It also checks every output against code written in `spike/` from the protocol text, so a vector that disagrees with the protocol is never written. `manifest.json` lists every file with its SHA-256, size and counts, the library versions that produced it, and the Firmware_Unified commit used as the protocol reference.

The protocol reference is `OpenDisplay/Firmware_Unified` at `72568c570813e67022e0bcc7d2791eac149cd5a4`: `shared/protocol/opendisplay_protocol.h` (SECTION 11, "OpenDisplay, the standard") and `shared/protocol/opendisplay_structs.h`. "Rule 11.1 (5)" below means rule 5 of section 11.1 there.

## Files

| Path | What it is |
| --- | --- |
| `images/testcard-WxH.pbm` | Source images: the test card at each logical size (PBM P4, 1 = black). |
| `frames/testcard-WxH-rD.bin` | MONO frame bytes for a W×H panel at rotation D degrees, from `prepare_image` with no dithering. |
| `uploads/testcard-WxH-uncompressed.txt` | Full upload transcript, uncompressed: `0x0070`, `0x0071` chunks, `0x0072` with a full refresh. |
| `uploads/testcard-WxH-zlib9.txt` | The same upload compressed with zlib, `window_bits` 9. |
| `uploads/testcard-WxH.zlib` | The zlib stream inside that transcript, by itself. |
| `config/crowpanel-42.json` | Config read of a 400×300 display: notifications, CRC, packets and the parsed `0x20` fields. |
| `config/od-426-mono-kit.json` | The same for the Seeed OpenDisplay 4.26" Mono Kit (800×480). |
| `manifest.json` | Index: hashes, sizes, chunk counts, versions, provenance. |
| `captured/` | Not generated. For captures from real hardware (see below); the generator never touches it. |

The two panels are 400×300 (`crowpanel-42`) and 800×480 (`od-426-mono-kit`). The uploads and configs use rotation 0.

## The test card

`spike/odspike.py` `testcard(width, height)` draws it. Every pixel is pure black or pure white, so no threshold, gamma or dither setting can change a bit. The card fills a one-pixel border, then four quadrants:

- **Top left:** a letter F. It looks different under every rotation and every mirror, so a wrong rotation or flip shows on the panel and in the bytes.
- **Top right:** three bars at 3/4, 1/2 and 1/10 full, drawn like the dashboard's bars (outline plus fill).
- **Bottom left:** a bit-order ladder, with one black pixel per byte that moves one bit to the right on each row, which catches MSB/LSB mistakes. Below it are 1-pixel and 2-pixel checkerboards.
- **Bottom right:** hash noise, so every byte value occurs.

The card is drawn for each logical size rather than rotated, so the portrait sources (`testcard-300x400.pbm`, `testcard-480x800.pbm`) have their own layout.

## Images (`images/*.pbm`)

Binary PBM (P4). The header is exactly `P4\n<width> <height>\n`, then the rows top to bottom, 8 pixels per byte, most significant bit first, each row padded to a whole byte. **In PBM, 1 means black**, which is the opposite of MONO frames. The 300-pixel-wide portrait card has 4 padding bits per row, so decode to pixels before rotating; do not invert the raw bytes.

## Frames (`frames/*.bin`)

A MONO frame is what a display with `color_scheme` 0 expects in mode 0:

- `pixel_width × pixel_height` pixels in the **panel's native orientation** (from the `0x20` packet), rows top to bottom;
- 1 bit per pixel, most significant bit first, **1 = white, 0 = black**;
- each row padded to a whole byte with 0 bits (no padding here: 400 and 800 are multiples of 8).

A 400×300 frame is 15000 bytes and an 800×480 frame is 48000 bytes.

**Rotation.** `rotation` in the `0x20` packet is a quarter-turn index: 0, 1, 2 or 3 means 0, 90, 180 or 270 degrees. The client draws at the **logical** size (`pixel_width × pixel_height` for 0 and 180, `pixel_height × pixel_width` for 90 and 270), rotates the image **clockwise** by `rotation × 90` degrees, and packs it at the native size (rule 11.2 (9)). So `frames/testcard-400x300-r90.bin` is `images/testcard-300x400.pbm` rotated 90 degrees clockwise and then packed:

| Panel | Rotation | Source | Frame |
| --- | --- | --- | --- |
| 400×300 | 0 / 180 | `testcard-400x300.pbm` | `testcard-400x300-r0.bin`, `-r180.bin` |
| 400×300 | 90 / 270 | `testcard-300x400.pbm` | `testcard-400x300-r90.bin`, `-r270.bin` |
| 800×480 | 0 / 180 | `testcard-800x480.pbm` | `testcard-800x480-r0.bin`, `-r180.bin` |
| 800×480 | 90 / 270 | `testcard-480x800.pbm` | `testcard-800x480-r90.bin`, `-r270.bin` |

The `prepare_image` settings were `dither_mode` none, `fit` contain (no scaling, since the source is exactly the logical size) and `rotate` 0 (py-opendisplay's extra host-side rotation, which is not used). Before writing, the generator checks each frame against `np.packbits(~rot90_clockwise(black))`.

A Swift test: decode the PBM, rotate it clockwise by the rotation, pack it as MONO, and compare the result with the `.bin` byte for byte.

## Upload transcripts (`uploads/*.txt`)

There is one line per BLE frame:

```
> 0070           host write: the characteristic value, 2-byte big-endian opcode + payload
< 0070           notification from the display
```

The hex is lowercase, the lines end with `\n`, and nothing else appears in the file. `spike/odspike.py` `parse_transcript()` reads the format. Each transcript starts at the upload's START. The config read that comes before it is in `config/*.json`. py-opendisplay sent nothing else: no `0x0043`, no `0x0046`, no PIPE_WRITE.

**Uncompressed** (e.g. 400×300):

```
> 0070                       START, no payload
< 0070
> 0071 <230 frame bytes>     DATA, the frame in order, 230 bytes each (rule 11.2 (10))
< 0071
...                          (66 chunks for 15000 bytes; the last one carries 50)
> 007200                     END, refresh byte 0 = full
< 0072                       END ACK: the data is complete
< 0073                       the refresh finished (0x74 would mean it timed out)
```

**Compressed** (`-zlib9`): START carries `[00 70][uncompressed_size:4 LE]` plus the first **194** bytes of the zlib stream. That makes a 200-byte START, the most the 0x0070 `@limits` allows. The rest of the stream follows in 230-byte DATA chunks, then the same END. The zlib stream is:

- RFC 1950 zlib with an Adler-32 trailer and no preset dictionary;
- deflate level 6, `windowBits` 9 (a 512-byte window, header `18 95`), `memLevel` 8, default strategy. These are py-opendisplay's settings, and `manifest.json` records them under `uploads[].zlib`.

`uploads/testcard-WxH.zlib` is that stream on its own. It inflates with a 512-byte window to `frames/testcard-WxH-r0.bin`.

Every write gets its reply before the next write. The generator used py-opendisplay's plain stop-and-wait flow (`max_queue_size=1`), which is the one Limits v1 uses.

What the Swift tests can check:

1. **Uncompressed:** the uploader's writes and the expected replies equal the transcript, byte for byte.
2. **Compressed framing:** give the uploader `uploads/testcard-WxH.zlib` as its compressed payload. The writes must equal the `-zlib9` transcript byte for byte.
3. **Compression:** the encoder's stream must inflate (`windowBits` 9) to the frame. A byte-for-byte match with the `.zlib` file is expected when the stream comes from the same zlib with the same parameters: `deflateInit2(level 6, Z_DEFLATED, 9, 8, Z_DEFAULT_STRATEGY)` on macOS's system libz (1.2.12 here, `manifest.json` `generator.zlib`). Both this Python and a Swift `CZlib` target link that library. The protocol requires only that the stream inflates, so treat a mismatch on another zlib build as a version difference, not a bug. Apple's Compression framework (`COMPRESSION_ZLIB`) cannot be used: it writes raw deflate and has no window-size setting.

## Config reads (`config/*.json`)

Each file is one config read. For mode 0, the client sends `[00 40]` and the display answers with notifications of at most 100 bytes (rule 11.1 (5), `MAX_RESPONSE_DATA_SIZE`):

```
chunk 0:  00 40 | 00 00 | total:2 LE | first 94 bytes of the config
chunk n:  00 40 | n:2 LE |              next 96 bytes (or fewer, for the last chunk)
```

The no-config answer is `ff 40 00 00`. Firmware_Unified `shared/core/od_config_read.c` splits the config this way. (`CONFIG_CHUNK_SIZE`, 200, applies to config writes, not reads.)

| Key | Meaning |
| --- | --- |
| `request_hex` | The command: `0040`. |
| `notifications_hex` | The display's notifications, in order. |
| `notifications_with_repeat_hex` | The same, with chunk 0 delivered twice, as a Bluetooth stack can do. A reader drops an exact repeat (rule 11.2 (6)); py-opendisplay reads the same config from both lists. |
| `config_hex` | The reassembled config: `total` bytes. |
| `config_length` | `total`. |
| `length_field` | The config's own leading `uint16` LE: 0 for `crowpanel-42` (py-opendisplay's `serialize_config`, as `opendisplay write-config` stores it) and the real total for `od-426-mono-kit` (as the web toolbox stores it). **Readers must not rely on it**; use `total` from chunk 0. |
| `config_version` | Byte 2: 1. |
| `crc16` | The CRC in the last 2 bytes, as `0x`-hex. |
| `crc16_if_length_field_not_zeroed` | A negative check: the value you get if you forget to zero the length field. It differs from `crc16` only when `length_field` is not 0 (the kit). |
| `packets` | Each packet: `offset` in the config, header `number`, `type`, `header_length`, `payload_length`. |
| `display_packet_offset`, `display_payload_hex` | Where the `0x20` packet is, and its 46-byte payload. |
| `display` | The `0x20` fields at their offsets (table below), in wire order. |
| `description`, `provenance` | Where the values come from (see Caveats). |

**Container.** The stored config is `[length:2 LE][version:1][packets...][crc:2 LE]`. Packet types `0x00`–`0x7F` are `[number][type][payload]`, with the payload size fixed by the type: `0x01` 22, `0x02` 22, `0x04` 30, `0x20` 46, `0x21` 22, `0x23`–`0x25` 30, `0x26` 160, `0x27` 64, `0x28`–`0x2B` 32. Types `0x80`–`0xFF` are `[number][type][length:2 LE][body]`; skip them by their length. Ignore the header `number`: mode 0 uses the `0x20` packet whose **payload** says `instance_number` 0. A config must contain `0x01`, `0x02`, `0x04` and `0x20` (rule 11.2 (6)).

**CRC.** CRC-16/CCITT-FALSE: poly `0x1021`, init `0xFFFF`, no reflection, no final XOR. It is computed over the whole config except the CRC itself, **with bytes 0–1 (the length field) taken as zero**, and stored little-endian. Its check value for `123456789` is `0x29B1`. A client MAY check it; a mismatch SHOULD be logged, not treated as fatal (rule 11.2 (6)). py-opendisplay does not check it, but the generator does.

**The `0x20` display payload** (46 bytes, integers little-endian; `struct DisplayConfig` in `opendisplay_structs.h`):

| Offset | Size | Key in `display` | Firmware name | Notes |
| --- | --- | --- | --- | --- |
| 0 | 1 | `instance_number` | same | Mode 0 uses 0. |
| 1 | 1 | `display_technology` | same | |
| 2 | 2 | `panel_ic_type` | same | |
| 4 | 2 | `pixel_width` | same | Native orientation. |
| 6 | 2 | `pixel_height` | same | Native orientation. |
| 8 | 2 | `active_width_mm` | same | |
| 10 | 2 | `active_height_mm` | same | |
| 12 | 2 | `tag_type` | `legacy_tag_type` | |
| 14 | 1 | `rotation` | same | 0–3 quarter turns, clockwise. |
| 15–19 | 1 each | `reset_pin`, `busy_pin`, `dc_pin`, `cs_pin`, `data_pin` | same | 0xFF = none. |
| 20 | 1 | `partial_update_support` | same | |
| 21 | 1 | `color_scheme` | same | 0 = MONO. |
| 22 | 1 | `transmission_modes` | same | Bit 0 inflates zlib (bit 1 is a deprecated alias), 0x04 G5, 0x08 direct write, 0x10 PIPE_WRITE, 0x80 clear on boot. |
| 23 | 1 | `clk_pin` | same | |
| 24 | 7 | `reserved_pins` (hex) | `cs_pin_2`, `aux_pin_1` … `aux_pin_6` | |
| 31 | 2 | `full_update_mC` | same | |
| 33 | 1 | `frame_split` | same | Frame layout, bytes 33–41: all 0 means a linear frame. |
| 34 | 1 | `frame_scan` | same | |
| 35 | 2 | `part_width` | same | |
| 37 | 2 | `part_stride` | same | |
| 39 | 1 | `plane_invert` | same | |
| 40 | 1 | `pixel_pack` | same | |
| 41 | 1 | `row_order` | same | |
| 42 | 4 | `reserved` (hex) | `reserved[4]` | Must be 0. A client refuses a config with any non-zero byte here (rule 11.2 (8)). |

The generator parses this layout itself and checks that it gives the same values as py-opendisplay's parser.

## Protocol points the vectors settle

- **Config read frames are at most 100 bytes** (`MAX_RESPONSE_DATA_SIZE`, rule 11.1 (5)), not 200.
- **The display never ends an upload by itself** (rule 11.1 (8)): the client always sends `0x0072`. Clients must still accept old firmware that answers the last DATA with `00 72` (auto-END: send no END, wait for `0x73`/`0x74`) or sends a late `00 72` just before `00 73` (rule 11.2 (11)). The transcripts show only the standard flow.
- **Compression only when allowed:** a client compresses only when `transmission_modes` bit 0 or 1 is set, and retries once uncompressed after `ff 70` (rule 11.2, MAY). Both configs set bit 0.
- **PIPE_WRITE:** the 4.26" kit sets `transmission_modes` bit 4 (`0x19`). py-opendisplay with default settings would upload to it with PIPE_WRITE (`0x0080`). These vectors use the plain `0x0070`–`0x0072` flow (`max_queue_size=1`).
- **IDENT:** rule 11.2 (4) says a client identifies the display with `0x0046` (old firmware may answer `ff 46` or nothing within 2 s). py-opendisplay 8.13 does not send it before an upload, so the transcripts do not include it.

## Caveats

- **`crowpanel-42` is synthetic.** Its display packet follows Firmware_Unified's `displays/ep42-400x300.yaml` (`panel_ic_type` 2, 84×63 mm), but the CrowPanel has no board preset yet. The board fields are placeholders: ESP32-S3, DIY manufacturer, USB power, every pin 0xFF, `transmission_modes` 0x01. Replace it with a capture once the firmware port runs.
- **`od-426-mono-kit` comes from presets, not a device:** `boards/opendisplay-426-mono-kit.yaml` and `displays/ep426-800x480.yaml`, plus its LED and buttons. Power fields the presets do not give are 0.
- **Nothing here has been on hardware yet.** The transcripts come from py-opendisplay talking to a simulated display that follows rules 11.1 (5), (7), (8), (9) and (10).

## Captures from real hardware

`spike/push_test_image.py` writes the same formats, so a capture can sit next to the generated vectors:

```sh
cd spike
uv run python push_test_image.py --record ../helper/Fixtures/opendisplay/captured/<name>-upload.txt \
    --save-config ../helper/Fixtures/opendisplay/captured/<name>.json
```

Put captures in `captured/`. The generator removes stray files in `images/`, `frames/`, `uploads/` and `config/`, but never touches `captured/`. A capture's transcript holds the whole session, starting with the config read. To compare it with `uploads/*.txt`, take the lines from the first `> 0070`. The transcript records every write and every notification py-opendisplay reads. A stale notification that the Bluetooth layer discards is not recorded; py-opendisplay logs it, and `--verbose` shows that log. `spike/check_push_offline.py` checks that, against the simulated display, the script reproduces the committed transcripts and config vectors.
