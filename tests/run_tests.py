"""python3 tests/run_tests.py game.bin game.map outdir
Plays all levels in the emulator and compares every step with the rules; tests
undo, held keys, mouse, unlocking, demonstration, progress file, window sizes."""
import multiprocessing, os, random, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from emu import *
BIN, MAP, OUT = sys.argv[1:4]
os.makedirs(OUT, exist_ok=True)
ST = 18; DELTA = (-ST, ST, -1, 1)
IDLE, STEP, WIPE, WON = range(4)

src = open(os.path.join(HERE, '..', 'app', 'levels.inc')).read()
LV = {}
for part in src.split('\nlv')[1:]:
    n, rest = part.split(':', 1)
    v = [int(x) for l in rest.split('\n') if l.startswith(' db') for x in l[4:].split(',')]
    w, h, par = v[:3]; nc = (w * h + 1) // 2
    cells = [c for b in v[3:3 + nc] for c in (b >> 4, b & 15)][:w * h]
    cnt = v[3 + nc] | v[4 + nc] << 8
    LV[int(n)] = (w, h, par, cells, [(v[5 + nc + i // 4] >> i % 4 * 2) & 3 for i in range(cnt)])


class Model:
    def __init__(self, n):
        w, h, self.par, cells, self.sol = LV[n]
        self.g = [0] * (ST * 13); self.moves = self.pushes = 0; self.hist = []
        for i, c in enumerate(cells):
            p = (i // w + 1) * ST + i % w + 1
            if c & 8: self.p = p
            self.g[p] = c & 7
    def move(self, d):
        q = self.p + DELTA[d]; t = q + DELTA[d]
        if self.g[q] < 2: return False
        push = self.g[q] & 4
        if push and self.g[t] not in (2, 3): return False
        self.hist.append((self.p, list(self.g), self.moves, self.pushes))
        if push: self.g[q] &= 3; self.g[t] |= 4; self.pushes += 1
        self.p = q; self.moves += 1
        return True
    def undo(self): self.p, self.g, self.moves, self.pushes = self.hist.pop()
    def won(self): return all(c != 6 for c in self.g)


def new(vw=640, vh=470, files=None):
    e = Emu(BIN, MAP, vw, vh); e.files = files if files is not None else {}
    e.draw(); return e
def grid(e): return list(e.mu.mem_read(CS * 16 + e.sym['grid'], ST * 13))
def same(e, m, what=''):
    assert grid(e) == m.g and e.w('ppos') == m.p and e.w('moves') == m.moves and e.w('pushes') == m.pushes, what
def settle(e):
    for _ in range(400):
        if e.b('mode') in (IDLE, WON) and e.w('qlen') == 0: return
        e.tick()
    raise AssertionError('does not come to rest')
def load(e, n):
    e.ww('level', n); e.key(ord('r')); settle(e)
def tap(e, d): e.arrow(d); e.arrow(d, True)

def play(n):
    """one level: random steps, all of them back, then the solution"""
    rng = random.Random(n)
    e = Emu(BIN, MAP, watch=n % 6 == 0); e.draw(); e.ww('maxlevel', 60)
    assert e.b('running') == 1 and e.posted == 1
    load(e, n); m = Model(n); same(e, m, n)
    for _ in range(25):
        d = rng.randrange(4); m.move(d); tap(e, d); settle(e); same(e, m, (n, d))
        if m.won(): break
    while m.hist:
        m.undo(); e.key(ord('u')); same(e, m, 'undo')
    e.key(ord('u')); same(e, m, 'undo at the start')
    load(e, n)
    for i, d in enumerate(m.sol):
        assert e.b('mode') == IDLE
        assert m.move(d); tap(e, d); settle(e); same(e, m, (n, i))
    assert m.won() and e.b('mode') == WON and e.b('stars') == 3 and e.b('best', n - 1) == m.par == m.pushes, n
    return len(m.sol), dict(e.files)


t0 = time.time(); rng = random.Random(3)
with multiprocessing.Pool() as pool:
    res = pool.map(play, LV, chunksize=1)
steps = sum(r[0] for r in res); save = res[59][1]
print('60 levels: random steps + undo, %d solution steps, all solved (%.0f s)' % (steps, time.time() - t0))

# progress file is read again
e2 = new(files=dict(save)); assert e2.w('level') == 60 and e2.b('best', 59) == LV[60][2]
# first start: three levels open, a solved one opens three more
e = new(); settle(e); assert e.w('maxlevel') == 3
for _ in range(5): e.key(ord('n')); settle(e)
assert e.w('level') == 3
for d in LV[3][4]: tap(e, d); settle(e)
assert e.w('maxlevel') == 6
e.tick(300); e.img.save(OUT + '/geschafft.png')
e.key(32); settle(e); assert e.w('level') == 4
# solution shown: does not count
e.call('m_solution'); 
for _ in range(3000):
    e.tick()
    if e.b('mode') == WON: break
assert e.b('mode') == WON and e.b('best', 3) == 0 and e.w('maxlevel') == 6
e.key(32); settle(e); assert e.w('level') == 4 and e.b('demo') == 0
e.call('m_solution'); e.tick(60); e.arrow(0); settle(e); assert e.b('demo') == 0 and e.w('moves') == 0
# held key: she walks on until the wall and stops on release
e.ww('maxlevel', 60); load(e, 22); m = Model(22)
best = max(range(4), key=lambda d: next(k for k in range(1, 20) if m.g[m.p + DELTA[d] * k] not in (2, 3)))
free = next(k for k in range(1, 20) if m.g[m.p + DELTA[best] * k] not in (2, 3)) - 1
e.arrow(best); e.tick(100); assert e.w('moves') >= min(free, 3), (free, e.w('moves'))
e.arrow(best, True); settle(e)
# mouse: click on every free cell; she gets there on free cells only
walks = 0
for n in (5, 22, 40, 60):
    load(e, n)
    for _ in range(30):
        g0 = grid(e); free = [i for i, c in enumerate(g0) if c in (2, 3)]
        q = rng.choice(free); x = (q % ST - 1) * e.w('tpx') + e.w('bx0') + 3; y = (q // ST - 1) * e.w('tpx') + e.w('by0') + 3
        p = e.w('ppos'); seen = {p: 0}; todo = [p]
        for c in todo:
            for dl in DELTA:
                if g0[c + dl] in (2, 3) and c + dl not in seen: seen[c + dl] = seen[c] + 1; todo.append(c + dl)
        mv = e.w('moves'); e.click(x, y); settle(e)
        assert grid(e) == g0
        if q in seen: assert e.w('ppos') == q and e.w('moves') - mv == seen[q]; walks += 1
        else: assert e.w('ppos') == p
    for x, y in ((0, 0), (639, 469), (450, 5), (460, 300)): e.click(x, y); settle(e)
# clicking wildly while things move never breaks the rules
load(e, 40); crates = sum(c >> 2 & 1 for c in grid(e))
for _ in range(1500):
    r = rng.random()
    if r < .3: e.click(rng.randrange(450), rng.randrange(470))
    elif r < .6: e.arrow(rng.randrange(4), rng.random() < .5)
    elif r < .7: e.key(ord('u'))
    else: e.tick(rng.randrange(1, 5))
    if e.b('mode') == IDLE: assert sum(c >> 2 & 1 for c in grid(e)) == crates
print('mouse (%d walks), held keys, demonstration, unlocking, progress file: ok' % walks)
# undo memory full: the older half is dropped, the newer steps still go back
load(e, 1); m = Model(1); e.ww('usp', 3990)
d = next(d for d in range(4) if m.g[m.p + DELTA[d]] in (2, 3))
for i in range(20):
    k = d ^ (i & 1); m.move(k); tap(e, k); settle(e); same(e, m)
assert e.w('usp') == 2010
while m.hist: m.undo(); e.key(ord('u')); same(e, m)
# window closed: the loop ends
e.setw_ds(0xAE, 0); k = e.posted; e.tick(); assert e.posted == k and e.b('running') == 0
# window sizes and pictures
for vw, vh in ((200, 120), (400, 260), (620, 330), (640, 470), (800, 560), (1024, 700), (1900, 1000), (3000, 2000)):
    e = new(vw, vh, dict(save))
    for n in (1, 16, 35, 60): load(e, n); assert e.w('tpx') in (24, 32, 48, 64, 96)
    if (vw, vh) in ((640, 470), (1024, 700), (1900, 1000), (620, 330)): e.img.save(OUT + '/size_%d.png' % vw)
e = new(files=dict(save))
for n in (8, 24, 41, 58):
    load(e, n); k = 0
    for d in LV[n][4][:len(LV[n][4]) // 2]: tap(e, d); settle(e)
    e.img.save(OUT + '/level%02d.png' % n)
e = new(files={})
for i in range(7): e.tick()
e.img.save(OUT + '/wipe.png')
print('window sizes ok; pictures in', OUT)
