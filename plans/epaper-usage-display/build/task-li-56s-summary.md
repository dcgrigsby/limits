---
schema: gc.build.implementation-summary.v1
title: "li-56s: Python spike project and golden vectors"
workflow:
  id: li-p8ku
  formula: do-work
methodology:
  pack: gascity
  name: build-basic
producer:
  formula: do-work
  stage: implement
  attempt: 1
status: approved
source_anchor: li-56s
step_bead: li-ky6r
worktree: /Users/dan/limits/worktrees/li-56s
base_revision: 192caeb21f67071b1ca2c3f0ec0e5de7368e6b42
created_at: "2026-12-09T22:10:33Z"
updated_at: "2026-12-10T03:05:00Z"
trace:
  upstream:
    - path: beads/li-56s
      hash: "bead:li-56s"
      ids: [REQ-001, REQ-002, REQ-003, REQ-004, REQ-005, REQ-006, REQ-007, REQ-008, REQ-009, REQ-010, REQ-011, REQ-012]
    - path: plans/epaper-usage-display/tasks.md
      hash: "git:192caeb21f67071b1ca2c3f0ec0e5de7368e6b42"
    - path: plans/epaper-usage-display/implementation-plan.md
      hash: "git:192caeb21f67071b1ca2c3f0ec0e5de7368e6b42"
    - path: helper/Fixtures/opendisplay/README.md
      hash: "sha256:cc188d3f78349127d83c2f3c926333970e7b0a7ee5770ec20229d5d5796994b7"
    - path: helper/Fixtures/opendisplay/config/crowpanel-42.json
      hash: "sha256:d053f15190a9a0706af985899640dc13d1b3f67a2ae1178c7223edcebb62faaf"
    - path: helper/Fixtures/opendisplay/config/od-426-mono-kit.json
      hash: "sha256:3789ed60db55a3f65e1829f15bb5fe47a499cf15a91f1b1f5ebf00618caea1c1"
    - path: helper/Fixtures/opendisplay/frames/testcard-400x300-r0.bin
      hash: "sha256:5602c22ad27af461721c7c2a23d0008489236ae479a63eed39498c642e3366df"
    - path: helper/Fixtures/opendisplay/frames/testcard-400x300-r180.bin
      hash: "sha256:9542b23cf3517361d4172ab548efc5f2958daae3a7ac8af224cd78bfe3660e6b"
    - path: helper/Fixtures/opendisplay/frames/testcard-400x300-r270.bin
      hash: "sha256:6ac53eeca187e82502af604e108b59775d5769507f3965d329e89a1640dac08b"
    - path: helper/Fixtures/opendisplay/frames/testcard-400x300-r90.bin
      hash: "sha256:790ea609a90b1a23d47a86156212894212adc9f57734cf50c1112a88ed33b0aa"
    - path: helper/Fixtures/opendisplay/frames/testcard-800x480-r0.bin
      hash: "sha256:f8c5df602e8bf74007358a079f1e60b2ebfe762ae072546ba160f242892a629f"
    - path: helper/Fixtures/opendisplay/frames/testcard-800x480-r180.bin
      hash: "sha256:843b7d591388300db33f04b232bc7a15078ebc027b17944fd7c26fcfffdd7998"
    - path: helper/Fixtures/opendisplay/frames/testcard-800x480-r270.bin
      hash: "sha256:91e4091b61d74bd17a4f197a26163cda83c2f118fcc16b9b33661ed83c453dfe"
    - path: helper/Fixtures/opendisplay/frames/testcard-800x480-r90.bin
      hash: "sha256:d7b90007641e423b300bb882550cdea9584a9a54278b2eb27e34a55637bc3249"
    - path: helper/Fixtures/opendisplay/images/testcard-300x400.pbm
      hash: "sha256:2814306b683fc09282918893de07a46ceabcfa15f1f437115b3f8b2b595bedb3"
    - path: helper/Fixtures/opendisplay/images/testcard-400x300.pbm
      hash: "sha256:a5b36d865be4a4cca5ed55468b46c5ee75f84d54c7c71851e7eb5f4b7b15ca67"
    - path: helper/Fixtures/opendisplay/images/testcard-480x800.pbm
      hash: "sha256:d70185e40ca24bd1a75be2b8451dc2352ceb6b8977e6b9a52f63ae75f263b94e"
    - path: helper/Fixtures/opendisplay/images/testcard-800x480.pbm
      hash: "sha256:570d3000154ebf67e8046a970124099d28e6b7d41afbc535a043ef2b0b206ffe"
    - path: helper/Fixtures/opendisplay/manifest.json
      hash: "sha256:88fd2ccb93655b2ebb7c2703a4a2fd99a7506e31dbc72cb88c1f09cd54240e2a"
    - path: helper/Fixtures/opendisplay/uploads/testcard-400x300-uncompressed.txt
      hash: "sha256:6574987d8a448c55ebbbf03e24bb912a15d95e534fc3a2057918e1b927cdbef4"
    - path: helper/Fixtures/opendisplay/uploads/testcard-400x300-zlib9.txt
      hash: "sha256:27161c1c9c8782d4e4d6c3f044d444af268cab8cf868413423b67490e7837a5d"
    - path: helper/Fixtures/opendisplay/uploads/testcard-400x300.zlib
      hash: "sha256:132c3da95075a8b3aaebdff6797693bbec0d41b62f369e4ba1186132bb8a340e"
    - path: helper/Fixtures/opendisplay/uploads/testcard-800x480-uncompressed.txt
      hash: "sha256:d12bc8951b69a7c81d53f695e6e06937a01dd0be01338230fcaced7cac46a27c"
    - path: helper/Fixtures/opendisplay/uploads/testcard-800x480-zlib9.txt
      hash: "sha256:1688e086f987f9edcb47743167052fa6076dee36bd535abeff3679d2cf06774c"
    - path: helper/Fixtures/opendisplay/uploads/testcard-800x480.zlib
      hash: "sha256:ff9a4050b680995725f34d2ba4275eade158b5556023a9fdc6d464ecebc87e63"
    - path: spike/.gitignore
      hash: "sha256:e5fb677fd9601b35dc1cd065df56888b0891a71e0c0228b22a440363cce0f2d3"
    - path: spike/.python-version
      hash: "sha256:02e735b3dfe1c32833eb550b7ff8ffa17f5f2bc3fa1e7bae61a8f5a3883ce398"
    - path: spike/README.md
      hash: "sha256:088d67742a92ec2eabf63b56f6e35880fc2805fc60ea9643c0164854be48fc2d"
    - path: spike/check_push_offline.py
      hash: "sha256:65c2b5f8305e5e6eb81de97e2eee6fa728e16853f776c426aa0c46e6f012045c"
    - path: spike/gen_golden_vectors.py
      hash: "sha256:90caea40cb96d3420947b5b0c1047119d7e7ecd4da90c59d27016ed225c38777"
    - path: spike/odspike.py
      hash: "sha256:413ad3f14bde709538a75e42f2ff8a62ddba9ad66c1a1aa2e2c687a5a5b37d30"
    - path: spike/push_test_image.py
      hash: "sha256:9f7cb99bd0821732e3a7813f6470b569ef72347671328b5c98b269dd66d29ee9"
    - path: spike/pyproject.toml
      hash: "sha256:76e35785065d4fd49f8175521fd9c9d51ab40c80cb64169c7188e0930e6b9972"
    - path: spike/uv.lock
      hash: "sha256:b1b46e3a5096c8157700fbb9d1a7a674d4b279fc05202228c6cae813261b677e"
  coverage:
    - id: REQ-001
      status: covered
    - id: REQ-002
      status: covered
    - id: REQ-003
      status: covered
    - id: REQ-004
      status: covered
    - id: REQ-005
      status: covered
    - id: REQ-006
      status: covered
    - id: REQ-007
      status: covered
      rationale: "Implemented and checked offline against a simulated display; not run on Bluetooth hardware, which the hardware spike does."
    - id: REQ-008
      status: covered
    - id: REQ-009
      status: covered
    - id: REQ-010
      status: covered
    - id: REQ-011
      status: covered
    - id: REQ-012
      status: covered
---

# Implementation summary: li-56s, Python spike project and golden vectors

## Summary

This step created `spike/` as a uv project (Python 3.13, py-opendisplay pinned to `8.13.*` and locked at 8.13.1). It contains:

- **`gen_golden_vectors.py`:** deterministically writes 21 golden-vector files to `helper/Fixtures/opendisplay/`:
  - MONO frames from `prepare_image` with no dithering, at 400×300 and 800×480 in all four rotations, plus their source images;
  - upload transcripts (`0x0070`, `0x0071` chunks, `0x0072` full refresh), uncompressed and with zlib window_bits 9, plus the raw zlib streams;
  - config-read vectors with the 100-byte notification chunks, the CRC-16/CCITT and the parsed `0x20` fields;
  - `manifest.json`.
- **`push_test_image.py`:** scans for OpenDisplay displays over Bluetooth and uploads a PNG or the test card. `--help` imports nothing from Bluetooth.
- **`check_push_offline.py`:** checks `push_test_image.py` without hardware.
- **`odspike.py`:** code the scripts share.
- **`helper/Fixtures/opendisplay/README.md`:** describes every vector file and format for the Swift tests.

Every vector is checked against code written from the protocol text before it is written, and a regeneration from nothing reproduces the committed bytes exactly. The source was first committed as `60b3f64` on `0835c87` (step li-dka, root li-5p5). For this run (root li-p8ku, step li-ky6r), prepare-worktree li-zixx replayed it unchanged as `0324d21` on rig master `192caeb` in the detached worktree `/Users/dan/limits/worktrees/li-56s`. This step re-verified it without changing the source; the only edit is this summary.

## Intended Behavior

**The uv project (`spike/`).**

- **`.python-version`:** 3.13. uv provides CPython 3.13.7, and nothing is installed globally.
- **`pyproject.toml`:** `py-opendisplay==8.13.*` (MIT), with `[tool.uv] package = false`, since this is a script project.
- **`uv.lock`:** locks 29 packages, including py-opendisplay 8.13.1, numpy 2.5.5, pillow 13.0.0, epaper-dithering 7.1.0, bleak 3.1.0 and cryptography 51.0.1.
- **`.gitignore`:** keeps `.venv/` and Python caches out. The base revision has no root rule for them, because li-dzk's `.gitignore` is not merged yet.

**`gen_golden_vectors.py`** writes `helper/Fixtures/opendisplay/` (or `--out DIR`):

- **(a) Frames.** A black-and-white test card (`odspike.testcard`) is drawn at each logical size and saved as PBM in `images/`. The card has a border, a chiral F, three usage bars, a bit-order ladder, 1-pixel and 2-pixel checkerboards, and hash noise. `prepare_image(dither_mode=NONE, fit=CONTAIN, rotate=0, compress=True)` packs it for rotation indexes 0 to 3 into `frames/testcard-{400x300,800x480}-r{0,90,180,270}.bin`: 15000 and 48000 bytes, MSB first, 1 = white. Each frame must equal an independent packer, `np.packbits(~rot90_clockwise(card))`. Each compressed stream must have the zlib header `18 95`, inflate with a 512-byte window, and equal `zlib.compressobj(6, DEFLATED, 9, 8)`. Each PBM must decode through Pillow back to the same pixels.
- **(b) Upload transcripts.** `uploads/testcard-WxH-{uncompressed,zlib9}.txt` record py-opendisplay's own `OpenDisplayDevice` (`max_queue_size=1`, the plain flow Limits v1 uses) running `upload_image(FULL)` against `SimulatedDisplay`. The simulated display keeps rules 11.1 (5), (7), (8), (9) and (10) of Firmware_Unified's `opendisplay_protocol.h`. It is stricter than real firmware: it also rejects extra bytes, a bad inflate and a refresh byte other than 0. `RecordingTransport` records each frame as a `> hex` or `< hex` line.
  - The display must receive exactly the prepared frame.
  - The writes must equal a framing built from the header's budgets: a START of at most 200 bytes (`[00 70][size:4 LE]` plus 194 zlib bytes), DATA payloads of 230 bytes, and END `00 72 00`.
  - The replies must be `0070`, one `0071` per DATA, `0072`, `0073`.
  - `uploads/testcard-WxH.zlib` holds the raw stream.
- **(c) Config reads.** `config/{crowpanel-42,od-426-mono-kit}.json` hold:
  - the notifications py-opendisplay read, chunked as `od_config_read.c` does (at most 100 bytes: `[00 40][chunk:2][total:2 on chunk 0]`);
  - a variant with chunk 0 repeated, which py-opendisplay must also read, logging the one warning it is expected to log;
  - the reassembled config, its length field, version and CRC-16/CCITT-FALSE (computed with the length field zeroed and checked by two implementations), plus the CRC you would get without zeroing, as a negative check;
  - the packet walk, and the 46-byte `0x20` payload with its fields.

  The fields come from a parser written here from `struct DisplayConfig`, which must agree with py-opendisplay's. The CrowPanel config leaves its length field at 0; the kit's carries the real total.
- **Determinism and hygiene.** The output contains no timestamps or absolute paths, and the manifest records only the Python major.minor version. Any unexpected warning from py-opendisplay aborts the run before anything is written. Stray files in the generator's own subdirectories are removed; `captured/` is never touched.
- **`manifest.json`.** Holds each file's SHA-256 and counts, the library and zlib versions (1.2.12), and the protocol reference: Firmware_Unified `72568c570813e67022e0bcc7d2791eac149cd5a4`.

**`push_test_image.py`** (for the hardware spike):

- It scans with `discover_devices_with_adv`, shows battery and temperature, and picks the only display, or the one named by `--device NAME|ADDRESS`.
- It refuses displays in claim mode or claimed by an owner before connecting (rule 11.2 (5)).
- It uploads a Pillow-readable image (PNG), or the test card at the display's logical size.
- Options: `--dither`, `--fit`, `--refresh full|fast`, `--no-compress`, `--pipe` (otherwise `max_queue_size=1`), `--no-upload` and `--verbose`.
- It prints connect, config-read, upload (START to END ACK) and refresh (END ACK to `0x73`/`0x74`) times.
- `--record` and `--save-config` write the fixture formats. It checks output paths before scanning, so a bad path cannot lose a capture.
- Imports are lazy, so `--help` loads no Bluetooth, numpy, Pillow or py-opendisplay module.

**`check_push_offline.py`** runs the real `push_test_image.run()` with the scan and `BLEConnection` replaced by the simulated display.

**`helper/Fixtures/opendisplay/README.md`** covers:
- the formats, the PBM vs MONO polarity and the rotation semantics, with the source-to-frame table;
- the transcript grammar, START/DATA/END framing and zlib parameters;
- the config JSON keys, the container and 0x80+ packet rules, the CRC definition (check value `0x29B1`), and the `0x20` offset table with the firmware's names;
- the protocol points the vectors settle, and what the Swift tests should compare byte for byte (uncompressed transcripts, compressed framing from the `.zlib` file) versus by inflating (their own zlib output);
- caveats, and where hardware captures go.

**Decisions made without asking (headless):**
- "The supported rotations" means all four rotation indexes.
- "Fixed test images" is a generated test card, committed as PBM, so the Swift tests need no PNG decoder.
- There is one config vector per panel size.
- "Uploads a PNG" means any Pillow-readable image, with the test card as the default.
- Where py-opendisplay and the protocol text disagree, the vectors record py-opendisplay's bytes and the README states the difference: py-opendisplay sends no `0x0046` IDENT, and the kit's PIPE_WRITE is turned off by `max_queue_size=1`.
- The protocol conflicts noted during research were settled against Firmware_Unified `72568c5`: config-read frames are at most 100 bytes, and the display never ends an upload by itself.

| ID | Requirement | Status | Evidence |
| --- | --- | --- | --- |
| REQ-001 | spike/ is a uv project with .python-version 3.13, pyproject.toml and uv.lock | covered | spike/.python-version, spike/pyproject.toml, spike/uv.lock; uv sync builds .venv with CPython 3.13.7 |
| REQ-002 | py-opendisplay pinned to 8.13.x (MIT) | covered | pyproject py-opendisplay==8.13.*; uv.lock locks 8.13.1; manifest.json generator versions |
| REQ-003 | gen_golden_vectors.py deterministically writes to helper/Fixtures/opendisplay/ | covered | 21 files; two scratch runs identical (diff -r); regeneration from nothing identical to the staged files |
| REQ-004 | (a) MONO frames from prepare_image, no dithering, fixed test images at 400x300 and 800x480, supported rotations | covered | frames/*.bin (8), images/*.pbm (4); checked against an independent packer |
| REQ-005 | (b) Full upload sequence 0x0070, 0x0071 chunks, 0x0072 full; uncompressed and zlib window_bits 9 | covered | uploads/*-uncompressed.txt, uploads/*-zlib9.txt, uploads/*.zlib; framing and zlib checks |
| REQ-006 | (c) Config-read response split into chunks, with CRC16-CCITT and parsed 0x20 display fields | covered | config/crowpanel-42.json, config/od-426-mono-kit.json |
| REQ-007 | push_test_image.py scans for OpenDisplay devices and uploads a PNG, for the hardware spike | covered | spike/push_test_image.py; check_push_offline.py 10 of 10 PASS; not run on hardware |
| REQ-008 | Use uv run; install nothing globally | covered | Every command ran through uv run or spike/.venv; no global installs |
| REQ-009 | Verification command passes | covered | First verification command and final proof below: exit 0 |
| REQ-010 | gen_golden_vectors.py regenerates identical files on a second run | covered | 0 written, 21 unchanged on rerun; regeneration from nothing gives git diff exit 0 |
| REQ-011 | The vectors and a README describing them are committed | covered | helper/Fixtures/opendisplay/README.md and 21 generated files in the commit |
| REQ-012 | push_test_image.py --help works without hardware | covered | Exit 0; no bleak, opendisplay, numpy or PIL module loaded |

## Changed Files

All files are new; nothing existing was modified.

- `spike/.python-version`
- `spike/.gitignore`
- `spike/pyproject.toml`
- `spike/uv.lock`
- `spike/README.md`
- `spike/odspike.py`
- `spike/gen_golden_vectors.py`
- `spike/push_test_image.py`
- `spike/check_push_offline.py`
- `helper/Fixtures/opendisplay/README.md` (written by hand)
- `helper/Fixtures/opendisplay/manifest.json` (generated)
- `helper/Fixtures/opendisplay/images/testcard-{300x400,400x300,480x800,800x480}.pbm` (generated)
- `helper/Fixtures/opendisplay/frames/testcard-{400x300,800x480}-r{0,90,180,270}.bin` (generated)
- `helper/Fixtures/opendisplay/uploads/testcard-{400x300,800x480}-{uncompressed,zlib9}.txt` and `testcard-{400x300,800x480}.zlib` (generated)
- `helper/Fixtures/opendisplay/config/{crowpanel-42,od-426-mono-kit}.json` (generated)
- `plans/epaper-usage-display/build/task-li-56s-summary.md` (this summary)

`spike/.venv/` exists in the worktree but is ignored and not committed.

## Verification

### Re-verification for root li-p8ku (step li-ky6r, 2026-12-10)

The worktree HEAD was `0324d21` on `192caeb`, the tree was clean, and `pwd -P` was `/Users/dan/limits/worktrees/li-56s`.

- **First verification command:** `cd spike && uv run python gen_golden_vectors.py && git diff --exit-code ../helper/Fixtures/opendisplay`. **Result: pass, exit 0** ("0 written, 21 unchanged").
- `uv run python push_test_image.py --help`: exit 0.
- `uv run python check_push_offline.py`: exit 0, with every check PASS.
- Every summary `sha256:` upstream hash matches the file in the worktree (0 mismatches).
- **Final proof command:** `cd spike && rm -rf ../helper/Fixtures/opendisplay && uv run python gen_golden_vectors.py && git diff --exit-code -- ../helper/Fixtures/opendisplay ':!../helper/Fixtures/opendisplay/README.md'; echo "final proof exit=$?"`. **Result: pass.** "21 written, 0 unchanged", and `git diff` exits 0 for all 21 generated files. The hand-written README, which the generator never writes, was restored with `git checkout`. After that, `git diff --exit-code HEAD -- helper/Fixtures/opendisplay` exits 0 and `git status --porcelain` is empty.

### Original run (step li-dka, base 0835c87)

All commands ran inside the worktree. `pwd -P` was checked to be `/Users/dan/limits/worktrees/li-56s` or its `spike/` subdirectory before each command.

**First verification command:** `cd spike && uv run python gen_golden_vectors.py && git diff --exit-code ../helper/Fixtures/opendisplay`

- **Result: pass, exit 0.** The generator printed "21 files, 576518 bytes ...: 0 written, 21 unchanged".
- The fixtures were staged before this run, so `git diff` compared the regenerated files with the index rather than ignoring untracked files. `git status --porcelain --untracked-files=all` then showed only staged additions.

**Other checks:**

- **Generator self-checks** run on every generation; any failure aborts the run before writing:
  - frames equal the independent packer;
  - PBM files round-trip through Pillow;
  - zlib streams have header `18 95`, inflate at wbits 9 and equal level 6 / wbits 9 / memLevel 8;
  - uploads equal the framing built from the header's budgets, with the expected replies in order;
  - the display received exactly the prepared frame;
  - config notifications reassemble, py-opendisplay reads the variant with the repeated chunk (with its one expected warning), the CRC agrees across two implementations, and the firmware-layout `0x20` parse equals py-opendisplay's.
- **Determinism across processes:** two separate runs into scratch directories gave identical trees (`diff -r`).
- **`uv run python check_push_offline.py`:** 10 of 10 PASS, exit 0.
  - For both panels, compressed and uncompressed, the upload `push_test_image.py` recorded equals the committed transcript, and `--save-config` equals the committed config vector.
  - Displays with `claim_mode` and `session_required` are refused with exit 1.
- **`uv run python push_test_image.py --help`:** exit 0, full usage printed. Calling `main(['--help'])` in-process left `bleak`, `opendisplay`, `numpy` and `PIL` unloaded.
- **Bad output path:** `--record` into a missing directory returns exit 2 before scanning.
- **Extended packets:** `walk_packets` skips a `0xB2` packet by its 2-byte length, and the config vector still builds.
- **CRC check value:** `crc16_ccitt_false(b"123456789")` is `0x29b1`, and py-opendisplay's `calculate_config_crc` zeroes the length field the same way.
- **Syntax:** `python -m py_compile` passed on all four scripts.
- **`git check-ignore -v spike/.venv/`:** matched by `spike/.gitignore:3:.venv/`.
- **Fixture binaries:** `git check-ignore` matched none of the `*.bin` or `*.zlib` files (exit 1), so they are committed.

**Final proof command:** `cd spike && rm -rf ../helper/Fixtures/opendisplay/images ../helper/Fixtures/opendisplay/frames ../helper/Fixtures/opendisplay/uploads ../helper/Fixtures/opendisplay/config ../helper/Fixtures/opendisplay/manifest.json && uv run python gen_golden_vectors.py && git diff --exit-code ../helper/Fixtures/opendisplay; echo "final proof exit=$?"`

- **Result: pass.** "21 written, 0 unchanged", then `final proof exit=0`.
- Every generated file was deleted and regenerated from nothing, and the result is byte-identical to the staged index, which is exactly what the commit contains. `git status --porcelain --untracked-files=all` showed nothing but the staged additions.

## Remaining Risks

- **Not run on hardware.** No display was available. `push_test_image.py`'s Bluetooth path (scan, `BLEConnection`, the real GATT timing) is untested; the offline check replaces exactly the scan and the connection. On macOS the first scan needs the Bluetooth permission for the terminal app.
- **The config vectors are generated, not captured.** The plan's golden-vector item says "reassembly of a captured config read".
  - `crowpanel-42` is synthetic. Its display packet comes from `ep42-400x300.yaml`, but the board fields are placeholders (ESP32-S3, DIY, USB power, every pin 0xFF, `transmission_modes` 0x01) until the CrowPanel firmware port exists.
  - `od-426-mono-kit` comes from Firmware_Unified presets. Power fields the presets do not give are 0: the `battery-2000` power preset was not found.
  - A capture from `push_test_image.py --save-config` should go into `captured/` when hardware arrives.
- **Compressed bytes depend on zlib.** The `.zlib` streams match macOS system libz 1.2.12 at level 6 / wbits 9 / memLevel 8. A Swift encoder on another zlib build may produce different but valid bytes. The README says to compare framing from the `.zlib` file byte for byte, and to check the encoder's own output by inflating it.
- **py-opendisplay is not a fully conforming client.** It sends no `0x0046` IDENT (rule 11.2 (4)), so a Swift uploader that identifies first has extra frames before START; the upload transcripts start at START and still compare. The 4.26" kit offers PIPE_WRITE, which py-opendisplay would use by default; the vectors deliberately use the plain flow.
- **The protocol source is the firmware header, not the website.** The plan cites opendisplay.org (revision 2.9); conflicts were settled against `opendisplay_protocol.h` at Firmware_Unified `72568c5`, which the manifest records.
- **The generator depends on a private function.** `odspike.walk_packets` uses py-opendisplay's private `_get_packet_size`. That is safe while `uv.lock` pins 8.13.1, but relocking to a new py-opendisplay may break it or change the vectors; regenerate and review the diff after any relock.
- **The generator owns four directories.** It deletes stray files in `images/`, `frames/`, `uploads/` and `config/`. Hand-made or captured files must go in `captured/`; the READMEs say so.
- **The base lacks li-dzk.** li-dzk (core-skeleton) is now closed (pass, impl commit `0c991a3`), but that commit is not on rig master `192caeb`, so this worktree has no root `.gitignore` covering `.venv/` and no `helper/Package.swift`. `spike/.gitignore` covers `.venv/`. The paths do not overlap, and li-dzk's root `.gitignore` keeps `helper/Fixtures/**/*.bin` tracked, which matches. This item's verification is Python-only, so it does not need li-dzk. Integrating both into master is the human's call.
- **Runs are slow on a loaded machine.** A generator run took 30 to 220 s of wall-clock time on this host but only about 1 s of CPU. Most of it was I/O wait while importing the venv, with other agents running; it is not a hang (checked with timing and an atexit probe).
