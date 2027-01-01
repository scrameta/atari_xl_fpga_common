#!/usr/bin/env python3
"""The cases of Mark's hardware test harness (pokey_init.c, pokey_reprogram.c, pokey_serial.c, pokey_fixed.c).

usage: harness.py workdir [group]     workdir: as made by run.sh
The harness runs each program on a real POKEY and on the core, and compares every read of IRQST or RANDOM.
Here the two are the reference model and the core. In the group extra the
cases are new. Captures are cut short once IRQST can no longer change.
"""
import subprocess, sys
from compare import Stim, split

class H(Stim):
    tests = None
    def case(s, name):
        s.tests = (s.tests or []) + [name]
        s.episode(); s.run(20); s.wr(12, len(s.tests) & 255)      # a write to the unused address 12 marks the case
    def until0(s, mask): s.put(20000, 2, 14, mask)
    def arm(s, m=1): s.wr(14, 0); s.wr(14, m)
    def cap(s, n, a=14): s.run(n + 1, [a])
    def pause(s, n): s.run(n + 1, [0])

def init(s):
    for name, ctl, n in (('179', 0x60, 60), ('64', 0, 330), ('15', 1, 1100)):
        for p in range(8):
            s.case(f'inittimers{name}/{p}'); s.wr(8, ctl)
            for a in (0, 2, 4, 6): s.wr(a, p)
            s.arm(); s.until0(1); s.arm(); s.until0(1)
            s.wr(15, 0); s.pause(128); s.wr(15, 3); s.arm(); s.cap(n)
def timers(s):
    for p in range(16, 129, 16):
        s.case(f'initrandom/{p}')
        for _ in (0, 1): s.wr(15, 0); s.pause(p); s.wr(15, 3); s.cap(512, 10)
    for name, ctl, ps, n in (('179', 0x40, [*range(8), *range(8, 129, 16)], 150), ('64', 0, range(8), 300), ('15', 1, range(8), 1100)):
        for p in ps:
            s.case(f'timerirq{name}/{p}'); s.wr(8, ctl); s.arm(); s.wr(0, p); s.until0(1); s.arm(); s.cap(n)
def reprogram(s):
    def start(ctl): s.wr(8, ctl); s.arm(); s.until0(1); s.arm(); s.wr(0, 20); s.until0(1); s.arm()
    for name, v in (('increase', 27), ('decrease', 7)):
        for p in range(-5, 6):
            s.case(f'{name}timer/{p}'); start(0x40); s.pause(20 + p); s.wr(0, v); s.until0(1); s.arm(); s.cap(60)
    for p in range(-8, 9): s.case(f'stimer/{p}'); start(0x40); s.pause(20 + p); s.wr(9, 0); s.cap(60)
    for p in range(-8, 9): s.case(f'rate/{p}'); start(0); s.pause(20 + p); s.wr(8, 0x40); s.cap(650)
def serial(s):
    for mode in (0x63, 0x73):
        for m, name in ((8, 'done'), (16, 'reload')):
            for p in range(-5, 6):
                s.case(f'serout{name}irq{mode:02X}/{p}'); s.wr(8, 0x50); s.arm(); s.until0(1); s.arm(); s.wr(0, 5); s.wr(2, 0)
                s.wr(10, 0); s.wr(15, mode); s.until0(1); s.arm(m); s.pause(5 + p); s.wr(13, 0x55); s.cap(450 if m == 8 else 80)
def twotone(s):
    for m in (1, 2, 3):
        s.case(f'twotone irqen {m}'); s.wr(15, 0x8B); s.wr(0, 255); s.wr(2, 255); s.wr(1, 0xAF); s.pause(7); s.wr(9, 0); s.pause(10)
        s.wr(8, 0x40); s.wr(0, 0x88); s.wr(2, 0xE); s.pause(8); s.wr(9, 0); s.pause(10); s.arm(3); s.pause(0x680); s.arm(m); s.cap(0x300)

def extra(s):
    """not in the harness: cases that it could run as it is, and where the model and pokey.vhdl differ"""
    for name, ctl, n in (('64', 0, 60), ('15', 1, 250)):
        for p in range(-1, 6):
            s.case(f'short init {name} kHz, {p + 2} cycles'); s.wr(8, ctl)
            for a in (0, 2, 4, 6): s.wr(a, 0)
            s.arm(); s.until0(1); s.arm(); s.until0(1)
            s.wr(15, 0)
            if p >= 0: s.pause(p)
            s.wr(15, 3); s.arm(); s.cap(n)
    for p in range(0, 48, 6):
        s.case(f'timer 4 clock, BCLK output, restarted after {p}'); s.wr(8, 0x28); s.wr(4, 15); s.wr(6, 0); s.wr(9, 0); s.wr(15, 0x23)
        s.pause(200 + p); s.wr(15, 3); s.pause(20); s.wr(15, 0x23); s.arm(16); s.wr(13, 0x55); s.cap(120)

GROUPS = dict(init=init, timers=timers, reprogram=reprogram, serial=serial, twotone=twotone, extra=extra)
if __name__ == '__main__':
    w, g = sys.argv[1], sys.argv[2]; s = H(1); GROUPS[g](s); base = f'{w}/harness_{g}'
    open(base + '.stim', 'w').write('\n'.join(s.l) + '\n')
    subprocess.run(['ghdl', '--elab-run', '--std=08', '-fsynopsys', '-frelaxed', f'--workdir={w}', 'tb_pokey_lockstep', f'-gstim={base}.stim',
                    f'-gtrace={base}.trace', '--ieee-asserts=disable'], check=True, stdout=subprocess.DEVNULL)
    n = -1; bad = {}; reads = 0
    for i, l in enumerate(open(base + '.trace')):
        a, b, o, _ = split(l)
        if o[:2] == '1C': n += 1; start = i
        k = 'r' + o[1]
        if n >= 0 and k in ('rE', 'rA') and k in a:
            reads += 1
            if a[k] != b[k]: bad.setdefault(s.tests[n], []).append((i - start, a[k], b[k]))
    assert n + 1 == len(s.tests), (n + 1, len(s.tests))
    print(f'harness {g}: {len(s.tests)} cases, {reads} reads of IRQST or RANDOM compared, {len(bad)} cases differ')
    for t, d in bad.items(): print(f'  {t}: {len(d)} reads, first (cycle, chip, core) {d[:3]}')
