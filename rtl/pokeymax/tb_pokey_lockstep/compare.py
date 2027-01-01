#!/usr/bin/env python3
"""Random lockstep comparison of pokey.vhdl with the reference model pokey_decap.

usage: compare.py workdir group [seed [episodes]]
Each episode starts from init mode, so a difference in one does not hide those of the next.
For each episode the first difference of each signal is counted, and the first few are shown.
"""
import random, subprocess, sys, collections, os

AUD = ['aud1', 'aud2', 'aud3', 'aud4']

class Stim:
    def __init__(s, seed):
        s.r = random.Random(seed); s.l = []; s.n = 0; s.start = []
        s.sid = 1; s.bclk = 1; s.key = -1; s.mods = 0; s.pot = 0; s.ra = 0xA
    def put(s, n, we, a, d):
        s.l.append(f"{n} {we} {a:X} {d:02X} {s.sid} {s.bclk} {s.key} {s.mods:X} {s.pot:02X}"); s.n += n
    def wr(s, a, d): s.put(1, 1, a, d)
    def run(s, n, regs=None):
        """n cycles, reading the registers in regs in turn"""
        regs = regs or [s.ra]
        if len(regs) == 1:
            if n > 0: s.put(n, 0, regs[0], 0)
        else:
            for i in range(n): s.put(1, 0, regs[i % len(regs)], 0)
    def episode(s, skctl=3, audctl=0, settle=60):
        s.sid = 1; s.bclk = 1; s.key = -1; s.mods = 0
        s.wr(15, 0); s.wr(14, 0)
        for a in range(0, 9): s.wr(a, 0)
        s.run(settle); s.wr(9, 0); s.run(40)
        s.wr(10, 0); s.wr(8, audctl)
        s.start.append(s.n)
        s.wr(15, skctl)

    def warmup(s):
        """power-up state does not count: run the timers, two pot scans and a byte through SEROUT first"""
        s.episode(skctl=0x27, audctl=0x28); s.start.clear()
        for a in (4, 0, 2): s.wr(a, 4)
        s.wr(9, 0); s.wr(13, 0xFF)
        for i in range(2): s.wr(11, 0); s.run(300)

def audio(s, ep):
    R = s.r
    for e in range(ep):
        s.episode()
        s.run(R.randrange(1, 60))
        for w in range(30):
            a = R.randrange(10)
            if a == 8: d = R.choice([0, 1, 0x40, 0x20, 0x60, 0x50, 0x28, 0x78, 0x10, 8, 4, 2, 6, 0x80, 0x66, R.randrange(256)])
            elif a == 9 and R.random() < .5: continue
            elif a % 2: d = R.randrange(16) << 4 | R.randrange(1, 16)
            else: d = R.choice([R.randrange(8), R.randrange(40)])
            s.wr(a, d); s.run(R.choice([1, 2, 3, 5, 20, 80, 200]))
def hpf(s, ep):
    """steady high-pass filtering: the registers are set once, then STIMER"""
    R = s.r
    for e in range(ep):
        s.episode(audctl=R.choice([4, 2, 6, 0x64, 0x66, 0x46, 0x26, 0x56, 0x6E]))
        for a in range(8): s.wr(a, R.choice([0xAF, 0xAF, 0x8F, 0x2F]) if a & 1 else R.randrange(20))
        s.wr(9, 0); s.run(600)
def irq(s, ep):
    R = s.r
    for e in range(ep):
        s.episode(audctl=R.choice([0, 0x40, 0x60, 0x50, 0x28, 0x78]))
        for a in (0, 2, 4, 6): s.wr(a, R.randrange(12))
        s.wr(9, 0)
        for w in range(25):
            a = R.choice([14, 14, 14, 0, 2, 4, 6, 9]); s.wr(a, R.randrange(8) if a != 14 else R.randrange(8)); s.run(R.randrange(1, 60), [14])
def init(s, ep):
    R = s.r
    for e in range(ep):
        s.episode()
        for w in range(8):
            s.wr(8, R.choice([0, 0x80])); s.run(R.randrange(1, 200)); s.wr(1, 0xAF); s.wr(3, 0x8F); s.wr(5, 0xCF); s.wr(7, 0x2F)
            s.wr(15, 0); s.run(R.randrange(0, 40)); s.wr(15, R.choice([1, 2, 3])); s.run(R.randrange(1, 300))
def serout(s, ep, modes=(1, 2, 3, 4, 5, 6, 7), twotone=False):
    R = s.r
    for e in range(ep):
        sk = (R.choice(modes) << 4) | 3 | (8 if twotone else 0)
        s.episode(skctl=sk, audctl=R.choice([0x28, 0x78, 0x60, 0x50]))
        for a in (0, 2, 4, 6): s.wr(a, R.randrange(1, 14) if a in (0, 4) or not twotone else R.randrange(1, 20))
        if s.r.random() < .5: s.wr(6, 0); s.wr(2, 0)
        s.wr(1, 0xA8); s.wr(3, 0xA8); s.wr(9, 0); s.wr(14, 0x18)
        for w in range(6):
            s.run(R.randrange(20, 700), [14, 15])
            x = R.random()
            if x < .6: s.wr(13, R.randrange(256))
            elif x < .7: s.wr(15, sk ^ 0x80); s.run(R.randrange(1, 90), [14, 15]); s.wr(15, sk)
            elif x < .75: s.wr(9, 0)
            elif x < .8: s.wr(15, 0); s.run(R.randrange(1, 30)); s.wr(15, sk)
            else: s.wr(14, R.choice([0, 8, 0x10, 0x18])); s.run(4, [14]); s.wr(14, 0x18)
def twotone(s, ep): serout(s, ep, twotone=True)
def serin(s, ep, modes=(1, 2, 3, 5, 6, 7)):
    R = s.r
    for e in range(ep):
        sk = (R.choice(modes) << 4) | 3
        s.episode(skctl=sk, audctl=0x28)
        f = R.randrange(4, 30); s.wr(4, f); s.wr(6, 0); s.wr(9, 0); s.wr(14, 0x20)
        bit = 2 * (f + 7)
        s.run(R.randrange(30, 200), [13, 14, 15])
        for w in range(4):
            v = R.randrange(256); bits = [0] + [(v >> i) & 1 for i in range(8)] + [1 if R.random() < .85 else 0]
            bt = bit * R.choice([1, 1, 1, .97, 1.03]); acc = 0.
            for b in bits:
                s.sid = b; acc += bt; n = int(acc); acc -= n; s.run(n, [13, 14, 15])
            s.sid = 1; s.run(R.choice([0, 1, 5, bit, 3 * bit]), [13, 14, 15])
            x = R.random()
            if x < .6: s.wr(14, 0); s.wr(14, 0x20)
            if x < .3: s.wr(10, 0)
        s.run(50, [13, 14, 15])
def extclk(s, ep, modes=(0, 1, 4)):
    R = s.r
    for e in range(ep):
        sk = (R.choice(modes) << 4) | 3
        s.episode(skctl=sk, audctl=0x28)
        s.wr(4, R.randrange(4, 12)); s.wr(9, 0); s.wr(14, 0x38); s.wr(10, 0)
        h = R.randrange(3, 14)
        for w in range(120):
            if w % 2 == 0: s.sid = R.choice([0, 1, 1]) if w % 40 else 0
            s.bclk ^= 1; s.run(h + R.choice([0, 0, 1]), [13, 14, 15])
            if R.random() < .08: s.wr(13, R.randrange(256))
            if R.random() < .04: s.wr(14, 0x10); s.wr(14, 0x38)
def keyboard(s, ep):
    """one key press and release per episode, each long enough to be debounced (a scan is 64 * 114 cycles)"""
    R = s.r
    def rest(scans):
        for _ in range(int(scans * 64 * 114) // 28): s.run(10, [14]); s.run(9, [9]); s.run(9, [15])
    for e in range(ep):
        s.episode(skctl=R.choice([2, 3, 3])); s.wr(14, 0xC0); s.run(60)
        s.key = R.randrange(64); s.mods = R.choice([0, 1, 2, 4, 5, 7]); rest(2.3)
        if R.random() < .6: s.wr(14, 0); s.wr(14, 0xC0)
        s.key = R.choice([-1, -1, R.randrange(64)]); s.mods = R.choice([0, 0, 4, 1]); rest(1.3)
def pots(s, ep, fast=False):
    R = s.r
    for e in range(ep):
        s.pot = 0
        s.episode(skctl=7 if fast else 3)
        s.run(300 if fast else 10)
        if not fast: s.wr(15, 7); s.run(300); s.wr(15, 3)
        s.wr(11, 0)
        step = 1 if fast else 114
        regs = [8, 0, 1, 2, 3, 4, 5, 6, 7]
        t = sorted((R.randrange(0, 250), i) for i in range(8)); now = 0
        for x, i in t:
            n = (x - now) * step + (R.randrange(step) if step > 1 else 0); now = x
            if step > 1 and n > 300: s.run(n - 250, [8]); n = 250
            s.run(n, regs); s.pot |= 1 << i
            if R.random() < .08: s.wr(11, 0); now = 0
            if fast and R.random() < .1: s.pot &= R.randrange(256)
        s.run((240 - min(now, 240)) * step + 200, regs if fast else [8]); s.run(20, regs)
def potsfast(s, ep): pots(s, ep, True)

GROUPS = dict(hpf=(hpf, 20), audio=(audio, 10), irq=(irq, 10), init=(init, 6), serout=(serout, 5), twotone=(twotone, 5), serin=(serin, 5),
              extclk=(extclk, 8), keyboard=(keyboard, 1), pots=(pots, 1), potsfast=(potsfast, 10))

def split(line):
    r, c, o = line.rstrip('\n').split(' | '); a = r.split(); b = c.split()
    def f(au, pins, k, d, ref):
        x = {AUD[i]: au[i] for i in range(4)}
        x.update(irq=pins[0], sod=pins[1], oclk=pins[2], bclk=pins[3], scan=k)
        if o[0] == '0': x['r' + o[1]] = d
        return x
    return f(a[0], a[2], a[3], a[4], 1), f(b[0], b[1], b[2], b[3], 0), o, a[1]

def align(T):
    """The core may put out its audio a constant cycle later than the chip, which nobody can hear:
    compare it at whichever delay, 0 or 1, fits best. Differences of a single cycle count as equal."""
    A = [[a[k] for a, b, o, n in T] for k in AUD]; B = [[b[k] for a, b, o, n in T] for k in AUD]
    def bad(lag):
        out = []
        for x, y in zip(A, B):
            d = [p != q for p, q in zip(x, y[lag:] + y[-1:] * lag)]
            out.append([d[i] and (d[i - 1] or d[i + 1]) if 0 < i < len(d) - 1 else False for i in range(len(d))])
        return out
    D, lag = min(((bad(l), l) for l in (0, 1)), key=lambda t: sum(map(sum, t[0])))
    for k, x, y, d in zip(AUD, A, B, D):
        for i, t in enumerate(T): t[1][k] = (y[i + lag] if i + lag < len(y) and y[i + lag] != x[i] else '?') if d[i] else x[i]
    return T, lag

def main():
    w, g = sys.argv[1], sys.argv[2]; seed = int(sys.argv[3]) if len(sys.argv) > 3 else 1
    fn, ep = GROUPS[g]; ep = int(sys.argv[4]) if len(sys.argv) > 4 else ep
    s = Stim(seed); s.warmup(); fn(s, ep); base = f"{w}/{g}.{seed}"
    open(base + '.stim', 'w').write('\n'.join(s.l) + '\n')
    subprocess.run(['ghdl', '--elab-run', '--std=08', '-fsynopsys', '-frelaxed', f'--workdir={w}', 'tb_pokey_lockstep', f'-gstim={base}.stim',
                    f'-gtrace={base}.trace', '--ieee-asserts=disable'], check=True, stdout=subprocess.DEVNULL)
    T, lag = align([split(l) for l in open(base + '.trace')])
    first = collections.defaultdict(list); total = collections.Counter(); run = collections.Counter(); longest = collections.Counter(); cmpd = collections.Counter()
    st = s.start + [len(T)]
    for e in range(len(s.start)):
        seen = set()
        for i in range(st[e], st[e + 1] - (110 if e + 1 < len(s.start) else 0)):
            a, b, o, _ = T[i]
            for k in a:
                if k == 'scan': continue
                cmpd[k] += 1
                if a[k] == b[k]: run[k] = 0
                else:
                    total[k] += 1; run[k] += 1; longest[k] = max(longest[k], run[k])
                    if k not in seen: seen.add(k); first[k].append((e, i, a[k], b[k]))
    print(f"{g} seed {seed}: {len(T)} cycles, {len(s.start)} episodes, core audio {lag} cycle(s) later")
    for k in sorted(first):
        print(f"  {k}: differs in {total[k]} of {cmpd[k]}, at most {longest[k]} in a row, in {len(first[k])} episodes; first (episode, cycle, chip, core): {first[k][:4]}")
    if not first: print("  no difference")
if __name__ == '__main__': main()
