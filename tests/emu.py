"""Runs sokoban.nasm in an 8086 emulator (unicorn) and draws its GEOS calls."""
import re
from unicorn import *
from unicorn.x86_const import *
from PIL import Image, ImageDraw

CS, DS, SS, HEAP = 0x1000, 0x3000, 0x2000, 0x5000
PAL = [(0,0,0),(0,0,170),(0,170,0),(0,170,170),(170,0,0),(170,0,170),(170,85,0),(170,170,170),
       (85,85,85),(85,85,255),(85,255,85),(85,255,255),(255,85,85),(255,85,255),(255,255,85),(255,255,255)]
R = {n: globals()['UC_X86_REG_' + n.upper()] for n in
     ('ax', 'bx', 'cx', 'dx', 'si', 'di', 'bp', 'sp', 'ds', 'es', 'cs', 'ss', 'eflags')}


class Emu:
    def __init__(self, binfile, mapfile, vw=640, vh=470, watch=True):
        self.vw, self.vh = vw, vh
        code = open(binfile, 'rb').read()
        self.sym = {}
        for line in open(mapfile):
            m = re.match(r'\s+([0-9A-F]+)\s+([0-9A-F]+)\s+(\S+)$', line)
            if m: self.sym[m.group(3)] = int(m.group(1), 16)
        mu = self.mu = Uc(UC_ARCH_X86, UC_MODE_16)
        mu.mem_map(0, 0x80000)
        mu.mem_write(0, b'\xcb' * 0x200)         # retf for every kernel ordinal
        mu.mem_write(CS * 16, code)
        self.calls, self.files, self.wild = [], {}, []
        self.img = Image.new('RGB', (vw, vh), 'white'); self.d = ImageDraw.Draw(self.img)
        self.area = self.text = 0; self.font = None
        self.posted = 0; self.slept = 0; self.fh = None
        mu.hook_add(UC_HOOK_CODE, self.kernel, begin=0, end=0x1ff)
        # writes only to: stack, process data, memory block, variables
        lo, hi = CS * 16 + self.sym['level'], CS * 16 + self.sym['berk_end'] if 'berk_end' in self.sym else CS * 16 + self.sym['queue'] + 242
        blk = self.const('BLKSIZE')
        def wr(uc, acc, addr, size, val, ud):
            ok = (SS * 16 <= addr < SS * 16 + 0x10000 or DS * 16 + 0xAE <= addr < DS * 16 + 0xD0
                  or lo <= addr < hi or HEAP * 16 <= addr and addr + size <= HEAP * 16 + blk)
            if not ok: self.wild.append((uc.reg_read(UC_X86_REG_IP), hex(addr)))
        if watch: mu.hook_add(UC_HOOK_MEM_WRITE, wr)
        self.setw_ds(0xAE, 0)

    def const(self, name):
        return {'BLKSIZE': 3*48*48 + 6 + 3*2*48*48 + 4000}[name]

    def g(self, r): return self.mu.reg_read(R[r])
    def s(self, r, v): self.mu.reg_write(R[r], v)
    def cf(self, v): self.s('eflags', self.g('eflags') & ~1 | v)
    def setw_ds(self, off, v): self.mu.mem_write(DS * 16 + off, v.to_bytes(2, 'little'))
    def b(self, n, o=0): return self.mu.mem_read(CS * 16 + self.sym[n] + o, 1)[0]
    def w(self, n): return int.from_bytes(self.mu.mem_read(CS * 16 + self.sym[n], 2), 'little')
    def ww(self, n, v): self.mu.mem_write(CS * 16 + self.sym[n], v.to_bytes(2, 'little'))
    def zstr(self, seg, off):
        return bytes(self.mu.mem_read(seg * 16 + off, 40)).split(b'\0')[0].decode()

    def kernel(self, uc, n, size, ud):
        g = self.g
        self.calls.append(n)
        if n == 0:
            self.s('ax', HEAP); self.s('bx', 0x77); self.cf(0)
        elif n == 169:
            if g('ax') == 0x2063: self.s('bp', 0x55)
            elif g('ax') == 0x0c30: self.posted += 1
        elif n == 184: self.slept += g('ax')
        elif n == 440:
            self.s('ax', 0); self.s('bx', 0); self.s('cx', self.vw - 1); self.s('dx', self.vh - 1)
        elif n == 355: self.area = g('ax') & 255
        elif n == 359: self.text = g('ax') & 255
        elif n == 366: self.font = g('dx')
        elif n == 336:
            assert g('di') == 0x55
            x0, y0, x1, y1 = g('ax'), g('bx'), g('cx'), g('dx')
            if x1 > x0 and y1 > y0: self.d.rectangle([x0, y0, x1 - 1, y1 - 1], fill=PAL[self.area])
        elif n == 330:
            assert g('di') == 0x55
            t = bytes(uc.mem_read(g('ds') * 16 + g('si'), g('cx'))).decode('mac_roman')
            self.d.text((g('ax'), g('bx')), t, fill=PAL[self.text], font_size=self.font)
        elif n == 326:
            assert g('di') == 0x55 and g('dx') == 0
            p = g('ds') * 16 + g('si')
            w, h = (int.from_bytes(uc.mem_read(p + i, 2), 'little') for i in (0, 2))
            assert bytes(uc.mem_read(p + 4, 2)) == b'\0\1' and w % 2 == 0 and w <= 288 and h <= 288
            raw = bytes(uc.mem_read(p + 6, w // 2 * h))
            px = bytearray()
            for v in raw: px += bytes(PAL[v >> 4]) + bytes(PAL[v & 15])
            sx = lambda v: v - 65536 if v > 32767 else v
            self.img.paste(Image.frombytes('RGB', (w, h), bytes(px)), (sx(g('ax')), sx(g('bx'))))
        elif n in (52, 53):
            self.fh = self.zstr(g('ds'), g('dx'))
            if n == 53: self.files[self.fh] = b''
            self.cf(0 if self.fh in self.files else 1); self.s('ax', 5)
        elif n == 58:
            uc.mem_write(g('ds') * 16 + g('dx'), self.files[self.fh][:g('cx')]); self.cf(0)
        elif n == 59:
            self.files[self.fh] = bytes(uc.mem_read(g('ds') * 16 + g('dx'), g('cx'))); self.cf(0)

    def call(self, name, far=True, **regs):
        mu = self.mu
        self.s('cs', CS); self.s('ss', SS); self.s('ds', DS); self.s('es', DS); self.s('sp', 0xFF00)
        mu.mem_write(SS * 16 + 0xFF00, (0xFFF0).to_bytes(2, 'little') + CS.to_bytes(2, 'little'))
        for r, v in regs.items(): self.s(r, v)
        mu.emu_start(CS * 16 + self.sym[name], CS * 16 + 0xFFF0, count=30_000_000)
        assert self.g('ip' if 0 else 'sp') == 0xFF00 + (4 if far else 2), name + ': stack'
        assert not self.wild, self.wild[:5]

    # what GEOS does
    def draw(self): self.call('vis_draw', bp=0x55)
    def tick(self, n=1):
        for _ in range(n): self.call('tick')
    def key(self, cl, ch=0, up=False): self.call('vis_kbd_char', cx=ch << 8 | cl, dx=1 if up else 4)
    def arrow(self, d, up=False): self.key((0x90, 0x91, 0x93, 0x92)[d], 0xff, up)
    def click(self, x, y): self.call('vis_start_select', cx=x, dx=y)
