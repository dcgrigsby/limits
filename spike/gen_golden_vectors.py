#!/usr/bin/env python3
"""Generate the OpenDisplay golden vectors that the Limits Swift tests compare against.

Run it from spike/ (uv provides Python 3.13 and the pinned py-opendisplay; nothing is installed
globally):

    uv run python gen_golden_vectors.py

It writes helper/Fixtures/opendisplay/; the README there describes every file. It needs no
hardware:

- (a) MONO frames from py-opendisplay's ``prepare_image`` with dithering off, for a test card at
  400x300 and 800x480 in each of the four rotations;
- (b) upload transcripts (0x0070 START, 0x0071 DATA chunks, 0x0072 END with a full refresh),
  uncompressed and zlib with window_bits 9, and
- (c) config reads: the notifications, the CRC-16/CCITT-FALSE and the parsed 0x20 fields.

(b) and (c) are recorded from py-opendisplay's own ``OpenDisplayDevice`` talking to a simulated
display that answers as opendisplay_protocol.h requires. Every output is checked against code
written here from the protocol text before anything is written. The output depends only on
uv.lock and the zlib library Python links, so a second run writes identical files.
"""

from __future__ import annotations

import argparse
import asyncio
import contextlib
import dataclasses
import hashlib
import io
import json
import logging
import sys
import zlib
from collections import deque
from collections.abc import Callable, Iterator
from importlib.metadata import version
from pathlib import Path
from typing import Any

import numpy as np
from PIL import Image

import odspike
from opendisplay import (
    BinaryInputs,
    DisplayConfig,
    DitherMode,
    FitMode,
    GlobalConfig,
    LedConfig,
    ManufacturerData,
    OpenDisplayDevice,
    PowerOption,
    RefreshMode,
    Rotation,
    SystemConfig,
    prepare_image,
)
from opendisplay.exceptions import OpenDisplayTimeoutError
from opendisplay.protocol import CHUNK_SIZE, MAX_START_PAYLOAD, parse_config_response, serialize_config
from opendisplay.protocol.config_serializer import serialize_display_config

SPIKE_DIR = Path(__file__).resolve().parent
DEFAULT_OUT = SPIKE_DIR.parent / "helper" / "Fixtures" / "opendisplay"
#: The subdirectories this script owns: it removes files there that it no longer writes.
OWNED_DIRS = ("images", "frames", "uploads", "config")

FIRMWARE_REFERENCE = {
    "repository": "https://github.com/OpenDisplay/Firmware_Unified",
    "commit": "72568c570813e67022e0bcc7d2791eac149cd5a4",
    "files": [
        "shared/protocol/opendisplay_protocol.h",
        "shared/protocol/opendisplay_structs.h",
        "shared/core/od_config_read.c",
        "presets/simple_config/boards/opendisplay-426-mono-kit.yaml",
        "presets/simple_config/displays/ep426-800x480.yaml",
        "presets/simple_config/displays/ep42-400x300.yaml",
    ],
}

#: py-opendisplay's compression for uploads (encoding.compression, called from prepare_image).
ZLIB_LEVEL = 6
ZLIB_WINDOW_BITS = 9
ZLIB_MEM_LEVEL = 8  # zlib's DEF_MEM_LEVEL, which compressobj uses by default

#: Upload budgets on BLE without encryption, from opendisplay_protocol.h: a DATA payload is 1 to
#: 230 bytes (the 0x0071 @limits; SECTION 11.1 rule 7) and a START frame at most 200 bytes (the
#: 0x0070 @limits), so a compressed START carries [00 70][size:4 LE] and the first 194 zlib bytes.
DATA_PAYLOAD_MAX = 230
START_FRAME_MAX = 200
if (CHUNK_SIZE, MAX_START_PAYLOAD) != (DATA_PAYLOAD_MAX, START_FRAME_MAX):
    raise RuntimeError(f"py-opendisplay's budgets changed: CHUNK_SIZE {CHUNK_SIZE}, MAX_START_PAYLOAD {MAX_START_PAYLOAD}")

#: The image settings for every frame and upload: the defaults of py-opendisplay 8.13, except
#: dithering, which is off, so each pixel of the black-and-white test card maps to one bit.
PREPARE_ARGS: dict[str, Any] = {
    "dither_mode": DitherMode.NONE,
    "fit": FitMode.CONTAIN,
    "rotate": Rotation.ROTATE_0,
}
PREPARE_ARGS_RECORD = {"dither_mode": "none", "fit": "contain", "rotate": 0}

ROTATION_DEGREES = (0, 90, 180, 270)
PIN_UNUSED = 0xFF


# --------------------------------------------------------------------------------------------
# Device configs
# --------------------------------------------------------------------------------------------


def _power(**overrides: int) -> PowerOption:
    fields: dict[str, Any] = {
        "power_mode": 2,  # USB
        "battery_capacity_mah": 0,
        "sleep_timeout_ms": 0,
        "tx_power": 0,
        "sleep_flags": 0,
        "battery_sense_pin": PIN_UNUSED,
        "battery_sense_enable_pin": PIN_UNUSED,
        "battery_sense_flags": 0,
        "capacity_estimator": 0,
        "voltage_scaling_factor": 0,
        "deep_sleep_current_ua": 0,
        "deep_sleep_time_seconds": 0,
        "charge_enable_pin": PIN_UNUSED,
        "charge_state_pin": PIN_UNUSED,
        "charger_flags": 0,
        "min_wake_time_seconds": 0,
        "screen_timeout_seconds": 0,
    }
    fields.update(overrides)
    return PowerOption(**fields)


def crowpanel_42(rotation: int) -> GlobalConfig:
    """Elecrow CrowPanel 4.2" (the reference device) as it might be configured after the port.

    The display packet follows Firmware_Unified's displays/ep42-400x300.yaml (panel_ic_type 2,
    400x300, 84x63 mm, partial_update_support 1, MONO). The CrowPanel has no Firmware_Unified
    board preset yet, so the board is an ESP32-S3 DIY board on USB power with every pin left
    unused (0xFF) and transmission_modes 0x01 (streaming decompression). hw-firmware-port
    settles the real values. A config captured from the hardware (push_test_image.py
    --save-config) belongs in captured/, which this script never touches.
    """
    return GlobalConfig(
        system=SystemConfig(ic_type=2, communication_modes=0x01, device_flags=0x00, pwr_pin=PIN_UNUSED),
        manufacturer=ManufacturerData(manufacturer_id=0, board_type=0, board_revision=0),
        power=_power(),
        displays=[
            DisplayConfig(
                instance_number=0,
                display_technology=1,
                panel_ic_type=2,
                pixel_width=400,
                pixel_height=300,
                active_width_mm=84,
                active_height_mm=63,
                tag_type=0,
                rotation=rotation,
                reset_pin=PIN_UNUSED,
                busy_pin=PIN_UNUSED,
                dc_pin=PIN_UNUSED,
                cs_pin=PIN_UNUSED,
                data_pin=PIN_UNUSED,
                partial_update_support=1,
                color_scheme=0,
                transmission_modes=0x01,
                clk_pin=PIN_UNUSED,
                reserved_pins=bytes([PIN_UNUSED] * 7),
                full_update_mC=0,
            )
        ],
        version=1,
    )


def od_426_mono_kit(rotation: int) -> GlobalConfig:
    """Seeed OpenDisplay 4.26" Mono Kit, from Firmware_Unified's presets.

    boards/opendisplay-426-mono-kit.yaml gives the system, manufacturer, display pins,
    transmission_modes 25 (0x19: streaming decompression, direct write, PIPE_WRITE), the LED
    and the buttons; displays/ep426-800x480.yaml gives the panel (panel_ic_type 39, 800x480,
    93x56 mm, partial_update_support 2, MONO, full_update_mC 16). The battery values come from
    the board's power_defaults; the remaining power fields are left at 0.
    """
    return GlobalConfig(
        system=SystemConfig(ic_type=1, communication_modes=0x01, device_flags=0x03, pwr_pin=0x2B),
        manufacturer=ManufacturerData(manufacturer_id=1, board_type=10, board_revision=1),
        power=_power(
            power_mode=1,  # battery
            battery_capacity_mah=2000,
            battery_sense_pin=2,
            battery_sense_enable_pin=19,
            voltage_scaling_factor=706,
            deep_sleep_current_ua=60,
        ),
        displays=[
            DisplayConfig(
                instance_number=0,
                display_technology=1,
                panel_ic_type=39,
                pixel_width=800,
                pixel_height=480,
                active_width_mm=93,
                active_height_mm=56,
                tag_type=0,
                rotation=rotation,
                reset_pin=0x0F,
                busy_pin=0x1D,
                dc_pin=0x1F,
                cs_pin=0x2C,
                data_pin=0x2F,
                partial_update_support=2,
                color_scheme=0,
                transmission_modes=25,
                clk_pin=0x2D,
                reserved_pins=bytes([PIN_UNUSED] * 7),
                full_update_mC=16,
            )
        ],
        leds=[
            LedConfig(instance_number=0, led_type=0, led_1_r=0x1A, led_2_g=0x1E, led_3_b=0x06, led_4=0xFF, led_flags=0x07)
        ],
        binary_inputs=[
            BinaryInputs(
                instance_number=0,
                input_type=1,
                display_as=1,
                reserved_pins=bytes([0x03, 0x1C, 46, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]),
                input_flags=0x07,
                invert=0x07,
                pullups=0x00,
                pulldowns=0x00,
                button_data_byte_index=0,
            )
        ],
        version=1,
    )


@dataclasses.dataclass(frozen=True)
class Device:
    """A display the vectors are generated for."""

    name: str
    width: int
    height: int
    build: Callable[[int], GlobalConfig]
    length_field: str
    """How the stored config's leading length field is written: "zero" (py-opendisplay's
    serialize_config, as `opendisplay write-config` stores it) or "total" (the real total
    including the CRC, as the web toolbox stores it)."""
    summary: str

    def stored_config(self, rotation: int = 0) -> bytes:
        blob = bytearray(serialize_config(self.build(rotation)))
        if self.length_field == "total":
            blob[0:2] = len(blob).to_bytes(2, "little")  # the CRC treats this field as 0 either way
        return bytes(blob)


DEVICES = (
    Device(
        name="crowpanel-42",
        width=400,
        height=300,
        build=crowpanel_42,
        length_field="zero",
        summary=(
            "CrowPanel 4.2in (400x300) as it might be configured after the OpenDisplay port: display "
            "packet from Firmware_Unified displays/ep42-400x300.yaml, ESP32-S3 DIY board on USB with "
            "pins unset (0xFF), transmission_modes 0x01. Synthetic: hw-firmware-port settles the real "
            "values. Length field left 0, as py-opendisplay's serialize_config writes it."
        ),
    ),
    Device(
        name="od-426-mono-kit",
        width=800,
        height=480,
        build=od_426_mono_kit,
        length_field="total",
        summary=(
            "Seeed OpenDisplay 4.26in Mono Kit (800x480) from Firmware_Unified presets "
            "boards/opendisplay-426-mono-kit.yaml and displays/ep426-800x480.yaml, with its LED and "
            "buttons. Length field set to the real total, as the web toolbox writes it."
        ),
    ),
)


# --------------------------------------------------------------------------------------------
# Simulated display
# --------------------------------------------------------------------------------------------


class SimulatedDisplay:
    """A display that keeps the display rules of opendisplay_protocol.h SECTION 11.1 (MUST).

    - (5) It answers ``[00 40]`` with the stored config in notifications of at most 100 bytes.
    - (7) START ``[00 70]`` gets ``[00 70]``, and a START with 1 to 3 payload bytes gets
      ``[FF 70]``. Each DATA ``[00 71][1..230 bytes]`` gets ``[00 71]``. END ``[00 72 00]``
      (or a bare ``[00 72]``) gets ``[00 72]``, then ``[00 73]`` when the refresh is done.
    - (8) It never ends an upload by itself.
    - (9) Zero-length DATA, and DATA or END with no upload in progress, get ``[FF 71]`` or
      ``[FF 72]``. An END that is short of the frame size gets ``[FF 72]``. Unlike a real
      display, it also refuses extra bytes, a refresh byte other than 0, and a zlib stream that
      does not inflate with a 512-byte window to exactly ``uncompressed_size`` bytes: a
      generator run must not pass by accident.
    - (10) A compressed START (4 or more payload bytes) gets ``[FF 70]`` unless
      transmission_modes bit 0 or 1 is set.

    It answers any other command ``[FF <cmd>]``, so the run fails loudly instead of hanging.
    """

    def __init__(self, stored_config: bytes, frame_size: int, *, repeat_first_chunk: bool = False) -> None:
        self.notifications = odspike.config_read_notifications(stored_config)
        if repeat_first_chunk:
            self.notifications.insert(1, self.notifications[0])
        transmission_modes = parse_config_response(stored_config).displays[0].transmission_modes
        self.inflates = bool(transmission_modes & 0x03)
        self.frame_size = frame_size
        self.received: list[dict[str, Any]] = []
        self._upload: dict[str, Any] | None = None

    def answer(self, command: bytes) -> list[bytes]:
        opcode = int.from_bytes(command[:2], "big") if len(command) >= 2 else -1
        payload = command[2:]
        if opcode == 0x0040 and not payload:
            return list(self.notifications)
        if opcode == 0x0070:
            self._upload = None  # a new START aborts the current transfer (rule 11)
            if len(command) > START_FRAME_MAX:
                return [b"\xff\x70"]
            if not payload:
                self._upload = {"compressed": False, "data": bytearray()}
            elif len(payload) >= 4 and self.inflates:
                size = int.from_bytes(payload[:4], "little")
                self._upload = {"compressed": True, "uncompressed_size": size, "data": bytearray(payload[4:])}
            else:
                return [b"\xff\x70"]
            return [b"\x00\x70"]
        if opcode == 0x0071:
            if self._upload is None or not payload or len(payload) > DATA_PAYLOAD_MAX:
                self._upload = None
                return [b"\xff\x71"]
            self._upload["data"] += payload
            return [b"\x00\x71"]
        if opcode == 0x0072:
            upload, self._upload = self._upload, None
            if upload is None or payload not in (b"", b"\x00"):
                return [b"\xff\x72"]
            stream = bytes(upload["data"])
            frame = stream
            if upload["compressed"]:
                inflater = zlib.decompressobj(wbits=ZLIB_WINDOW_BITS)
                frame = inflater.decompress(stream) + inflater.flush()
                if not inflater.eof or inflater.unused_data or len(frame) != upload["uncompressed_size"]:
                    return [b"\xff\x72"]
            if len(frame) != self.frame_size:
                return [b"\xff\x72"]
            self.received.append({"compressed": upload["compressed"], "stream": stream, "frame": frame})
            return [b"\x00\x72", b"\x00\x73"]
        return [bytes([0xFF, command[1] if len(command) > 1 else 0xFF])]


class SimulatedTransport:
    """An opendisplay ``Transport`` wired to a ``SimulatedDisplay`` instead of Bluetooth."""

    #: The BLE frame ceiling (DEFAULT_MAX_FRAME), so py-opendisplay uses its BLE chunk sizes.
    max_frame = 244
    device_name = "OD000000"
    supports_write_without_response = True

    def __init__(self, display: SimulatedDisplay) -> None:
        self._display = display
        self._queue: deque[bytes] = deque()
        self.is_connected = False

    async def connect(self) -> None:
        self.is_connected = True

    async def disconnect(self) -> None:
        self.is_connected = False

    async def write_command(self, data: bytes, response: bool = True, drain_stale: bool = True) -> None:
        del response
        if drain_stale and self._queue:
            raise AssertionError(f"unread notifications before a write: {[f.hex() for f in self._queue]}")
        self._queue.extend(self._display.answer(bytes(data)))

    async def read_response(self, timeout: float = 5.0) -> bytes:
        if not self._queue:
            raise OpenDisplayTimeoutError(f"the simulated display sent nothing (timeout {timeout} s)")
        return self._queue.popleft()

    def drain_notifications(self) -> int:
        count = len(self._queue)
        self._queue.clear()
        return count

    async def clear_cache(self) -> bool:
        return False


async def _session(display: SimulatedDisplay, image: Image.Image | None, compress: bool) -> tuple[list[odspike.Exchange], GlobalConfig]:
    """Connect py-opendisplay to ``display``, let it read the config, and upload ``image`` if given."""
    transport = odspike.RecordingTransport(SimulatedTransport(display), clock=lambda: 0.0)
    # max_queue_size=1 turns PIPE_WRITE (0x0080) off: Limits v1 uses the plain 0x0070-0x0072
    # flow, and py-opendisplay would otherwise pick PIPE_WRITE for a display whose
    # transmission_modes has bit 4, as the 4.26" kit's does.
    async with OpenDisplayDevice(transport=transport, max_queue_size=1) as device:
        config = device.config
        assert config is not None
        if image is not None:
            await device.upload_image(image, refresh_mode=RefreshMode.FULL, compress=compress, **PREPARE_ARGS)
    return transport.log, config


_WARNING_SCOPES: list[list[str]] = []


class _WarningRouter(logging.Handler):
    """Hands what py-opendisplay logs at WARNING and above to the innermost open scope."""

    def emit(self, record: logging.LogRecord) -> None:
        if _WARNING_SCOPES:
            _WARNING_SCOPES[-1].append(record.getMessage())


_ROUTER = _WarningRouter(logging.WARNING)


@contextlib.contextmanager
def opendisplay_warnings() -> Iterator[list[str]]:
    """Collect py-opendisplay's warnings in the block; an inner block keeps its own."""
    logger = logging.getLogger("opendisplay")
    if _ROUTER not in logger.handlers:
        logger.addHandler(_ROUTER)
    messages: list[str] = []
    _WARNING_SCOPES.append(messages)
    try:
        yield messages
    finally:
        _WARNING_SCOPES.pop()


def session(
    display: SimulatedDisplay,
    image: Image.Image | None = None,
    compress: bool = False,
    *,
    expected_warnings: tuple[str, ...] = (),
) -> tuple[list[odspike.Exchange], GlobalConfig]:
    """Run ``_session``; py-opendisplay must warn exactly ``expected_warnings`` (by substring), in order."""
    with opendisplay_warnings() as warnings:
        result = asyncio.run(_session(display, image, compress))
    assert len(warnings) == len(expected_warnings) and all(
        expected in got for expected, got in zip(expected_warnings, warnings, strict=True)
    ), f"py-opendisplay warned {warnings}, expected {list(expected_warnings)}"
    return result


# --------------------------------------------------------------------------------------------
# Checks written from the protocol text
# --------------------------------------------------------------------------------------------


def expected_upload_writes(frame: bytes, stream: bytes | None) -> list[bytes]:
    """The host writes for a full-refresh upload, built from opendisplay_protocol.h.

    Uncompressed: ``[00 70]``, then the frame in 230-byte ``[00 71]`` chunks. Compressed:
    ``[00 70][uncompressed_size:4 LE]`` plus as much of the stream as fits a 200-byte START,
    then the rest in 230-byte chunks. Then END ``[00 72 00]``.
    """
    if stream is None:
        start, rest = b"\x00\x70", frame
    else:
        room = START_FRAME_MAX - 6
        start, rest = b"\x00\x70" + len(frame).to_bytes(4, "little") + stream[:room], stream[room:]
    chunks = [b"\x00\x71" + rest[i : i + DATA_PAYLOAD_MAX] for i in range(0, len(rest), DATA_PAYLOAD_MAX)]
    return [start, *chunks, b"\x00\x72\x00"]


def check_zlib_stream(stream: bytes, frame: bytes) -> None:
    cmf, flg = stream[0], stream[1]
    assert cmf == 0x18, f"zlib CMF 0x{cmf:02x}: expected 0x18 (deflate, 512-byte window)"
    assert (cmf << 8 | flg) % 31 == 0 and not flg & 0x20, f"bad zlib FLG 0x{flg:02x}"
    inflater = zlib.decompressobj(wbits=ZLIB_WINDOW_BITS)
    assert inflater.decompress(stream) + inflater.flush() == frame and inflater.eof and not inflater.unused_data
    reference = zlib.compressobj(level=ZLIB_LEVEL, method=zlib.DEFLATED, wbits=ZLIB_WINDOW_BITS, memLevel=ZLIB_MEM_LEVEL)
    assert reference.compress(frame) + reference.flush() == stream, "stream differs from zlib level 6, wbits 9, memLevel 8"


def check_upload(log: list[odspike.Exchange], start: int, frame: bytes, stream: bytes | None) -> None:
    upload = log[start:]
    writes = [e.data for e in upload if e.direction == ">"]
    reads = [e.data for e in upload if e.direction == "<"]
    assert writes == expected_upload_writes(frame, stream), "upload writes differ from the protocol"
    assert reads == [b"\x00\x70"] + [b"\x00\x71"] * (len(writes) - 2) + [b"\x00\x72", b"\x00\x73"]
    # Each write is answered before the next one; END's answer is followed by the refresh notice.
    expected_order = [">", "<"] * len(writes) + ["<"]
    assert [e.direction for e in upload] == expected_order, "writes and notifications interleave unexpectedly"


# --------------------------------------------------------------------------------------------
# Generation
# --------------------------------------------------------------------------------------------


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def as_json(data: Any) -> bytes:
    return (json.dumps(data, indent=2) + "\n").encode("utf-8")


def frame_entries(device: Device, out: dict[str, bytes], images: dict[tuple[int, int], str]) -> list[dict[str, Any]]:
    entries = []
    for index, degrees in enumerate(ROTATION_DEGREES):
        width, height = (device.width, device.height) if index % 2 == 0 else (device.height, device.width)
        black = odspike.testcard(width, height)
        image_path = images.get((width, height))
        if image_path is None:
            image_path = f"images/testcard-{width}x{height}.pbm"
            out[image_path] = odspike.encode_pbm(black)
            images[(width, height)] = image_path
            # An independent decoder (Pillow) must read back the same pixels.
            with Image.open(io.BytesIO(out[image_path])) as decoded:
                assert decoded.size == (width, height) and decoded.mode == "1"
                assert (np.asarray(decoded, dtype=bool) == ~black).all(), "PBM does not round-trip"

        config = device.build(index)
        frame, stream, _ = prepare_image(odspike.to_gray_image(black), config=config, compress=True, **PREPARE_ARGS)
        assert stream is not None
        expected = odspike.pack_mono(odspike.rotate_clockwise(black, index))
        assert len(frame) == device.width * device.height // 8
        assert frame == expected, f"{device.name} r{degrees}: prepare_image differs from the independent packer"
        check_zlib_stream(stream, frame)

        path = f"frames/testcard-{device.width}x{device.height}-r{degrees}.bin"
        out[path] = frame
        display = config.displays[0]
        entries.append(
            {
                "file": path,
                "bytes": len(frame),
                "sha256": sha256(frame),
                "panel": {"pixel_width": device.width, "pixel_height": device.height},
                "rotation": index,
                "rotation_degrees": degrees,
                "source": image_path,
                "source_size": {"width": width, "height": height},
                "device": device.name,
                "display_payload_hex": serialize_display_config(display).hex(),
                "prepare_image": {**PREPARE_ARGS_RECORD, "compress": True},
                "zlib_stream_bytes": len(stream),
                "zlib_stream_sha256": sha256(stream),
            }
        )
    return entries


def upload_entries(device: Device, out: dict[str, bytes]) -> tuple[list[dict[str, Any]], list[odspike.Exchange]]:
    width, height = device.width, device.height
    black = odspike.testcard(width, height)
    frame_path = f"frames/testcard-{width}x{height}-r0.bin"
    frame = out[frame_path]
    stored = device.stored_config(0)
    entries = []
    config_log: list[odspike.Exchange] = []
    for compress in (False, True):
        display = SimulatedDisplay(stored, len(frame))
        log, config = session(display, odspike.to_gray_image(black), compress)
        assert serialize_display_config(config.displays[0]) == serialize_display_config(device.build(0).displays[0])
        notifications, upload_start = odspike.split_config_read(log)
        assert notifications == display.notifications
        config_log = log[: upload_start]
        assert len(display.received) == 1 and display.received[0]["frame"] == frame
        received = display.received[0]
        stream = received["stream"] if compress else None
        if compress:
            _, prepared_stream, _ = prepare_image(odspike.to_gray_image(black), config=device.build(0), compress=True, **PREPARE_ARGS)
            assert received["compressed"] and stream == prepared_stream
            check_zlib_stream(stream, frame)
        check_upload(log, upload_start, frame, stream)

        kind = "zlib9" if compress else "uncompressed"
        path = f"uploads/testcard-{width}x{height}-{kind}.txt"
        out[path] = odspike.format_transcript(log[upload_start:]).encode("ascii")
        writes = [e.data for e in log[upload_start:] if e.direction == ">"]
        data_chunks = [w for w in writes if w[:2] == b"\x00\x71"]
        entry: dict[str, Any] = {
            "file": path,
            "sha256": sha256(out[path]),
            "device": device.name,
            "frame": frame_path,
            "compressed": compress,
            "refresh": "full",
            "lines": len(log) - upload_start,
            "host_writes": len(writes),
            "start_hex_prefix": writes[0][:6].hex() if compress else writes[0].hex(),
            "start_bytes": len(writes[0]),
            "data_chunks": len(data_chunks),
            "data_chunk_payload": DATA_PAYLOAD_MAX,
            "last_data_chunk_payload": len(data_chunks[-1]) - 2,
            "end_hex": writes[-1].hex(),
        }
        if compress:
            assert stream is not None
            zpath = f"uploads/testcard-{width}x{height}.zlib"
            out[zpath] = stream
            entry.update(
                {
                    "uncompressed_size": len(frame),
                    "zlib_file": zpath,
                    "zlib_sha256": sha256(stream),
                    "zlib_stream_bytes": len(stream),
                    "stream_bytes_in_start": len(writes[0]) - 6,
                    "zlib": {
                        "level": ZLIB_LEVEL,
                        "window_bits": ZLIB_WINDOW_BITS,
                        "mem_level": ZLIB_MEM_LEVEL,
                        "strategy": "default",
                        "header_hex": stream[:2].hex(),
                    },
                }
            )
        else:
            entry["frame_bytes_sent"] = sum(len(c) - 2 for c in data_chunks)
        entries.append(entry)
    return entries, config_log


def config_entry(device: Device, out: dict[str, bytes], config_log: list[odspike.Exchange]) -> dict[str, Any]:
    stored = device.stored_config(0)
    notifications, _ = odspike.split_config_read(config_log)
    # py-opendisplay must also read the config when the first chunk arrives twice.
    repeat_display = SimulatedDisplay(stored, device.width * device.height // 8, repeat_first_chunk=True)
    repeat_log, repeat_config = session(repeat_display, expected_warnings=("Config chunk 0 delivered twice",))
    repeated, _ = odspike.split_config_read(repeat_log)
    assert repeated == repeat_display.notifications and len(repeated) == len(notifications) + 1
    assert serialize_display_config(repeat_config.displays[0]) == serialize_display_config(device.build(0).displays[0])
    assert odspike.reassemble_config(repeated) == odspike.reassemble_config(notifications) == stored

    vector = odspike.config_vector(
        notifications,
        name=device.name,
        description=device.summary,
        provenance={
            "kind": "generated",
            "generator": "spike/gen_golden_vectors.py",
            "chunking": "Firmware_Unified shared/core/od_config_read.c (frames of at most 100 bytes)",
            "length_field": device.length_field,
        },
        notifications_with_repeat=repeated,
    )
    assert bytes.fromhex(vector["config_hex"]) == stored
    path = f"config/{device.name}.json"
    out[path] = as_json(vector)
    return {
        "file": path,
        "sha256": sha256(out[path]),
        "device": device.name,
        "config_length": vector["config_length"],
        "notifications": len(notifications),
        "crc16": vector["crc16"],
        "display": {
            k: vector["display"][k]
            for k in ("pixel_width", "pixel_height", "rotation", "color_scheme", "transmission_modes", "partial_update_support")
        },
    }


def generate() -> dict[str, bytes]:
    out: dict[str, bytes] = {}
    images: dict[tuple[int, int], str] = {}
    frames, uploads, configs = [], [], []
    for device in DEVICES:
        frames += frame_entries(device, out, images)
        device_uploads, config_log = upload_entries(device, out)
        uploads += device_uploads
        configs.append(config_entry(device, out, config_log))

    manifest = {
        "about": "Generated by spike/gen_golden_vectors.py. Do not edit; see README.md.",
        "generator": {
            "script": "spike/gen_golden_vectors.py",
            "python": f"{sys.version_info.major}.{sys.version_info.minor}",
            "py-opendisplay": version("py-opendisplay"),
            "epaper-dithering": version("epaper-dithering"),
            "numpy": version("numpy"),
            "pillow": version("pillow"),
            "zlib": zlib.ZLIB_RUNTIME_VERSION,
        },
        "protocol_reference": FIRMWARE_REFERENCE,
        "images": [
            {"file": path, "width": w, "height": h, "format": "PBM P4 (1 = black)", "sha256": sha256(out[path])}
            for (w, h), path in sorted(images.items(), key=lambda item: item[1])
        ],
        "frames": frames,
        "uploads": uploads,
        "configs": configs,
    }
    out["manifest.json"] = as_json(manifest)
    return out


def write(out_dir: Path, files: dict[str, bytes]) -> tuple[int, list[Path]]:
    """Write ``files`` under ``out_dir``; remove files in the owned subdirectories it no longer writes."""
    changed = 0
    for relative, data in sorted(files.items()):
        path = out_dir / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        if not path.exists() or path.read_bytes() != data:
            path.write_bytes(data)
            changed += 1
    removed = []
    for sub in OWNED_DIRS:
        for path in sorted((out_dir / sub).glob("*")):
            if path.is_file() and path.relative_to(out_dir).as_posix() not in files:
                path.unlink()
                removed.append(path)
    return changed, removed


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n", 1)[0])
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT, help=f"output directory (default: {DEFAULT_OUT})")
    args = parser.parse_args(argv)

    with opendisplay_warnings() as warnings:
        files = generate()
    if warnings:
        for message in warnings:
            print(f"py-opendisplay warned: {message}", file=sys.stderr)
        print("refusing to write vectors from a run that logged unexpected warnings", file=sys.stderr)
        return 1

    changed, removed = write(args.out, files)
    total = sum(len(data) for data in files.values())
    print(f"{len(files)} files, {total} bytes in {args.out}: {changed} written, {len(files) - changed} unchanged")
    for path in removed:
        print(f"removed {path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
