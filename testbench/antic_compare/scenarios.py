"""What both Antics are given: memory, register writes at exact cycles, and the light pen.

Times are (line, cycle). Line 0 is the line where VCOUNT wraps, and cycle 0 is the missile DMA. A write happens in the
first cycle from that time on that the reference leaves to the 6502, and in the same cycle for antic.vhdl.
"""
DMACTL, CHACTL, DLISTL, DLISTH, HSCROL, VSCROL = 0xd400, 0xd401, 0xd402, 0xd403, 0xd404, 0xd405
PMBASE, CHBASE, WSYNC, NMIEN, NMIRES = 0xd407, 0xd409, 0xd40a, 0xd40e, 0xd40f
NARROW, NORMAL, WIDE, MISSILES, PLAYERS, PM_ONE_LINE, DLIST = 1, 2, 3, 4, 8, 16, 32

DL, SCREEN, CHARS, PM = 0x3000, 0x4000, 0xe000, 0x8000
HEIGHT = [1, 1, 8, 10, 8, 16, 8, 16, 8, 4, 4, 2, 1, 2, 1, 1]
START = 10  # the line where the display list starts


class Scenario:
    def __init__(self, dlist, dmactl=NORMAL | DLIST, lines=None, writes=(), lp=(), pal=True, reads=0,
                 chactl=2, hscrol=0, vscrol=0, nmien=0):
        # No two screen bytes near each other are equal, so that a wrong address also shows in the picture
        self.mem = [(i * 167 + (i >> 8) * 59 + 13) & 255 for i in range(65536)]
        self.mem[DL:DL + len(dlist)] = dlist
        self.pal, self.reads, self.lp = pal, reads, list(lp)
        self.lines = lines or min(START + 4 + sum(height(d) for d in modes(dlist)), 240)
        setup = [(CHACTL, chactl), (DLISTL, DL & 255), (DLISTH, DL >> 8), (HSCROL, hscrol), (VSCROL, vscrol),
                 (PMBASE, PM >> 8), (CHBASE, CHARS >> 8), (NMIEN, nmien), (NMIRES, 0)]
        self.writes = [((2, 20 + 4 * i), a, d) for i, (a, d) in enumerate(setup)]
        self.writes += [((START - 1, 60), DMACTL, dmactl)] + sorted(writes)


def lms(mode, addr=SCREEN):
    return [mode | 0x40, addr & 255, addr >> 8]


JVB = [0x41, DL & 255, DL >> 8]


def modes(dlist):
    i = 0
    while i < len(dlist):
        d = dlist[i]
        yield d
        i += 3 if d & 15 == 1 or (d & 0x40 and d & 15 > 1) else 1


def height(d):
    return 1 + (d >> 4 & 7) if d & 15 == 0 else HEIGHT[d & 15]


SCENARIOS = {}


def every_mode(flags=0, repeat=2):
    dl = [0x70]
    for m in range(2, 16):
        dl += lms(m | flags, SCREEN + m * 0x100) + [m | flags] * (repeat - 1) + [0x00]
    return dl + JVB


for n, w in ('narrow', NARROW), ('normal', NORMAL), ('wide', WIDE):
    SCENARIOS['modes_' + n] = Scenario(every_mode(), w | DLIST)
SCENARIOS['ntsc'] = Scenario([0x70, *lms(2), 2, *JVB], pal=False, lines=300, nmien=0xc0, reads=1)
SCENARIOS['vblank_pal'] = Scenario([0x70, *lms(2), 2, *JVB], lines=340, nmien=0xc0, reads=1)
for h in range(16):
    SCENARIOS[f'hscrol_{h:02d}'] = Scenario(every_mode(0x10, 1), NORMAL | DLIST, hscrol=h)
SCENARIOS['pmg_two_line'] = Scenario([0x70, *lms(2), *lms(15), *JVB], NORMAL | DLIST | PLAYERS | MISSILES)
SCENARIOS['pmg_one_line'] = Scenario([0x70, *lms(2), *lms(15), *JVB], NORMAL | DLIST | PLAYERS | PM_ONE_LINE)
SCENARIOS['missiles'] = Scenario([0x70, *lms(2), *JVB], NORMAL | DLIST | MISSILES)
SCENARIOS['dli'] = Scenario([0xf0, *lms(0x82), 0x8f, 0x8d, 0x80, 0x81, (DL + 9) & 255, DL >> 8, *JVB], nmien=0x80, reads=2)
SCENARIOS['vscrol'] = Scenario([0x70, *lms(0x22), 0x22, 2, *lms(0x27), 7, 0x2f, 0x2f, 0xf, *JVB], vscrol=3)
SCENARIOS['wsync'] = Scenario([0x70, *lms(2), *lms(15), 15, 15, *JVB],
                              writes=[((START + 9 + i, 5 + 11 * i), WSYNC, 0) for i in range(9)])
SCENARIOS['light_pen'] = Scenario([0x70, 0x70, *JVB], lines=30,
                                  lp=[((14, 40), 0), ((14, 42), 1), ((17, 81), 0), ((19, 30), 1)])
