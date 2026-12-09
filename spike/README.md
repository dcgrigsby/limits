# spike: OpenDisplay reference tools

A small Python project for the Limits hardware spike and the Swift golden vectors. It is not shipped. It uses [py-opendisplay](https://github.com/OpenDisplay/py-opendisplay) (MIT), the reference OpenDisplay client, pinned to the 8.13 series in `pyproject.toml`; `uv.lock` records the exact release (8.13.1).

uv provides everything. Nothing is installed globally:

```sh
cd spike
uv sync                                   # Python 3.13 (.python-version) and the locked packages, into .venv/
uv run python gen_golden_vectors.py       # regenerate helper/Fixtures/opendisplay/
uv run python push_test_image.py --help   # upload to a real display over Bluetooth
uv run python check_push_offline.py       # check push_test_image.py without hardware
```

## Files

| File | Purpose |
| --- | --- |
| `gen_golden_vectors.py` | Writes `helper/Fixtures/opendisplay/`: MONO frames from `prepare_image` (400×300 and 800×480, all four rotations), upload transcripts (uncompressed and zlib `window_bits` 9), and config-read vectors with their CRC and `0x20` fields. It is deterministic, needs no hardware, and checks every output against code written here from the protocol text. `--out DIR` writes somewhere else. The README in that directory describes every file. |
| `push_test_image.py` | Scans for OpenDisplay displays (manufacturer data `0x2446`) and uploads a PNG, or the test card, to one. It prints connect, upload and refresh times. `--record` and `--save-config` write the fixture formats. It uses the plain `0x0070`–`0x0072` upload, as Limits v1 does, unless you pass `--pipe`. It refuses displays in claim mode or claimed by an owner, since it has no keys. |
| `check_push_offline.py` | Runs `push_test_image.py` against the simulated display from `gen_golden_vectors.py`. It checks that the recorded upload and the saved config match the committed vectors, and that claimed displays are refused. |
| `odspike.py` | Shared code: the test card, PBM and MONO packing, the recording transport, the transcript format, and config-read chunking, reassembly and parsing. |

## For the hardware spike

```sh
uv run python push_test_image.py --scan-only
uv run python push_test_image.py --device OD1A2B3C --record ../helper/Fixtures/opendisplay/captured/crowpanel-upload.txt \
    --save-config ../helper/Fixtures/opendisplay/captured/crowpanel.json
uv run python push_test_image.py dashboard.png --device OD1A2B3C
```

Without an image it draws the golden-vector test card at the display's logical size. A correct upload therefore shows the F upright in the top-left corner, whatever the panel's `rotation`. On macOS the first scan triggers the Bluetooth permission prompt for the terminal app. Addresses on macOS are CoreBluetooth UUIDs, not MAC addresses.

## Determinism

A second `gen_golden_vectors.py` run writes identical files; this is the acceptance check:

```sh
cd spike && uv run python gen_golden_vectors.py && git diff --exit-code ../helper/Fixtures/opendisplay
```

The compressed vectors also depend on the zlib library that Python links. On macOS, uv's CPython links the system `/usr/lib/libz.1.dylib` (1.2.12, recorded in `manifest.json`).
