#!/usr/bin/env python3
"""Draws the TailCraft logo: a cat sitting on a grass block, 32x32 pixel art.

Stdlib only. Writes logo.svg, logo-512.png and logo-256.png next to this file:
    python3 docs/assets/make-logo.py
"""
import os
import struct
import zlib

PALETTE = {
    "B": "#5B6C8F",  # cat body
    "S": "#3E4A66",  # cat shade
    "W": "#F2F2F2",  # muzzle, chest and paws
    "E": "#8FD3FF",  # eye
    "K": "#1E2233",  # pupil
    "P": "#E8A0B4",  # nose and inner ears
    "G": "#5DAA3B",  # grass
    "g": "#3F7F27",  # grass shade
    "D": "#8A5A33",  # dirt
    "d": "#6B4426",  # dirt speckle
    "L": "#A8754A",  # dirt highlight
}

CAT = [  # rows 0-19; "." is transparent
    "..................S......S......",
    "..................SB....BS......",
    "......BBB.........SPB..BPS......",
    ".....SB.BB........SPBBBBPS......",
    ".....SB..B.......SBBBBBBBBB.....",
    ".....SB.SB.......SBBBBBEEBB.....",
    ".....SB..........SBBBBBEKBB.....",
    ".....SB..........SBBBBBWWWWP....",
    ".....SB..........SBBBBWWWWWW....",
    ".....SB..........SBBBBWWWW......",
    ".....SB........SBBBBBWWWW.......",
    ".....SB.....SBBBBBBBBWWWW.......",
    ".....SB...SBBBBBBBBBBWWWW.......",
    ".....SB..SBBBBBBBBBBBWWWW.......",
    ".....SB.SBBBBBBBBBBBBWWWW.......",
    ".....SB.SBBBBBBBBBSBSBBB........",
    ".....SB.SBBBBBBBBBSBSBBB........",
    "......SBSBBBBBBBBBSBSBBB........",
    ".......SBSBBBBBBBBSBSBBB........",
    ".........SSSSWWWWSSSWWWW........",
]

BLOCK = [  # rows 20-31, columns 2-29: grass top with an uneven edge, then dirt
    "GGGGGGGGGGGGGGGGGGGGGGGGGGGG",
    "GGgGGGGGgGGGGGGgGGGGGgGGGGGG",
    "gGGgGGGgGGGGgGGGgGGGGgGGGgGG",
    "gDgggDDgGgDDDggDDgDggDDDgDgg",
    "DdDgDDDDDgDDLDDDgDDDDdDDgDDD",
    "DDLDDdDDDDDdDLDDDDdDDDLDDDdD",
    "dDDDDDLDDdDDDDDLDDDDdDDDDDLD",
    "DDdDLDDDDDDDdDDDDdDLDDDDdDDD",
    "DLDDDDdDDLDDDDDDDDLDDdDDDDDd",
    "DDDdDDDDDDdDLDDdDDDDDDLDDdDD",
    "dDDDDLDDdDDDDDDDdDDLDDDDDDDD",
    "dddddddddddddddddddddddddddd",
]

PIXELS = CAT + [".." + row + ".." for row in BLOCK]
assert len(PIXELS) == 32 and all(len(r) == 32 for r in PIXELS), "the map must be 32x32"
assert set("".join(PIXELS)) <= set(PALETTE) | {"."}, "unknown palette letter"
assert len(PALETTE) <= 12


def rgb(hex_colour):
    return bytes(int(hex_colour[i:i + 2], 16) for i in (1, 3, 5))


def svg():
    rects = [
        f'<rect x="{x}" y="{y}" width="1" height="1" fill="{PALETTE[c]}"/>'
        for y, row in enumerate(PIXELS) for x, c in enumerate(row) if c != "."
    ]
    return ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" width="512" height="512" '
            'shape-rendering="crispEdges">\n<title>TailCraft</title>\n' + "\n".join(rects) + "\n</svg>\n")


def png(scale):
    """RGBA PNG, each art pixel scaled to scale x scale (nearest neighbour)."""
    raw = bytearray()
    for row in PIXELS:
        line = b"".join((rgb(PALETTE[c]) + b"\xff" if c != "." else b"\0\0\0\0") * scale for c in row)
        raw += (b"\0" + line) * scale  # filter type 0 per scanline
    size = 32 * scale

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes(raw), 9))
            + chunk(b"IEND", b""))


if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__))
    with open(os.path.join(here, "logo.svg"), "w") as f:
        f.write(svg())
    for scale in (16, 8):
        with open(os.path.join(here, f"logo-{32 * scale}.png"), "wb") as f:
            f.write(png(scale))
