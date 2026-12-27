"""Generate the Customer PWA icons using the shopping-bag mark from BTHWANI navigation."""
import math
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent / "apps" / "customer" / "public" / "pwa"
SEGMENTS = [(4, 8, 20, 8), (20, 8, 19, 21), (19, 21, 5, 21),
            (5, 21, 4, 8), (8, 9, 8, 6), (16, 6, 16, 9)]


def distance(x, y, segment):
    ax, ay, bx, by = segment
    dx, dy = bx - ax, by - ay
    t = max(0, min(1, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)))
    return math.hypot(x - ax - t * dx, y - ay - t * dy)


def coverage(x, y):
    d = min(distance(x, y, segment) for segment in SEGMENTS)
    if y <= 6:
        d = min(d, abs(math.hypot(x - 12, y - 6) - 4))
    return d < 0.9


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


for size in (192, 512):
    rows = bytearray()
    for y in range(size):
        rows.append(0)
        for x in range(size):
            hits = sum(coverage((x + sx / 2) / size * 38 - 7,
                                (y + sy / 2) / size * 38 - 7)
                       for sx in (0.5, 1.5) for sy in (0.5, 1.5))
            rows.extend(round(bg + (255 - bg) * hits / 4) for bg in (18, 100, 93))
    header = struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b"")
    (ROOT / f"icon-{size}.png").write_bytes(png)
