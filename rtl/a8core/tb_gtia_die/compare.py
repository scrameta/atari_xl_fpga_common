#!/usr/bin/env python3
# Makes random scenarios, runs tb_gtia_die on them and counts where the core and the die differ.
# usage: compare.py <folder with the tb_gtia_die library> [scenario] [-v] [-early=n] [-delay=ns]
# -early: the die gets AN n colour clocks earlier than the core, and its picture is compared n colour clocks later.
#         1 is the default, see README.md
import multiprocessing, os, random, subprocess, sys

work = sys.argv[1]
only = [a for a in sys.argv[2:] if not a.startswith('-')]
verbose = '-v' in sys.argv
early = ([int(a[7:]) for a in sys.argv if a.startswith('-early=')] or [1])[0]
delay = sum(int(a[7:]) for a in sys.argv if a.startswith('-delay=')) or 40
here = os.path.dirname(os.path.abspath(__file__))
OPTS = ['--std=08', '-fsynopsys', '-frelaxed', f'--workdir={work}']
LINES = 24
HPOS, SIZE, SIZEM, GRAF, COL, PRIOR, VDELAY, GRACTL, HITCLR = 0, 8, 12, 13, 18, 27, 28, 29, 30

class Scenario:
    def __init__(self, seed):
        self.r = random.Random(seed)
        self.w, self.d, self.rd, self.mode, self.pix = {}, {}, {}, {}, []
    def write(self, line, cycle, reg, value): self.w[(line, cycle)] = (reg, value)
    def regs(self, line, priors, hires=False):
        """a new random setting of all registers, written in the blank at the start of the line"""
        r, c = self.r, 1
        for i in range(8): self.write(line, c+i, HPOS+i, r.randrange(40, 216))
        # written in the previous line's end: everything that doesn't fit before the picture
        late = [(SIZE+i, r.choice([0, 1, 3])) for i in range(4)] + [(SIZEM, r.choice([0, 0x55, 0xff, 0x1b & 0x55]))]
        late += [(GRAF+i, r.randrange(256)) for i in range(5)] + [(COL+i, r.randrange(256) & 0xfe) for i in range(9)]
        late += [(PRIOR, r.choice(priors))]
        return late
    def block(self, line, priors, mode=0, n=4):
        """line n-1 sets things up, unseen. Lines after it are the picture"""
        late = self.regs(line, priors)
        for i, (reg, v) in enumerate(late): self.write(line, 20+i, reg, v)
        for l in range(line, line+n):
            self.mode[l] = mode
            x = 48
            while x < 208:
                run = self.r.choice([1, 1, 2, 3, 8])
                v = self.r.choice([0, 4, 5, 6, 7]) if mode == 0 else self.r.choice([4, 5, 6, 7])
                for k in range(run):
                    if x < 208: self.pix.append((l, x, v)); x += 1
    def text(self):
        t = [f'L {l} {m}' for l, m in self.mode.items()] + [f'P {l} {x} {v}' for l, x, v in self.pix]
        t += [f'W {l} {c} {r} {v}' for (l, c), (r, v) in self.w.items()]
        t += [f'D {l} {c} {v}' for (l, c), v in self.d.items()]
        t += [f'R {l} {c} {r}' for (l, c), r in self.rd.items()]
        return '\n'.join(t) + '\n'

GOOD = [0, 1, 2, 4, 8]
def still(s, priors, mode=0):
    for l in range(0, LINES, 4): s.block(l, priors, mode)
def midline(regs, values=None, priors=GOOD, mode=0, every=(2, 12)):
    def f(s):
        still(s, priors, mode)
        for l in range(LINES):
            if l % 4 == 0: continue
            c = 18
            while c < 100:
                c += s.r.randrange(*every)
                reg = s.r.choice(regs)
                s.write(l, c, reg, s.r.choice(values) if values else s.r.randrange(256) & 0xfe)
    return f
def collisions(mode, prior, clear_mid):
    def f(s):
        still(s, prior, mode)
        for l in range(1, LINES):
            if l % 4 == 0: continue
            s.write(l, 2, HITCLR, 0)
            if clear_mid: s.write(l, s.r.randrange(30, 90), HITCLR, 0)
            if l % 4 != 3:
                for i in range(1, 9): s.rd[(l, 104+i)] = s.r.randrange(16)
    return f
def dma(vdelay, pmdma, start=0):
    def f(s):
        still(s, GOOD)
        for l in range(1, LINES):
            if l % 4 == 0: continue
            for (k, c) in enumerate([1, 2, 3, 4, 5, 6, 7, 8]): s.w.pop((l, c), None)
            s.write(l, 40, GRACTL, 3); s.write(l, 108, VDELAY, s.r.randrange(256) if vdelay else 0)
            cycles = [0, 2, 3, 4, 5] if pmdma else []
            if start: cycles = [start]
            for c in cycles: s.d[(l, c)] = s.r.randrange(256)
    return f
def vsync(s):
    still(s, GOOD)
    for l in range(8, 14): s.mode[l] = 3 if 10 <= l < 13 else 2

ALL6 = [p | m for p in GOOD for m in (0, 0x10, 0x20, 0x30)]
SCENARIOS = {
  'still picture':                    lambda s: still(s, ALL6),
  'still, mixed priority bits':       lambda s: still(s, range(64)),
  'still, hires':                     lambda s: still(s, range(64), 1),
  'still, mode 9':                    lambda s: still(s, range(0x40, 0x80)),
  'still, mode 10':                   lambda s: still(s, range(0x80, 0xc0)),
  'still, mode 11':                   lambda s: still(s, range(0xc0, 0x100)),
  'still, mode 9 on hires':           lambda s: still(s, range(0x40, 0x80), 1),
  'still, mode 10 on hires':          lambda s: still(s, range(0x80, 0xc0), 1),
  'still, mode 11 on hires':          lambda s: still(s, range(0xc0, 0x100), 1),
  'midline colours':                  midline(range(18, 27)),
  'midline colours, hires':           midline(range(18, 27), mode=1),
  'midline PRIOR 0-3':                midline([PRIOR], range(16)),
  'midline PRIOR 4':                  midline([PRIOR], [1, 0x11]),
  'midline PRIOR 5':                  midline([PRIOR], [1, 0x21]),
  'midline mode 0/9':                 midline([PRIOR], [1, 0x41]),
  'midline mode 0/10':                midline([PRIOR], [1, 0x81]),
  'midline mode 0/11':                midline([PRIOR], [1, 0xc1]),
  'midline mode 9/10/11':             midline([PRIOR], [0x41, 0x81, 0xc1], priors=[0x41]),
  'midline mode 0/9, hires':          midline([PRIOR], [1, 0x41], mode=1),
  'midline mode 0/10, hires':         midline([PRIOR], [1, 0x81], mode=1),
  'midline mode 0/11, hires':         midline([PRIOR], [1, 0xc1], mode=1),
  'midline HPOS':                     midline(range(0, 8), range(40, 216)),
  'midline HPOS near the beam':       None,
  'midline SIZE':                     midline(range(8, 12), [0, 1, 2, 3]),
  'midline SIZEM':                    midline([12]),
  'midline GRAF':                     midline(range(13, 18)),
  'collisions':                       collisions(0, ALL6, False),
  'collisions, hires':                collisions(1, ALL6, False),
  'collisions, mode 10':              collisions(0, range(0x80, 0xc0), False),
  'collisions, mode 9':               collisions(0, range(0x40, 0x80), False),
  'collisions, HITCLR in the picture': collisions(0, ALL6, True),
  'PM DMA':                           dma(False, True),
  'PM DMA, VDELAY':                   dma(True, True),
  'GRACTL on, DMA off, fetch at 1':   dma(False, False, 1),
  'GRACTL on, DMA off, fetch at 7':   dma(False, False, 7),
  'GRACTL on, DMA off, fetch at 8':   dma(False, False, 8),
  'GRACTL on, DMA off, fetch at 9':   dma(False, False, 9),
  'GRACTL on, DMA off, fetch at 10':  dma(False, False, 10),
  'vertical sync':                    vsync,
}
def near(s):
    still(s, GOOD)
    for l in range(LINES):
        if l % 4 == 0: continue
        c = 18
        while c < 100:
            c += s.r.randrange(2, 8)
            s.write(l, c, s.r.randrange(8), max(0, 2*c + s.r.randrange(-6, 14)))
SCENARIOS['midline HPOS near the beam'] = near

def simulate(text, lines=LINES):
    i, o = f'{work}/in{os.getpid()}.txt', f'{work}/out{os.getpid()}.txt'
    open(i, 'w').write(text)
    subprocess.run(['ghdl', '-r', *OPTS, 'tb_gtia_die', f'-ginput={i}', f'-goutput={o}', f'-glines={lines}', f'-gan_early={early}', f'-gwrite_delay={delay}',
                    '--ieee-asserts=disable'], check=True, stderr=subprocess.DEVNULL, cwd=work)
    result = [l.split() for l in open(o)]
    os.remove(i); os.remove(o)
    return result

def run(name, seed):
    s = Scenario(seed)
    SCENARIOS[name](s)
    return s, simulate(s.text())

def scope():
    """The picture of colour-timing.xex (doc/gtia-prior-timing), which was measured on a 600XL: 3, 6, 10 and 5 clocks"""
    w = [(0, i+1, r, v) for i, (r, v) in enumerate([(0x12, 2), (0x13, 8), (0, 100), (1, 100), (8, 1), (9, 1), (13, 255), (14, 255)])]
    for l in (1, 2, 3):
        w += [(l, 1, 0x1a, 8), (l, 2, PRIOR, 0x21), (l, 48, 0x1a, 0), (l, 52, PRIOR, 1), (l, 55, 0x1a, 8), (l, 60, PRIOR, 0xc1)]
    out = simulate(''.join(f'W {l} {c} {r} {v}\n' for l, c, r, v in w), 4)
    text = []
    for name, column in (('core', 2), ('die', 3)):
        edges, last = [], None
        for l in out:
            t = int(l[1]) - 3*456
            lum3 = int(l[column]) >> 3 & 1
            if 120 <= t < 400 and lum3 != last: edges.append(t/2); last = lum3
        text.append(name + ' ' + ' '.join(f'{b-a:g}' for a, b in zip(edges[1:], edges[2:])))
    return 'LUM3 in colour-timing.xex, clocks:   600XL 3 6 10 5   ' + '   '.join(text)

def report(name, seeds=range(3)):
    n = bad = sync = reads = badreads = 0
    shown = []
    for seed in seeds:
        s, out = run(name, seed)
        die = {int(l[1])+2*early: l[3] for l in out if l[0] == 'S'}
        for l in out:
            if l[0] == 'R':
                reads += 1
                if l[3] != l[4]:
                    badreads += 1
                    shown.append(f'seed {seed} line {int(l[1])//114} cycle {int(l[1])%114}: read {int(l[2]):02x} core {int(l[3]):02x} die {int(l[4]):02x}')
                continue
            t = int(l[1]); line, x = t//456, (t % 456)/2
            if line % 4 == 0 or t not in die: continue # the registers are set in the first line of four
            l[3] = die[t]
            n += 1
            if l[2] != l[3]:
                bad += 1
                wr = [(c*2+2, r, v) for (ll, c), (r, v) in s.w.items() if ll == line and 0 <= x-(c*2+2) < 14]
                shown.append(f'seed {seed} line {line} x {x}: core {int(l[2]):02x} die {int(l[3]):02x}  writes before: '
                             + ', '.join(f'{r:02x}={v:02x}@{c}' for c, r, v in wr))
    text = [f'{name:36} picture {bad:5} of {n}   reads {badreads} of {reads}']
    if verbose: text += ['    '+x for x in shown[:40]]
    return '\n'.join(text)

if __name__ == '__main__':
    if not only: print(scope())
    with multiprocessing.Pool() as pool:
        for text in pool.imap(report, [n for n in SCENARIOS if not only or n in only]):
            print(text, flush=True)
