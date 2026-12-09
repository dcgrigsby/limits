#!/usr/bin/env python3
"""Scan for OpenDisplay displays over Bluetooth and upload an image to one (Limits hardware spike).

Run it from spike/; uv provides the environment:

    uv run python push_test_image.py --scan-only
    uv run python push_test_image.py                      # the test card, to the only display found
    uv run python push_test_image.py usage.png --device OD1A2B3C --record run.txt --save-config cfg.json

It drives the display through py-opendisplay, as gen_golden_vectors.py does. Unless --pipe is
given it uses the plain 0x0070-0x0072 upload that the Limits app uses. --record and --save-config
write the formats of helper/Fixtures/opendisplay (see the README there), so a capture from real
hardware can be compared with the generated vectors.

Bluetooth is needed only to scan and upload; --help works anywhere.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import logging
import sys
import time
from pathlib import Path
from typing import Any

# py-opendisplay's DitherMode and FitMode values; spelled out so that --help imports nothing.
DITHER_CHOICES = (
    "none",
    "burkes",
    "ordered",
    "floyd_steinberg",
    "atkinson",
    "stucki",
    "sierra",
    "sierra_lite",
    "jarvis_judice_ninke",
    "dizzy",
)
FIT_CHOICES = ("contain", "cover", "stretch", "crop")
#: Commands that begin an upload: START, partial START, PIPE_WRITE START, drive-write START.
UPLOAD_STARTS = frozenset({0x0070, 0x0076, 0x0080, 0x0085})
#: max_queue_size for --pipe: py-opendisplay's default PIPE_WRITE window.
PIPE_WINDOW = 16


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Scan for OpenDisplay displays over Bluetooth and upload an image to one.",
        epilog=(
            "Without IMAGE it draws the golden-vector test card at the display's logical size. "
            "Without --device it uses the only display the scan finds. Displays in claim mode, "
            "or claimed by an owner, are refused: this script has no keys."
        ),
    )
    parser.add_argument("image", nargs="?", type=Path, help="image to upload (PNG or anything Pillow reads)")
    parser.add_argument("--scan-only", action="store_true", help="list the displays found, then stop")
    parser.add_argument("--scan-timeout", type=float, default=8.0, metavar="S", help="scan time in seconds (default: 8)")
    parser.add_argument("--device", metavar="NAME|ADDRESS", help="the display to use, by advertised name or address")
    parser.add_argument("--timeout", type=float, default=10.0, metavar="S", help="Bluetooth connect timeout in seconds (default: 10)")
    parser.add_argument(
        "--dither",
        choices=DITHER_CHOICES,
        default="none",
        help="dithering (default: none, as the Limits app draws pure black and white)",
    )
    parser.add_argument("--fit", choices=FIT_CHOICES, default="contain", help="how the image fits the panel (default: contain)")
    parser.add_argument("--refresh", choices=("full", "fast"), default="full", help="refresh mode (default: full)")
    parser.add_argument("--no-compress", action="store_true", help="send the frame uncompressed even if the display can inflate")
    parser.add_argument(
        "--pipe",
        action="store_true",
        help="allow py-opendisplay's PIPE_WRITE (0x0080) upload when the display offers it (default: plain 0x0070-0x0072)",
    )
    parser.add_argument("--no-upload", action="store_true", help="connect and read the config, but upload nothing")
    parser.add_argument("--record", type=Path, metavar="FILE", help="write the whole session as a transcript ('> hex' / '< hex' lines)")
    parser.add_argument("--save-config", type=Path, metavar="FILE", help="write the config read as a config vector (JSON)")
    parser.add_argument(
        "-v",
        "--verbose",
        action="store_true",
        help="show py-opendisplay's debug log (each command, and any stale notification it drops)",
    )
    return parser


def _opcode(frame: bytes) -> int:
    return int.from_bytes(frame[:2], "big") if len(frame) >= 2 else -1


def _is_ack(frame: bytes, *codes: int) -> bool:
    """``[00 code]``, or ``[80 code]`` from firmware that sets the high bit on replies."""
    return len(frame) >= 2 and frame[0] in (0x00, 0x80) and frame[1] in codes


def timings(log: list[Any]) -> dict[str, Any]:
    """Durations from a recorded session; keys appear only for the phases the log shows.

    - connect_s: from creating the transport to the first command (the Bluetooth connection);
    - config_read_s: from ``> 0040`` to the last config notification;
    - upload_s: from the upload START to the frame before the refresh notice (the END ACK, or
      the last DATA ACK on firmware that ends the upload itself);
    - refresh_s: from there to ``[00 73]`` (refresh done) or ``[00 74]`` (refresh timeout).
    """
    import odspike  # pylint: disable=import-outside-toplevel

    result: dict[str, Any] = {}
    writes = [i for i, e in enumerate(log) if e.direction == ">"]
    if not writes:
        return result
    result["connect_s"] = log[writes[0]].at
    try:
        notifications, after = odspike.split_config_read(log)
    except ValueError:
        notifications, after = [], 0
    if notifications:
        result["config_read_s"] = log[after - 1].at - log[after - 1 - len(notifications)].at
    start = next((i for i in writes if _opcode(log[i].data) in UPLOAD_STARTS), None)
    if start is None:
        return result
    done = next((i for i in range(start + 1, len(log)) if log[i].direction == "<" and _is_ack(log[i].data, 0x73, 0x74)), None)
    if done is None:
        return result
    result["upload_s"] = log[done - 1].at - log[start].at
    result["refresh_s"] = log[done].at - log[done - 1].at
    result["refresh"] = "done (0x73)" if log[done].data[1] == 0x73 else "timed out (0x74)"
    return result


def describe_adv(adv: Any) -> str:
    if adv is None:
        return "advertisement not parsed"
    parts = [f"battery {adv.battery_mv} mV", f"{adv.temperature_c:.1f} C"]
    if adv.claim_mode:
        parts.append("CLAIM MODE")
    if adv.session_required:
        parts.append("CLAIMED (needs a key)")
    return ", ".join(parts)


async def scan(timeout: float) -> dict[str, tuple[str, Any]]:
    from opendisplay import discover_devices_with_adv  # pylint: disable=import-outside-toplevel

    print(f"Scanning for {timeout:g} s...")
    found = await discover_devices_with_adv(timeout=timeout)
    if not found:
        print("No OpenDisplay displays found (manufacturer data 0x2446).")
    for name, (address, adv) in sorted(found.items()):
        print(f"  {name}  {address}  {describe_adv(adv)}")
    return found


def choose(found: dict[str, tuple[str, Any]], wanted: str | None) -> tuple[str, str, Any]:
    """(name, address, advertisement) of the display to use; raises SystemExit with a message."""
    if wanted is None:
        if len(found) != 1:
            raise SystemExit(f"{len(found)} displays found: choose one with --device NAME|ADDRESS")
        name, (address, adv) = next(iter(found.items()))
        return name, address, adv
    for name, (address, adv) in found.items():
        if wanted.casefold() in (name.casefold(), address.casefold()):
            return name, address, adv
    if ":" in wanted or "-" in wanted:  # an address the scan missed: try it directly
        return wanted, wanted, None
    raise SystemExit(f"no display named {wanted!r} found")


def save_config(path: Path, log: list[Any], name: str) -> None:
    import odspike  # pylint: disable=import-outside-toplevel

    notifications, _ = odspike.split_config_read(log)
    provenance = {"kind": "captured", "generator": "spike/push_test_image.py"}
    try:
        vector = odspike.config_vector(
            notifications,
            name=name,
            description=f"Config read from {name} by push_test_image.py",
            provenance=provenance,
        )
    except ValueError as error:  # keep the raw capture: a bad CRC is worth seeing, not fatal
        vector = {
            "name": name,
            "provenance": provenance,
            "error": str(error),
            "request_hex": odspike.CONFIG_READ_ECHO.hex(),
            "notifications_hex": [n.hex() for n in notifications],
        }
        print(f"warning: config vector incomplete: {error}", file=sys.stderr)
    path.write_text(json.dumps(vector, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {path}")


async def run(args: argparse.Namespace) -> int:
    # pylint: disable=import-outside-toplevel
    from PIL import Image

    import odspike
    from opendisplay import DitherMode, FitMode, OpenDisplayDevice, RefreshMode
    from opendisplay.transport import BLEConnection

    for path in (args.record, args.save_config):  # fail now, not after an upload
        if path is not None and not path.parent.is_dir():
            print(f"{path.parent} is not a directory", file=sys.stderr)
            return 2
    found = await scan(args.scan_timeout)
    if args.scan_only:
        return 0
    name, address, adv = choose(found, args.device)
    if adv is not None and (adv.claim_mode or adv.session_required):
        state = "is in claim mode (setup in progress, try later)" if adv.claim_mode else "is claimed (needs the owner's key)"
        print(f"{name} {state}; not connecting.", file=sys.stderr)
        return 1

    image = None
    if args.image is not None and not args.no_upload:
        image = Image.open(args.image)
        image.load()

    transport = odspike.RecordingTransport(BLEConnection(mac_address=address, timeout=args.timeout))
    print(f"Connecting to {name} ({address})...")
    began = time.monotonic()
    try:
        async with OpenDisplayDevice(transport=transport, max_queue_size=PIPE_WINDOW if args.pipe else 1) as device:
            config = device.config
            assert config is not None
            display = config.displays[0]
            print(
                f"Connected in {time.monotonic() - began:.1f} s: {display.pixel_width}x{display.pixel_height}, "
                f"rotation {display.rotation} ({display.rotation * 90} deg), color scheme {display.color_scheme}, "
                f"transmission_modes 0x{display.transmission_modes:02x}"
            )
            if not args.no_upload:
                if image is None:
                    width, height = display.pixel_width, display.pixel_height
                    if display.rotation % 2:
                        width, height = height, width
                    image = odspike.to_gray_image(odspike.testcard(width, height))
                    print(f"Uploading the test card ({width}x{height})...")
                else:
                    print(f"Uploading {args.image} ({image.width}x{image.height})...")
                await device.upload_image(
                    image,
                    refresh_mode=RefreshMode.FAST if args.refresh == "fast" else RefreshMode.FULL,
                    dither_mode=DitherMode(args.dither),
                    compress=not args.no_compress,
                    fit=FitMode[args.fit.upper()],
                )
    finally:
        if args.record is not None and transport.log:
            args.record.write_text(odspike.format_transcript(transport.log), encoding="ascii")
            print(f"Wrote {args.record} ({len(transport.log)} frames)")

    if args.save_config is not None:
        save_config(args.save_config, transport.log, name)
    report = timings(transport.log)
    labels = {
        "connect_s": "connect",
        "config_read_s": "config read",
        "upload_s": "upload (START to END ACK)",
        "refresh_s": "refresh (END ACK to 0x73/0x74)",
    }
    for key, label in labels.items():
        if key in report:
            print(f"  {label}: {report[key]:.2f} s")
    if "refresh" in report:
        print(f"  refresh result: {report['refresh']}")
    return 0


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    logging.basicConfig(level=logging.WARNING, format="%(levelname)s %(name)s: %(message)s")
    if args.verbose:
        logging.getLogger("opendisplay").setLevel(logging.DEBUG)
    try:
        return asyncio.run(run(args))
    except KeyboardInterrupt:
        print("Interrupted.", file=sys.stderr)
        return 130


if __name__ == "__main__":
    sys.exit(main())
