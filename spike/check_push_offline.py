#!/usr/bin/env python3
"""Check push_test_image.py without hardware: run it against gen_golden_vectors' simulated display.

    uv run python check_push_offline.py

The scan and the Bluetooth connection are replaced; everything else is the real script and the
real py-opendisplay. It checks that the upload it records matches the committed transcripts in
helper/Fixtures/opendisplay, that --save-config writes the committed config vectors, and that
displays in claim mode or claimed by an owner are refused before connecting.
"""

from __future__ import annotations

import asyncio
import contextlib
import io
import json
import sys
import tempfile
from pathlib import Path

import gen_golden_vectors as gen
import odspike
import opendisplay.transport
import push_test_image
from opendisplay.models.advertisement import AdvertisementData

ADDRESS = "AA:BB:CC:DD:EE:FF"


def advert(**flags: bool) -> AdvertisementData:
    return AdvertisementData(battery_mv=3000, temperature_c=21.0, loop_counter=1, **flags)


def run_script(display: gen.SimulatedDisplay | None, adv: AdvertisementData, *args: str) -> int:
    """push_test_image.run() with ``display`` behind the Bluetooth connection; its output is discarded."""

    class SimulatedBLE(gen.SimulatedTransport):
        def __init__(self, mac_address: str, timeout: float) -> None:
            del timeout
            assert display is not None and mac_address == ADDRESS
            super().__init__(display)

    async def scan(timeout: float) -> dict[str, tuple[str, AdvertisementData]]:
        del timeout
        return {"OD123456": (ADDRESS, adv)}

    opendisplay.transport.BLEConnection = SimulatedBLE  # type: ignore[misc]
    push_test_image.scan = scan  # type: ignore[assignment]
    with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
        return asyncio.run(push_test_image.run(push_test_image.build_parser().parse_args(list(args))))


def main() -> int:
    fixtures = gen.DEFAULT_OUT
    results: dict[str, bool] = {}
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp)
        for device in gen.DEVICES:
            for kind, flags in (("zlib9", []), ("uncompressed", ["--no-compress"])):
                display = gen.SimulatedDisplay(device.stored_config(0), device.width * device.height // 8)
                record, config = out / f"{device.name}-{kind}.txt", out / f"{device.name}.json"
                code = run_script(display, advert(), *flags, "--record", str(record), "--save-config", str(config))
                frames = odspike.parse_transcript(record.read_text(encoding="ascii"))
                start = next(i for i, (direction, data) in enumerate(frames) if direction == ">" and data[:2] == b"\x00\x70")
                fixture = fixtures / f"uploads/testcard-{device.width}x{device.height}-{kind}.txt"
                results[f"{device.name} {kind}: recorded upload equals {fixture.name}"] = code == 0 and frames[
                    start:
                ] == odspike.parse_transcript(fixture.read_text(encoding="ascii"))
                saved = json.loads(config.read_text(encoding="utf-8"))
                committed = json.loads((fixtures / f"config/{device.name}.json").read_text(encoding="utf-8"))
                keys = ("notifications_hex", "config_hex", "crc16", "packets", "display")
                results[f"{device.name} {kind}: saved config equals config/{device.name}.json"] = all(
                    saved.get(key) == committed[key] for key in keys
                )
        for flag in ("claim_mode", "session_required"):
            results[f"refuses a display with {flag}"] = run_script(None, advert(**{flag: True})) == 1

    for name, ok in results.items():
        print(f"{'PASS' if ok else 'FAIL'}  {name}")
    return 0 if all(results.values()) else 1


if __name__ == "__main__":
    sys.exit(main())
