#!/usr/bin/env python3
"""Draws all sprites of Sokoban and writes app/sprites.inc.

Every sprite is described once as flat shapes on a 32 x 32 unit canvas and
rendered in three sizes (24, 32, 48 pixels). Each pixel gets the colour that
covers most of it (black outlines win a little earlier), so the pictures stay
crisp pixel graphics in the 16 GEOS colours.

Format in sprites.inc: one byte per run, high nibble = colour, low nibble =
run length - 1; the runs of one row add up to the sprite size. Colour 13
(light magenta) is transparent.
Copyright 2026 Johannes Möller, Syhra - Apache License 2.0"""
from pathlib import Path
import sys
import numpy as np
from PIL import Image, ImageDraw

SIZES = (24, 32, 48)
PAL = [(0, 0, 0), (0, 0, 170), (0, 170, 0), (0, 170, 170), (170, 0, 0),
       (170, 0, 170), (170, 85, 0), (170, 170, 170), (85, 85, 85),
       (85, 85, 255), (85, 255, 85), (85, 255, 255), (255, 85, 85),
       (255, 85, 255), (255, 255, 85), (255, 255, 255)]
(BLACK, BLUE, GREEN, CYAN, RED, VIOLET, BROWN, LGREY, DGREY, LBLUE, LGREEN,
 LCYAN, LRED, T, YELLOW, WHITE) = range(16)
OS = 8                                  # sub-pixels per pixel


class C:
    """canvas in units of 1/32 sprite"""
    def __init__(self, size, bg=T):
        self.k = size * OS / 32
        self.size = size
        self.im = Image.new('L', (size * OS, size * OS), bg)
        self.d = ImageDraw.Draw(self.im)

    def s(self, pts):
        return [v * self.k for v in pts]

    def _box(self, b):
        x0, y0, x1, y1 = self.s(b)
        return [x0, y0, x1 - 1, y1 - 1]

    def rect(self, x0, y0, x1, y1, c):
        self.d.rectangle(self._box((x0, y0, x1, y1)), fill=c)

    def ell(self, x0, y0, x1, y1, c, o=None, w=1.0):
        if o is not None:
            self.d.ellipse(self._box((x0 - w, y0 - w, x1 + w, y1 + w)), fill=o)
        self.d.ellipse(self._box((x0, y0, x1, y1)), fill=c)

    def rnd(self, x0, y0, x1, y1, r, c, o=None, w=1.0):
        if o is not None:
            self.d.rounded_rectangle(self._box((x0 - w, y0 - w, x1 + w, y1 + w)), (r + w) * self.k, fill=o)
        self.d.rounded_rectangle(self._box((x0, y0, x1, y1)), r * self.k, fill=c)

    def poly(self, pts, c):
        self.d.polygon(self.s(pts), fill=c)

    def limb(self, x0, y0, x1, y1, w, c, o=BLACK, ow=1.0):
        """thick line with round ends and outline"""
        for width, col in ((w + 2 * ow, o), (w, c)):
            self.d.line(self.s((x0, y0, x1, y1)), fill=col, width=max(1, round(width * self.k)))
            for x, y in ((x0, y0), (x1, y1)):
                r = width / 2
                self.d.ellipse(self.s((x - r, y - r, x + r, y + r)), fill=col)

    def done(self):
        a = np.asarray(self.im).reshape(self.size, OS, self.size, OS).transpose(0, 2, 1, 3)
        a = a.reshape(self.size, self.size, OS * OS)
        cnt = np.stack([(a == c).sum(2) for c in range(16)], 2).astype(float)
        cnt[:, :, BLACK] *= 1.35
        return cnt.argmax(2)


# ---------------------------------------------------------------- the worker
# The worker: white safety helmet, light green vest with a white band, blue
# sleeves, dark blue trousers and a brown pony tail.
SKIN, SLEEVE, VEST, VEST2, HAIR = YELLOW, LBLUE, LGREEN, GREEN, BROWN


def shadow(c):
    c.ell(7, 26.5, 25, 31.5, DGREY)


def foot(c, x, y, w=4.6):
    c.rnd(x - w / 2, y - 3, x + w / 2, y, 1.2, RED, BLACK, 0.9)


def legs(c, step):
    ly, ry = (29.6, 29.6)                # the stepping foot is lifted
    if step == 1: ly -= 2.4
    if step == 2: ry -= 2.4
    for x, y in ((12.8, ly), (19.2, ry)):
        c.limb(x, 23, x, y - 3.2, 3.6, BLUE)
        foot(c, x, y)


def vest(c, x0, x1):
    c.rnd(x0, 16.5, x1, 25.6, 2.6, VEST, BLACK)
    c.rect(x0, 21, x1, 22.8, WHITE)
    c.rect(x0, 22.8, x1, 23.5, VEST2)


def helmet(c, x0, x1, front_brim, rear_brim):
    m = (x0 + x1) / 2
    c.d.pieslice(c._box((x0 - 1, .6, x1 + 1, 18)), 180, 360, fill=BLACK)
    c.d.pieslice(c._box((x0, 1.6, x1, 17)), 180, 360, fill=WHITE)
    c.d.pieslice(c._box((x0, 1.6, x1, 17)), 300, 360, fill=LGREY)
    c.rnd(rear_brim, 8.2, front_brim, 10.2, 1, WHITE, BLACK, .9)
    c.rect(rear_brim + 1, 9.4, front_brim - .6, 10.2, LGREY)
    c.rnd(m - 1.7, .9, m + 1.7, 7.4, 1.4, LCYAN, CYAN, .8)      # ridge


def front(size, step=0, push=False, blink=False, win=False):
    c = C(size)
    shadow(c)
    legs(c, step)
    sw = {0: 0, 1: 1.6, 2: -1.6}[step]
    hands = []
    if win:
        for x0, x1 in ((10.5, 5.2), (21.5, 26.8)):
            c.limb(x0, 19, x1, 11, 3, SLEEVE); hands.append((x1, 9.8))
    elif not push:
        for x0, x1, d in ((10.4, 7.4, sw), (21.6, 24.6, -sw)):
            c.limb(x0, 18.6, x1, 22.5 + d, 3, SLEEVE); hands.append((x1, 24.2 + d))
    for x, y in hands:
        c.ell(x - 1.7, y - 1.7, x + 1.7, y + 1.7, SKIN, BLACK, .9)
    vest(c, 10.2, 21.8)
    c.poly((13.4, 16.4, 18.6, 16.4, 16, 21), SLEEVE)
    c.rect(15.6, 20.4, 16.4, 25.6, VEST2)
    if push:
        for x0, x1 in ((9.8, 11), (22.2, 21)):
            c.limb(x0, 19, x1, 24.6, 3, SLEEVE)
            c.ell(x1 - 1.9, 24.4, x1 + 1.9, 28, SKIN, BLACK, .9)
    # hair behind the face, then the face
    c.ell(7.6, 5, 24.4, 18.4, HAIR, BLACK)
    c.ell(9.8, 6, 22.2, 17.8, SKIN)
    c.poly((9.4, 9.5, 14.4, 9.5, 9.8, 13), HAIR); c.poly((22.6, 9.5, 17.6, 9.5, 22.2, 13), HAIR)
    if blink:
        c.rect(11.6, 12.7, 14.7, 14, BLACK); c.rect(17.3, 12.7, 20.4, 14, BLACK)
    else:
        for x in (13.2, 18.8):
            c.ell(x - 1.2, 11.4, x + 1.2, 14.8, BLACK)
            if size > 32: c.rect(x - .9, 11.8, x + .1, 12.8, WHITE)
    c.rect(10.8, 14.9, 12.4, 15.9, LRED); c.rect(19.6, 14.9, 21.2, 15.9, LRED)
    if win:
        c.ell(14, 14.4, 18, 17.2, RED); c.rect(13.8, 14, 18.2, 15, SKIN)
    else:
        c.rect(14.6, 15.8, 17.4, 16.7, RED)
    helmet(c, 8.6, 23.4, 24.6, 7.4)
    return c.done()


def back(size, step=0, push=False):
    c = C(size)
    shadow(c)
    legs(c, step)
    sw = {0: 0, 1: -1.6, 2: 1.6}[step]
    if push:
        for x0, x1 in ((10, 6), (22, 26)):
            c.limb(x0, 19, x1, 13, 3, SLEEVE)
            c.limb(x1, 13, x1 + (.6 if x1 < 16 else -.6), 5, 3, SLEEVE)
            c.ell(x1 - 1.7, 1.6, x1 + 1.7, 5.2, SKIN, BLACK, .9)
    else:
        for x0, x1, d in ((10.4, 7.4, sw), (21.6, 24.6, -sw)):
            c.limb(x0, 18.6, x1, 22.5 + d, 3, SLEEVE)
            c.ell(x1 - 1.7, 22.6 + d, x1 + 1.7, 26 + d, SKIN, BLACK, .9)
    vest(c, 10.2, 21.8)
    c.ell(8, 5, 24, 17.6, HAIR, BLACK)
    # pony tail, swinging with the steps
    t = {0: 0, 1: -1.4, 2: 1.4}[step]
    c.poly((12.6, 13, 19.4, 13, 19.2 + t, 20.6, 16 + t * 1.3, 24.6, 12.8 + t, 20.6), BLACK)
    c.poly((13.8, 13, 18.2, 13, 18 + t, 20.2, 16 + t * 1.3, 22.8, 14 + t, 20.2), HAIR)
    c.rnd(14.6, 12.2, 17.4, 14, .8, LBLUE, BLACK, .8)
    helmet(c, 8.6, 23.4, 24.6, 7.4)
    return c.done()


def side(size, step=0, push=False):
    """looking right; the program mirrors it for left"""
    c = C(size)
    shadow(c)
    lean = 1.6 if push else 0
    hip = 15.6 - lean * .5
    if step == 0: feet = ((hip - .6, 29.6), (hip + 1, 29.6))
    elif step == 1: feet = ((hip - 5, 28.2), (hip + 4.6, 29.6))
    else: feet = ((hip - 3.4, 29.6), (hip + 2.6, 28.4))
    if push:                            # far arm
        c.limb(17, 19.4, 25.6, 17.8, 2.8, BLUE)
    for x, y in feet:
        c.limb(hip, 23, x, y - 3.4, 3.8, BLUE)
        c.rnd(x - 2.2, y - 3, x + 3.2, y, 1.3, RED, BLACK, .9)
    v = lean * .4
    vest(c, 11.4 + v, 20.2 + v)
    h = lean
    # pony tail
    t = {0: 0, 1: -1.6, 2: -.6}[step]
    c.poly((10 + h, 10, 10.4 + h, 14.4, 5.4 + h + t, 19.6, 3.8 + h + t, 17, 5.4 + h, 11), BLACK)
    c.poly((10 + h, 11, 10 + h, 13.6, 5.6 + h + t, 18.2, 5 + h + t, 16.8, 6.2 + h, 11.9), HAIR)
    c.ell(8.6 + h, 5, 22.8 + h, 18.2, SKIN, BLACK)
    c.d.pieslice(c._box((8.6 + h, 5, 22 + h, 18.2)), 95, 215, fill=HAIR)
    c.poly((9 + h, 9, 16 + h, 9, 13.4 + h, 12.6, 9 + h, 13), HAIR)
    c.ell(12 + h, 12, 14.4 + h, 15, SKIN)
    c.ell(18.4 + h, 11.4, 20.8 + h, 14.8, BLACK)
    if size > 32: c.rect(18.8 + h, 11.8, 19.8 + h, 12.8, WHITE)
    c.rect(16.4 + h, 14.9, 18 + h, 15.9, LRED)
    c.rect(20 + h, 15.8, 22 + h, 16.7, RED)
    helmet(c, 8.8 + h, 22.6 + h, 25.6 + h, 8 + h)
    if push:                            # near arm
        c.limb(15.4, 20.4, 25.4, 20.8, 3, SLEEVE)
        c.rnd(25.6, 16.6, 28.6, 22.6, 1.4, SKIN, BLACK, .9)
    else:
        d = {0: 0, 1: 4, 2: -3}[step]
        c.limb(15.4, 19, 15.6 + d, 22.8, 3, SLEEVE)
        c.ell(14 + d * 1.15, 22.8, 17.4 + d * 1.15, 26.2, SKIN, BLACK, .9)
    return c.done()


# ---------------------------------------------------------------- the things
def crate(size, on=False):
    c = C(size)
    base, dark, hi, line = (YELLOW, BROWN, WHITE, BROWN) if on else (BROWN, RED, YELLOW, BLACK)
    c.rect(2.6, 4, 31.4, 31.4, DGREY)                 # shadow
    c.rnd(1, 1, 30, 30, 1.2, BLACK)
    c.rect(2, 2, 29, 29, base)
    if on:
        c.rect(6.5, 6.5, 24.5, 24.5, BROWN)
        for y in (6.5, 12.6, 18.7):
            c.rect(7.4, y + .9, 23.6, y + 5.2, YELLOW)
    else:
        c.rect(6.5, 6.5, 24.5, 24.5, BLACK)
        for y in (6.5, 12.6, 18.7):
            c.rect(7.4, y + .9, 23.6, y + 5.2, BROWN)
            c.rect(7.4, y + 4.1, 23.6, y + 5.2, RED)
    # brace from corner to corner
    if not on:
        c.poly((6.5, 20, 20, 6.5, 24.5, 6.5, 24.5, 11, 11, 24.5, 6.5, 24.5), BLACK)
        c.poly((7.4, 20.5, 20.5, 7.4, 23.6, 7.4, 23.6, 10.5, 10.5, 23.6, 7.4, 23.6), BROWN)
        c.poly((7.4, 20.5, 20.5, 7.4, 21.9, 7.4, 7.4, 21.9), YELLOW)
    # frame: light at the top left, dark at the bottom right
    c.rect(2, 2, 29, 3, hi); c.rect(2, 2, 3, 29, hi)
    c.rect(2.9, 28, 29, 29, dark); c.rect(28, 2.9, 29, 29, dark)
    c.rect(6.5, 2, 7.2, 6.5, line); c.rect(24, 24.5, 24.7, 29, line)
    c.rect(2, 24, 6.5, 24.7, line); c.rect(24.5, 6.5, 29, 7.2, line)
    nail = BROWN if on else YELLOW
    for x in (4.7, 26.3):
        for y in (4.7, 26.3):
            c.ell(x - .9, y - .9, x + .9, y + .9, nail)
    if on:                                            # a green tick
        c.limb(10.8, 16, 14.2, 19.8, 2.8, LGREEN, GREEN, 1.1)
        c.limb(14.2, 19.8, 21.4, 11, 2.8, LGREEN, GREEN, 1.1)
        c.d.line(c.s((10.8, 16, 14.2, 19.8)), fill=LGREEN, width=round(2.8 * c.k))
        c.ell(12.8, 18.4, 15.6, 21.2, LGREEN)
    return c.done()


def floor(size, v=0):
    c = C(size, LGREY)
    c.rect(0, 0, 32, 1, WHITE); c.rect(0, 0, 1, 32, WHITE)
    c.rect(0, 31, 32, 32, DGREY); c.rect(31, 0, 32, 32, DGREY)
    if v:                                             # a worn plate
        for x, y in ((8, 9), (9.4, 9), (22, 20), (23.4, 21), (12, 24), (20, 7)):
            c.rect(x, y, x + 1.3, y + 1.3, DGREY)
        for x, y in ((9, 10.4), (23.4, 22.4), (13.3, 25)):
            c.rect(x, y, x + 1.3, y + 1.3, WHITE)
    return c.done()


def goal(size, f=0):
    """overlay on the floor: a lamp ring that glows (f = 0 dark .. 2 bright)"""
    c = C(size)
    ring = (RED, LRED, YELLOW)[f]
    core = (LRED, YELLOW, WHITE)[f]
    r = 8.6
    c.ell(16 - r - 1, 16 - r - 1, 16 + r + 1, 16 + r + 1, DGREY)
    c.ell(16 - r, 16 - r, 16 + r, 16 + r, RED)
    c.ell(16 - 6.4, 16 - 6.4, 16 + 6.4, 16 + 6.4, (DGREY, DGREY, RED)[f])
    q = 4.2 + .5 * f
    c.poly((16, 16 - q - 1.2, 16 + q + 1.2, 16, 16, 16 + q + 1.2, 16 - q - 1.2, 16), ring)
    q -= 2
    c.poly((16, 16 - q - 1, 16 + q + 1, 16, 16, 16 + q + 1, 16 - q - 1, 16), core)
    return c.done()


def wall(size, face):
    """top: the wall seen from above; face: its brick front side below"""
    c = C(size, LRED)
    if not face:
        c.rect(0, 0, 32, 32, BROWN)
        for y in range(4):                            # sparse pattern on top
            for x in range(4):
                if (x + y) % 2 == 0:
                    c.rect(x * 8 + 3.2, y * 8 + 3.2, x * 8 + 4.8, y * 8 + 4.8, RED)
        return c.done()
    c.rect(0, 0, 32, 32, BROWN)
    for x in range(0, 4, 2):
        c.rect(x * 8 + 3.2, 3.2, x * 8 + 4.8, 4.8, RED)
    top = 9
    c.rect(0, top - 1.2, 32, top, YELLOW)
    c.rect(0, top, 32, 32, BLACK)
    h = (32 - top) / 3
    for r in range(3):
        y = top + r * h
        off = 0 if r % 2 == 0 else -8
        for i in range(3):
            x = off + i * 16
            c.rect(x + .5, y + .7, x + 15.5, y + h - .4, RED)
            c.rect(x + .5, y + .7, x + 15.5, y + 2, LRED)
            c.rect(x + .5, y + .7, x + 1.7, y + h - .4, LRED)
    c.rect(0, 31, 32, 32, BLACK)
    return c.done()


def star(size, f):
    """sparkle (f = 0 small .. 2 large)"""
    c = C(size)
    r = (4, 8, 13)[f]
    n = (.8, 1.4, 2)[f]
    p = []
    for i in range(8):
        dx, dy = ((0, -1), (.7, -.7), (1, 0), (.7, .7), (0, 1), (-.7, .7), (-1, 0), (-.7, -.7))[i]
        q = r if i % 2 == 0 else n * 1.6
        p += [16 + dx * q, 16 + dy * q]
    c.poly(p, YELLOW)
    p = [16 + (v - 16) * .55 for v in p]
    c.poly(p, WHITE)
    return c.done()


def medal(size, on):
    """five-pointed star for the rating in the panel"""
    import math
    c = C(size)
    for r, col in ((15, BLACK), (12.2, YELLOW if on else DGREY)):
        p = []
        for i in range(10):
            a = math.pi * i / 5 - math.pi / 2
            q = r if i % 2 == 0 else r * .46
            p += [16 + q * math.cos(a), 17 + q * math.sin(a)]
        c.poly(p, col)
    if on:
        c.poly((16, 7.5, 17.6, 13, 13, 17, 12.4, 13.6, 8.6, 13), WHITE)
    return c.done()


SPRITES = [                             # the order defines the numbers SP_*
    ('DOWN0', lambda s: front(s, 0)), ('DOWN1', lambda s: front(s, 1)), ('DOWN2', lambda s: front(s, 2)),
    ('UP0', lambda s: back(s, 0)), ('UP1', lambda s: back(s, 1)), ('UP2', lambda s: back(s, 2)),
    ('SIDE0', lambda s: side(s, 0)), ('SIDE1', lambda s: side(s, 1)), ('SIDE2', lambda s: side(s, 2)),
    ('PDOWN1', lambda s: front(s, 1, True)), ('PDOWN2', lambda s: front(s, 2, True)),
    ('PUP1', lambda s: back(s, 1, True)), ('PUP2', lambda s: back(s, 2, True)),
    ('PSIDE1', lambda s: side(s, 1, True)), ('PSIDE2', lambda s: side(s, 2, True)),
    ('BLINK', lambda s: front(s, 0, blink=True)), ('WIN', lambda s: front(s, 0, win=True)),
    ('CRATE', lambda s: crate(s)), ('CRATEON', lambda s: crate(s, True)),
    ('FLOOR0', lambda s: floor(s, 0)), ('FLOOR1', lambda s: floor(s, 1)),
    ('GOAL0', lambda s: goal(s, 0)), ('GOAL1', lambda s: goal(s, 1)), ('GOAL2', lambda s: goal(s, 2)),
    ('WALLTOP', lambda s: wall(s, False)), ('WALLFACE', lambda s: wall(s, True)),
    ('STAR0', lambda s: star(s, 0)), ('STAR1', lambda s: star(s, 1)), ('STAR2', lambda s: star(s, 2)),
    ('MEDAL0', lambda s: medal(s, False)), ('MEDAL1', lambda s: medal(s, True)),
]


def runs(img):
    out = bytearray()
    for row in img:
        i = 0
        while i < len(row):
            n = 1
            while i + n < len(row) and row[i + n] == row[i] and n < 16:
                n += 1
            out.append(int(row[i]) << 4 | (n - 1))
            i += n
    return bytes(out)


def main():
    root = Path(__file__).resolve().parent.parent
    lines = ['; Generated by tools/make_sprites.py - do not edit.',
             '; Runs: high nibble = colour (13 = transparent), low nibble = length - 1.']
    for i, (name, _) in enumerate(SPRITES):
        lines.append('SP_%s equ %d' % (name, i))
    pics = {}
    for s in SIZES:
        for name, fn in SPRITES:
            pics[s, name] = fn(s)
    for s in SIZES:
        lines.append('sprtab%d:' % s)
        lines += [' dw sp%d_%s' % (s, n) for n, _ in SPRITES]
    total = 0
    for s in SIZES:
        n0 = total
        for name, _ in SPRITES:
            data = runs(pics[s, name]); total += len(data)
            lines.append('sp%d_%s:' % (s, name))
            for i in range(0, len(data), 24):
                lines.append(' db ' + ','.join('0x%02x' % b for b in data[i:i + 24]))
        print('%d px: %d bytes' % (s, total - n0))
    (root / 'app' / 'sprites.inc').write_text('\n'.join(lines) + '\n')
    print('sprites.inc: %d sprites, %d bytes' % (len(SPRITES), total))
    if len(sys.argv) > 1:               # contact sheet
        z = {24: 5, 32: 4, 48: 3}
        cols = 11
        W = cols * 150
        rows = -(-len(SPRITES) // cols)
        sheet = Image.new('RGB', (W, rows * 150 * len(SIZES)), PAL[LGREY])
        for si, s in enumerate(SIZES):
            for i, (name, _) in enumerate(SPRITES):
                a = pics[s, name]
                im = Image.new('RGB', (s, s), PAL[LGREY])
                for y in range(s):
                    for x in range(s):
                        if a[y][x] != T: im.putpixel((x, y), PAL[a[y][x]])
                im = im.resize((s * z[s], s * z[s]), 0)
                sheet.paste(im, (i % cols * 150 + 2, (si * rows + i // cols) * 150 + 2))
        sheet.save(sys.argv[1])


if __name__ == '__main__':
    main()
