#!/usr/bin/env python3
"""Draws icon/icon_sokoban.pcx (64 x 40, 8-bit PCX): the worker of Sokoban
pushing a crate, from the pictures in tools/make_sprites.py. Colour 13 of the
sprite canvas (transparent) becomes index 0 for build_icon.py; index 1..16 =
GEOS colour + 1. Copyright 2026 Johannes Möller, Syhra - Apache License 2.0"""
from pathlib import Path
import struct
import make_sprites as ms

W, H = 64, 40
img = [[0] * W for _ in range(H)]


def put(sprite, x0, y0):
    for y, row in enumerate(sprite):
        for x, c in enumerate(row):
            if c != ms.T and 0 <= y0 + y < H and 0 <= x0 + x < W:
                img[y0 + y][x0 + x] = int(c) + 1


put(ms.side(36, 1, True), -2, 2)
put(ms.crate(32), 31, 6)


def rle(row):
    out, i = bytearray(), 0
    while i < len(row):
        n = 1
        while i + n < len(row) and row[i + n] == row[i] and n < 63:
            n += 1
        if n > 1 or row[i] >= 0xC0:
            out += bytes((0xC0 | n, row[i]))
        else:
            out.append(row[i])
        i += n
    return out


hdr = struct.pack('<BBBBHHHHHH', 10, 5, 1, 8, 0, 0, W - 1, H - 1, 72, 72)
hdr += b'\0' * 48 + bytes((0, 1)) + struct.pack('<HH', W, 1) + b'\0' * 58
pal = bytearray(768)
for i, rgb in enumerate(ms.PAL):
    pal[3 * i + 3:3 * i + 6] = bytes(rgb)
out = Path(__file__).resolve().parent.parent / 'icon' / 'icon_sokoban.pcx'
out.write_bytes(hdr + b''.join(rle(r) for r in img) + b'\x0c' + pal)
print(out)
