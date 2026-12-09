"""Shared helpers for the Limits OpenDisplay spike scripts.

``gen_golden_vectors.py`` runs py-opendisplay against a simulated display, and
``push_test_image.py`` runs it against real hardware. Both record the exchange with
``RecordingTransport`` and write it in the formats described in
``helper/Fixtures/opendisplay/README.md``, so a capture from a real display can sit next to
the generated vectors.

Nothing in this module talks to Bluetooth.
"""

from __future__ import annotations

import dataclasses
import time
from collections.abc import Callable, Iterable, Sequence
from typing import Any

import numpy as np

from opendisplay.models.config import DisplayConfig
from opendisplay.protocol import calculate_config_crc, parse_config_response
from opendisplay.protocol.config_parser import _get_packet_size  # the pinned library's packet-size table

#: MAX_RESPONSE_DATA_SIZE (opendisplay_protocol.h): the largest notification a display sends,
#: header included.
MAX_RESPONSE_DATA_SIZE = 100
#: ``[00 40]``: the READ_CONFIG command as written (opcode 0x0040, big-endian), and also the
#: first two bytes of each notification that answers it.
CONFIG_READ_ECHO = bytes([0x00, 0x40])

# --------------------------------------------------------------------------------------------
# Test card
# --------------------------------------------------------------------------------------------


def _hash_bits(x: np.ndarray, y: np.ndarray, seed: int = 0x4C494D54) -> np.ndarray:
    """Deterministic pseudo-random bits from pixel coordinates (murmur3's 32-bit finalizer).

    Integer arithmetic only, so it gives the same bits on every platform and NumPy version.
    """
    mask = np.uint64(0xFFFFFFFF)
    h = (x.astype(np.uint64) * np.uint64(0x9E3779B1) + y.astype(np.uint64) * np.uint64(0x85EBCA77) + np.uint64(seed)) & mask
    h ^= h >> np.uint64(16)
    h = (h * np.uint64(0x85EBCA6B)) & mask
    h ^= h >> np.uint64(13)
    h = (h * np.uint64(0xC2B2AE35)) & mask
    h ^= h >> np.uint64(16)
    return (h & np.uint64(1)).astype(bool)


def testcard(width: int, height: int) -> np.ndarray:
    """A black-and-white test card, ``height`` x ``width``; True is black.

    Every pixel is pure black or pure white, so no threshold or dither choice can change it.
    The layout follows the card's own width and height, so a portrait card is drawn for
    portrait, not rotated:

    - a one-pixel border;
    - top left: a letter F, which looks different under every rotation and mirror;
    - top right: three usage-style bars (outline plus fill) at 3/4, 1/2 and 1/10;
    - bottom left: a bit-order ladder (one black pixel per byte, moving one bit per row),
      then a 1-pixel and a 2-pixel checkerboard;
    - bottom right: pseudo-random noise, so every byte value turns up.
    """
    if width < 64 or height < 64:
        raise ValueError(f"the test card needs at least 64x64 pixels, not {width}x{height}")
    y, x = np.mgrid[0:height, 0:width]
    black = np.zeros((height, width), dtype=bool)

    black |= (x == 0) | (y == 0) | (x == width - 1) | (y == height - 1)

    half_w, half_h = width // 2, height // 2
    m = max(4, min(width, height) // 40)

    # Top left: F.
    g = min(half_w, half_h) - 2 * m
    s = max(2, g // 5)
    box = (x >= m) & (x < m + g) & (y >= m) & (y < m + g)
    mid = m + (g - s) // 2
    black |= box & (x < m + s)
    black |= box & (y < m + s)
    black |= box & (y >= mid) & (y < mid + s) & (x < m + (2 * g) // 3)

    # Top right: bars.
    left, right = half_w + m, width - m
    band = (half_h - m) // 3
    for i, (num, den) in enumerate(((3, 4), (1, 2), (1, 10))):
        top = m + i * band
        bottom = top + band - m
        rows = (y >= top) & (y < bottom)
        cols = (x >= left) & (x < right)
        black |= rows & cols & ((y == top) | (y == bottom - 1) | (x == left) | (x == right - 1))
        black |= rows & (x >= left) & (x < left + ((right - left) * num) // den)

    # Bottom left: ladder, then checkerboards.
    left, right = m, half_w - m
    top, bottom = half_h + m, height - m
    split = top + (bottom - top) // 2
    cols = (x >= left) & (x < right)
    black |= cols & (y >= top) & (y < split) & ((x & 7) == ((y - top) & 7))
    checker_mid = left + (right - left) // 2
    rows = (y >= split) & (y < bottom)
    black |= rows & (x >= left) & (x < checker_mid) & (((x + y) & 1) == 1)
    black |= rows & (x >= checker_mid) & (x < right) & ((((x >> 1) + (y >> 1)) & 1) == 1)

    # Bottom right: noise.
    noise = (x >= half_w + m) & (x < width - m) & (y >= half_h + m) & (y < height - m)
    black |= noise & _hash_bits(x, y)
    return black


def to_gray_image(black: np.ndarray) -> Any:
    """A Pillow ``L`` image of a black/white array: 0 where black, 255 where white."""
    from PIL import Image  # pylint: disable=import-outside-toplevel

    return Image.fromarray(np.where(black, 0, 255).astype(np.uint8))


def encode_pbm(black: np.ndarray) -> bytes:
    """Binary PBM (P4): rows MSB first, padded to a byte, and 1 is black (PBM's own convention)."""
    height, width = black.shape
    return f"P4\n{width} {height}\n".encode("ascii") + np.packbits(black, axis=1).tobytes()


def rotate_clockwise(black: np.ndarray, quarter_turns: int) -> np.ndarray:
    """Rotate an image array clockwise by ``quarter_turns`` x 90 degrees."""
    return np.rot90(black, k=-quarter_turns)


def pack_mono(black: np.ndarray) -> bytes:
    """OpenDisplay MONO packing, written independently of py-opendisplay.

    1 bit per pixel, rows top to bottom, most significant bit first, 1 for white and 0 for
    black, each row padded to a whole byte with 0 bits (the padding py-opendisplay uses).
    """
    return np.packbits(~black, axis=1).tobytes()


# --------------------------------------------------------------------------------------------
# Recording
# --------------------------------------------------------------------------------------------


@dataclasses.dataclass(frozen=True)
class Exchange:
    """One frame on the link: ``>`` written by the host, ``<`` notified by the display."""

    direction: str
    data: bytes
    at: float
    """Seconds since the recording started."""


class RecordingTransport:
    """An opendisplay ``Transport`` that records every frame passing through another one.

    Anything else the library asks of the transport (``max_frame``, ``device_name``,
    ``is_connected``, ``redraw_keys``...) is passed straight through.
    """

    def __init__(self, inner: Any, clock: Callable[[], float] = time.monotonic) -> None:
        object.__setattr__(self, "_inner", inner)
        object.__setattr__(self, "_clock", clock)
        object.__setattr__(self, "_t0", clock())
        object.__setattr__(self, "log", [])

    def __getattr__(self, name: str) -> Any:
        return getattr(self._inner, name)

    def __setattr__(self, name: str, value: Any) -> None:
        setattr(self._inner, name, value)

    def _record(self, direction: str, data: bytes) -> None:
        self.log.append(Exchange(direction, bytes(data), self._clock() - self._t0))

    async def connect(self) -> None:
        await self._inner.connect()

    async def disconnect(self) -> None:
        await self._inner.disconnect()

    async def write_command(self, data: bytes, response: bool = True, drain_stale: bool = True) -> None:
        self._record(">", data)
        await self._inner.write_command(data, response=response, drain_stale=drain_stale)

    async def read_response(self, timeout: float = 5.0) -> bytes:
        data = await self._inner.read_response(timeout=timeout)
        self._record("<", data)
        return data

    def drain_notifications(self) -> int:
        return int(self._inner.drain_notifications())

    async def clear_cache(self) -> bool:
        return bool(await self._inner.clear_cache())


def format_transcript(log: Iterable[Exchange]) -> str:
    """One line per frame: ``>`` or ``<``, a space, then the frame in lowercase hex."""
    return "".join(f"{e.direction} {e.data.hex()}\n" for e in log)


def parse_transcript(text: str) -> list[tuple[str, bytes]]:
    """The inverse of ``format_transcript``."""
    frames = []
    for number, line in enumerate(text.splitlines(), start=1):
        direction, _, data = line.partition(" ")
        if direction not in (">", "<") or not data:
            raise ValueError(f"line {number}: expected '> hex' or '< hex', got {line!r}")
        frames.append((direction, bytes.fromhex(data)))
    return frames


def split_config_read(log: Sequence[Exchange]) -> tuple[list[bytes], int]:
    """The READ_CONFIG notifications in ``log`` and the index of the first frame after them.

    The read is the first ``> 0040`` write and every notification read before the next write.

    Raises:
        ValueError: ``log`` has no ``> 0040`` write.
    """
    start = next((i for i, e in enumerate(log) if e.direction == ">" and e.data == CONFIG_READ_ECHO), None)
    if start is None:
        raise ValueError("the log has no config read (> 0040)")
    end = start + 1
    while end < len(log) and log[end].direction == "<":
        end += 1
    return [e.data for e in log[start + 1 : end]], end


# --------------------------------------------------------------------------------------------
# Config read
# --------------------------------------------------------------------------------------------


def crc16_ccitt_false(data: bytes) -> int:
    """CRC-16/CCITT-FALSE (poly 0x1021, init 0xFFFF, no reflection, no final XOR), as stored."""
    crc = 0xFFFF
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) & 0xFFFF if crc & 0x8000 else (crc << 1) & 0xFFFF
    return crc


def config_read_notifications(blob: bytes, frame_max: int = MAX_RESPONSE_DATA_SIZE) -> list[bytes]:
    """Split a stored config into READ_CONFIG notifications as Firmware_Unified does.

    ``[0x00][0x40][chunk:2 LE]``, then ``[total_len:2 LE]`` on chunk 0 only, then as much of
    the config as fits in ``frame_max`` bytes (shared/core/od_config_read.c).
    """
    if not blob:
        raise ValueError("a display with no config answers [FF 40 00 00], not chunks")
    frames, offset, chunk = [], 0, 0
    while offset < len(blob):
        header = CONFIG_READ_ECHO + chunk.to_bytes(2, "little")
        if chunk == 0:
            header += len(blob).to_bytes(2, "little")
        take = min(len(blob) - offset, frame_max - len(header))
        frames.append(header + blob[offset : offset + take])
        offset += take
        chunk += 1
    return frames


def reassemble_config(notifications: Sequence[bytes]) -> bytes:
    """Reassemble READ_CONFIG notifications, written from the protocol text, not py-opendisplay.

    As opendisplay_protocol.h SECTION 11.2 rule 6 says: chunks are taken by chunk number up to
    chunk 0's ``total_len``, and an exact repeat of the previous notification is dropped. Any
    other gap or reorder is an error, and so are ``[FF 40 00 00]`` and a total of 0, which both
    mean the display has no config.

    Raises:
        ValueError: A notification that is not a config-read chunk, a missing or reordered
            chunk, no config, or fewer bytes than ``total_len``.
    """
    total: int | None = None
    data = bytearray()
    previous: bytes | None = None
    expected = 0
    for frame in notifications:
        if len(frame) >= 2 and frame[0] == 0xFF and frame[1] == 0x40:
            raise ValueError("the display has no stored config")
        if len(frame) < 4 or frame[1] != 0x40 or frame[0] not in (0x00, 0x80):
            raise ValueError(f"not a config-read chunk: {frame[:8].hex()}")
        if frame == previous:
            continue
        number = int.from_bytes(frame[2:4], "little")
        if number != expected:
            raise ValueError(f"expected chunk {expected}, got chunk {number}")
        if number == 0:
            total = int.from_bytes(frame[4:6], "little")
            if total == 0:
                raise ValueError("the display has no stored config (total 0)")
            data += frame[6:]
        else:
            data += frame[4:]
        previous = frame
        expected += 1
        if total is not None and len(data) >= total:
            break
    if total is None or len(data) < total:
        raise ValueError(f"config read stopped at {len(data)} of {total} bytes")
    return bytes(data[:total])


def walk_packets(blob: bytes) -> list[dict[str, int]]:
    """The packets of a stored config, in order (opendisplay_structs.h, config container).

    Types 0x00-0x7F are ``[number][type][payload]`` with a size fixed by the type; types
    0x80-0xFF are ``[number][type][length:2 LE][body]``, so a reader can skip one it does not
    know. ``number`` is an instance index that readers ignore.

    Raises:
        ValueError: A legacy type with no known size, or packets that overrun the CRC.
    """
    packets, offset, end = [], 3, len(blob) - 2
    while offset + 2 <= end:
        number, packet_type = blob[offset], blob[offset + 1]
        if packet_type >= 0x80:
            header, size = 4, int.from_bytes(blob[offset + 2 : offset + 4], "little")
        else:
            header, size = 2, _get_packet_size(packet_type)
            if size is None:
                raise ValueError(f"packet type 0x{packet_type:02x} at offset {offset} has no known size")
        packets.append({"offset": offset, "number": number, "type": packet_type, "header_length": header, "payload_length": size})
        offset += header + size
    if offset != end:
        raise ValueError(f"packets end at {offset}, the CRC starts at {end}")
    return packets


#: The 46-byte payload of a 0x20 display packet: (name, offset, size), little-endian integers,
#: from struct DisplayConfig in Firmware_Unified shared/protocol/opendisplay_structs.h. Names are
#: py-opendisplay's; the firmware calls tag_type ``legacy_tag_type`` and splits reserved_pins
#: into ``cs_pin_2`` and ``aux_pin_1`` to ``aux_pin_6``.
DISPLAY_LAYOUT: tuple[tuple[str, int, int], ...] = (
    ("instance_number", 0, 1),
    ("display_technology", 1, 1),
    ("panel_ic_type", 2, 2),
    ("pixel_width", 4, 2),
    ("pixel_height", 6, 2),
    ("active_width_mm", 8, 2),
    ("active_height_mm", 10, 2),
    ("tag_type", 12, 2),
    ("rotation", 14, 1),
    ("reset_pin", 15, 1),
    ("busy_pin", 16, 1),
    ("dc_pin", 17, 1),
    ("cs_pin", 18, 1),
    ("data_pin", 19, 1),
    ("partial_update_support", 20, 1),
    ("color_scheme", 21, 1),
    ("transmission_modes", 22, 1),
    ("clk_pin", 23, 1),
    ("reserved_pins", 24, 7),
    ("full_update_mC", 31, 2),
    ("frame_split", 33, 1),
    ("frame_scan", 34, 1),
    ("part_width", 35, 2),
    ("part_stride", 37, 2),
    ("plane_invert", 39, 1),
    ("pixel_pack", 40, 1),
    ("row_order", 41, 1),
    ("reserved", 42, 4),
)
DISPLAY_PAYLOAD_SIZE = 46
_BYTE_STRING_FIELDS = frozenset({"reserved_pins", "reserved"})


def parse_display_payload(payload: bytes) -> dict[str, Any]:
    """The 0x20 fields from ``DISPLAY_LAYOUT``, in wire order; byte strings as lowercase hex."""
    if len(payload) != DISPLAY_PAYLOAD_SIZE:
        raise ValueError(f"a 0x20 payload is {DISPLAY_PAYLOAD_SIZE} bytes, not {len(payload)}")
    fields: dict[str, Any] = {}
    for name, offset, size in DISPLAY_LAYOUT:
        raw = payload[offset : offset + size]
        fields[name] = raw.hex() if name in _BYTE_STRING_FIELDS else int.from_bytes(raw, "little")
    return fields


def display_fields(display: DisplayConfig) -> dict[str, Any]:
    """Every 0x20 field py-opendisplay parsed, byte strings as lowercase hex."""
    fields: dict[str, Any] = {}
    for field in dataclasses.fields(display):
        value = getattr(display, field.name)
        fields[field.name] = value.hex() if isinstance(value, bytes) else value
    return fields


def config_vector(
    notifications: Sequence[bytes],
    *,
    name: str,
    description: str,
    provenance: dict[str, Any],
    notifications_with_repeat: Sequence[bytes] | None = None,
) -> dict[str, Any]:
    """A config-read golden vector (helper/Fixtures/opendisplay/config/*.json) from notifications.

    Raises:
        ValueError: The notifications do not reassemble, or the stored CRC is wrong.
    """
    blob = reassemble_config(notifications)
    stored_crc = int.from_bytes(blob[-2:], "little")
    crc = calculate_config_crc(blob[:-2])
    if crc != stored_crc or crc16_ccitt_false(b"\x00\x00" + blob[2:-2]) != crc:
        raise ValueError(f"CRC mismatch: stored 0x{stored_crc:04x}, computed 0x{crc:04x}")
    config = parse_config_response(blob)
    packets = walk_packets(blob)
    # Mode 0 addresses the 0x20 packet whose payload says instance_number 0 (SECTION 11.1 rule 6);
    # the packet header's number is not used to pick it.
    display_packet = next(
        (p for p in packets if p["type"] == 0x20 and blob[p["offset"] + p["header_length"]] == 0), None
    )
    display = next((d for d in config.displays if d.instance_number == 0), None)
    if display_packet is None or display is None:
        raise ValueError("the config has no 0x20 display packet with instance_number 0")
    payload_at = display_packet["offset"] + display_packet["header_length"]
    display_payload = blob[payload_at : payload_at + display_packet["payload_length"]]
    fields = parse_display_payload(display_payload)
    if fields != display_fields(display):
        raise ValueError(f"the firmware layout and py-opendisplay disagree: {fields} != {display_fields(display)}")
    vector: dict[str, Any] = {
        "name": name,
        "description": description,
        "provenance": provenance,
        "request_hex": CONFIG_READ_ECHO.hex(),
        "notifications_hex": [n.hex() for n in notifications],
    }
    if notifications_with_repeat is not None:
        vector["notifications_with_repeat_hex"] = [n.hex() for n in notifications_with_repeat]
    vector.update(
        {
            "config_hex": blob.hex(),
            "config_length": len(blob),
            "length_field": int.from_bytes(blob[0:2], "little"),
            "config_version": blob[2],
            "crc16": f"0x{crc:04x}",
            "crc16_if_length_field_not_zeroed": f"0x{crc16_ccitt_false(blob[:-2]):04x}",
            "packets": [
                {
                    "offset": p["offset"],
                    "number": p["number"],
                    "type": f"0x{p['type']:02x}",
                    "header_length": p["header_length"],
                    "payload_length": p["payload_length"],
                }
                for p in packets
            ],
            "display_packet_offset": display_packet["offset"],
            "display_payload_hex": display_payload.hex(),
            "display": fields,
        }
    )
    return vector
