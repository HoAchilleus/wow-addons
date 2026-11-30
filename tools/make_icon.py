#!/usr/bin/env python3
"""Draws Profiteer's pound-sign icon.

The £ is drawn as one even-width stroke along a few curves (the hook at the
top, the stem, the crossbar and the wavy base), anti-aliased by sampling each
pixel 16 times. Writes:

    addons/Profiteer/media/pound.tga   what the game loads (64x64, 32-bit)
    addons/Profiteer/media/pound.png   the same, to look at

    python tools/make_icon.py
"""
from __future__ import annotations

import math
import struct
import zlib
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
OUT = REPO / "addons" / "Profiteer" / "media"

SIZE = 64
SAMPLES = 4                  # per axis, so 16 per pixel
COLOR = (255, 209, 0)        # the game's gold, as in its own headings
STROKE = 25.0                # stroke width, in the design's 300-unit square

Point = tuple[float, float]


def bezier(p0: Point, p1: Point, p2: Point, p3: Point, steps: int = 40) -> list[Point]:
    out = []
    for i in range(steps + 1):
        t = i / steps
        u = 1 - t
        out.append((
            u**3 * p0[0] + 3 * u * u * t * p1[0] + 3 * u * t * t * p2[0] + t**3 * p3[0],
            u**3 * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t**3 * p3[1],
        ))
    return out


def arc(cx: float, cy: float, r: float, start: float, end: float, steps: int = 40) -> list[Point]:
    """Degrees, 0 = east, 90 = up (y grows downwards, as in the design)."""
    return [
        (cx + r * math.cos(math.radians(a)), cy - r * math.sin(math.radians(a)))
        for a in (start + (end - start) * i / steps for i in range(steps + 1))
    ]


# The glyph's centre lines in a 300x300 design square, after the reference.
STROKES: list[list[Point]] = [
    # The hook, from its tip on the right over the top, running on into the
    # stem, which curves left into the base: one stroke, so there's no seam.
    arc(168, 80, 45, 8, 180) + bezier((123, 80), (123, 140), (128, 185), (84, 214))[1:],
    # The crossbar.
    [(72, 138), (176, 138)],
    # The base: a gentle wave from the bottom left to the right.
    bezier((70, 222), (115, 188), (150, 232), (222, 208)),
]


def distance(p: Point, a: Point, b: Point) -> float:
    ax, ay = a
    bx, by = b
    dx, dy = bx - ax, by - ay
    length = dx * dx + dy * dy
    t = 0.0 if length == 0 else max(0.0, min(1.0, ((p[0] - ax) * dx + (p[1] - ay) * dy) / length))
    return math.hypot(ax + t * dx - p[0], ay + t * dy - p[1])


def beyond(p: Point, end: Point, before: Point) -> bool:
    """True if p lies just past `end`, going from `before` towards it. Only
    near the end, so a curving stroke doesn't cut away its own far parts."""
    if math.hypot(p[0] - end[0], p[1] - end[1]) > STROKE:
        return False
    return (p[0] - end[0]) * (end[0] - before[0]) + (p[1] - end[1]) * (end[1] - before[1]) > 0


def in_stroke(p: Point, line: list[Point], half: float) -> bool:
    """Within half the stroke width of the line, but not past either end:
    the ends are cut square, like the reference."""
    if beyond(p, line[0], line[1]) or beyond(p, line[-1], line[-2]):
        return False
    return any(distance(p, line[i], line[i + 1]) <= half for i in range(len(line) - 1))


def render() -> list[list[float]]:
    """Coverage (0..1) of each pixel, top row first."""
    xs = [p[0] for line in STROKES for p in line]
    ys = [p[1] for line in STROKES for p in line]
    # Fit the glyph, stroke included, into the square with a small margin.
    left, right = min(xs) - STROKE / 2, max(xs) + STROKE / 2
    top, bottom = min(ys) - STROKE / 2, max(ys) + STROKE / 2
    scale = (SIZE - 4) / max(right - left, bottom - top)
    ox = (SIZE - (right - left) * scale) / 2 - left * scale
    oy = (SIZE - (bottom - top) * scale) / 2 - top * scale
    half = STROKE / 2
    grid = []
    for py in range(SIZE):
        row = []
        for px in range(SIZE):
            hits = 0
            for sy in range(SAMPLES):
                for sx in range(SAMPLES):
                    # The sample point, back in design units.
                    x = (px + (sx + 0.5) / SAMPLES - ox) / scale
                    y = (py + (sy + 0.5) / SAMPLES - oy) / scale
                    if any(in_stroke((x, y), line, half) for line in STROKES):
                        hits += 1
            row.append(hits / (SAMPLES * SAMPLES))
        grid.append(row)
    return grid


def write_tga(path: Path, grid: list[list[float]]) -> None:
    # Uncompressed 32-bit true colour, rows from the top (descriptor 0x28).
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, SIZE, SIZE, 32, 0x28)
    pixels = bytearray()
    for row in grid:
        for a in row:
            pixels += bytes((COLOR[2], COLOR[1], COLOR[0], round(a * 255)))
    path.write_bytes(header + bytes(pixels))


def write_png(path: Path, grid: list[list[float]]) -> None:
    raw = bytearray()
    for row in grid:
        raw.append(0)
        for a in row:
            raw += bytes((*COLOR, round(a * 255)))

    def chunk(kind: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
    path.write_bytes(png)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    grid = render()
    write_tga(OUT / "pound.tga", grid)
    write_png(OUT / "pound.png", grid)
    print(f"wrote {OUT / 'pound.tga'} and pound.png")


if __name__ == "__main__":
    main()
