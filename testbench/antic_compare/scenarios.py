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
        self.blocks = []  # (first line, last line, label): the report gives the differences of each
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

# A register that changes at every place in the line: each line writes one cycle later than the line before, and a value
# that changes each time. The mode lines in between are of the named mode
def sweep(reg, values, mode, dmactl=NORMAL | DLIST, step=1, **kw):
    lines = range(START + 10, 236)
    dl = [0x70] + lms(mode)
    while sum(height(d) for d in modes(dl)) < 240 - START:
        dl += [mode]
    return Scenario(dl, dmactl, lines=238, writes=[((l, (i * step) % 114), reg, values[i % len(values)]) for i, l in enumerate(lines)], **kw)


for m in 2, 4, 6, 8, 10, 15:
    SCENARIOS[f'mid_dmactl_width_mode{m}'] = sweep(DMACTL, [0x21, 0x23, 0x22], m)
    SCENARIOS[f'mid_dmactl_off_mode{m}'] = sweep(DMACTL, [0x20, 0x22], m)
    SCENARIOS[f'mid_hscrol_mode{m}'] = sweep(HSCROL, [3, 8, 13, 0, 6], m | 0x10)
for m in 2, 3, 5, 6:
    SCENARIOS[f'mid_chactl_mode{m}'] = sweep(CHACTL, [0, 1, 2, 3, 4, 7], m)
    SCENARIOS[f'mid_chbase_mode{m}'] = sweep(CHBASE, [0xe0, 0x56, 0x40], m)
SCENARIOS['mid_dlist_off'] = sweep(DMACTL, [0x02, 0x22], 13)
SCENARIOS['mid_pmg'] = sweep(DMACTL, [0x3e, 0x22, 0x2e, 0x26, 0x3a], 13)
SCENARIOS['mid_pmbase'] = sweep(PMBASE, [0x80, 0x54, 0x28], 13, 0x3e)
SCENARIOS['mid_dlistl'] = sweep(DLISTL, [0x08, 0x10, 0x20], 13)
SCENARIOS['mid_wsync'] = sweep(WSYNC, [0], 2)
SCENARIOS['mid_nmires'] = sweep(NMIRES, [0], 0x8e, nmien=0x80, reads=2)
SCENARIOS['mid_nmien'] = sweep(NMIEN, [0x80, 0], 0x8e, nmien=0x80, reads=2)
SCENARIOS['mid_vscrol'] = Scenario(([*lms(0x22), 2, 0x27, 7, 0x2d, 13]) * 5 + JVB, lines=238,
                                   writes=[((l, (i * 5) % 114), VSCROL, [3, 9, 1, 14, 6][i % 5]) for i, l in enumerate(range(START + 2, 236))])
SCENARIOS['vscrol_dli'] = Scenario(([0xa2, 0x82, 0xad, 0x8d]) * 8 + JVB, lines=230, nmien=0x80,
                                   writes=[((l, 100 + i % 14), VSCROL, [3, 9, 1, 14, 6][i % 5]) for i, l in enumerate(range(START + 2, 228))])
# The cycles in which a write can still decide if the line is the last one, and if its DLI comes
SCENARIOS['vscrol_late'] = Scenario([0xa2, 0x82] * 14 + JVB, lines=236, nmien=0x80, vscrol=3,
                                    writes=[((l, i % 12), VSCROL, [3, 4, 5, 6, 7, 2][i % 6]) for i, l in enumerate(range(START + 2, 234))])
SCENARIOS['ten_lines_of_mode3'] = Scenario([0x70, *lms(0x23), 3, 0x23, 3, *JVB], vscrol=12)
# A region that ends at VSCROL 15: rows 8 to 15 of modes that have fewer
for m in range(2, 8):
    SCENARIOS[f'vscrol_rows_mode{m}'] = Scenario([0x70, *lms(0x20 | m), m, 0x70, *JVB], vscrol=15, lines=80)


# One write in one mode line, at each cycle from first to last. Blank lines and a new display list address come after
# each, so that an error doesn't go on into the next one
def probe(name, mode, reg, before, after, first=0, last=113, dmactl=NORMAL | DLIST, row=0, **kw):
    size = height(mode) + 2
    per_frame = (236 - START) // size
    cycles = list(range(first, last + 1))
    for part in range(0, len(cycles), per_frame):
        dl, writes, blocks, line = [], [((START - 2, 60), reg, before)], [], START
        for i, c in enumerate(cycles[part:part + per_frame]):
            dl += [0x00, *lms(mode, SCREEN + i * 0x40), 0x00]
            end = line + size - 1
            writes += [((line + 1 + row, c), reg, after), ((end, 30), reg, before),
                       ((end, 50), DLISTL, DL + len(dl) & 255), ((end, 60), DLISTH, DL + len(dl) >> 8)]
            blocks.append((line, end, f'write at cycle {c}'))
            line += size
        s = Scenario(dl + JVB, dmactl, lines=line + 2, writes=writes, **kw)
        s.blocks = blocks
        SCENARIOS[f'probe_{name}_{cycles[part]:03d}'] = s


probe('f_to_narrow', 15, DMACTL, 0x22, 0x21)
probe('f_to_wide', 15, DMACTL, 0x22, 0x23)
probe('f_to_off', 15, DMACTL, 0x22, 0x20)
probe('f_from_off', 15, DMACTL, 0x20, 0x22)
probe('f_no_dlist', 15, DMACTL, 0x22, 0x02)
probe('f_hscrol_up', 0x1f, HSCROL, 2, 9)
probe('f_hscrol_down', 0x1f, HSCROL, 9, 2)
probe('2_to_off', 2, DMACTL, 0x22, 0x20, 8, 30)
probe('2_no_dlist', 2, DMACTL, 0x22, 0x02, 0, 22)
probe('2_hscrol_up', 0x12, HSCROL, 2, 9, 8, 30)
probe('2_hscrol_down', 0x12, HSCROL, 9, 2, 8, 30)
probe('2_chbase', 2, CHBASE, 0xe0, 0x54, 15, 37)
probe('2_chactl', 2, CHACTL, 2, 5, 15, 37)
probe('a_to_wide', 10, DMACTL, 0x22, 0x23, 4, 40)
probe('a_hscrol', 0x1a, HSCROL, 2, 9, 4, 40)


# The line where a scrolled region ends, which VSCROL decides, and its DLI. The write makes the line it is in the last one
def probe_vscrol(name, cycles, before=7, after=3):
    dl, writes, blocks, line = [], [((START - 2, 60), VSCROL, before)], [], START
    for c in cycles:
        dl += [0x00, *lms(0x22), 0x82, 0, 0, 0, 0, 0, 0, 0, 0]
        end = line + 12
        writes += [((line + 2 + after, c), VSCROL, after), ((end, 30), VSCROL, before),
                   ((end, 50), DLISTL, DL + len(dl) & 255), ((end, 60), DLISTH, DL + len(dl) >> 8)]
        blocks.append((line, end, f'write at cycle {c}'))
        line += 13
    s = Scenario(dl + JVB, lines=line + 2, writes=writes, nmien=0x80)
    s.blocks = blocks
    SCENARIOS[f'probe_vscrol_{name}'] = s


probe_vscrol('dli', range(0, 14))
probe_vscrol('end', range(100, 114))
# The first line of a scrolled region takes its row from VSCROL
probe('vscrol_start', 0x2d, VSCROL, 1, 0, 0, 14)
probe('6_to_off', 6, DMACTL, 0x22, 0x20, 15, 37)
probe('pf_only', 2, DMACTL, 0x22, 0x02, 40, 42)
SCENARIOS['light_pen_lines'] = Scenario([0x70, 0x70, *JVB], lines=30, lp=[
    x for i in range(8) for x in (((14 + i, 7 + 15 * i), 0), ((14 + i, 8 + 15 * i), 1))])

# Width 0 with the display list on, and the player DMA: Turmoil and Spider City need the playfield to stay off
SCENARIOS['width_0'] = Scenario([0x70, *lms(2), 0x15, 0xe, 0x1a, 6, 0xf, *JVB], DLIST | PLAYERS | MISSILES, lines=100)
SCENARIOS['width_0_bands'] = Scenario([0x70] + [x for i in range(6) for x in (*lms(2), 0x17, 0xe, 0x1a, 0xf)] + JVB, hscrol=5,
                                      writes=[((l, 60), DMACTL, 0x2c if l // 12 % 2 else 0x2e) for l in range(20, 220, 12)])
# Turmoil's picture. It writes width 0 in the middle of a scrolled line (in cycle 77), and then nothing stops the DMA clock. 159 lines later
# the playfield comes back. Its DMA runs on into the next line, and has the cycles of the two address bytes there
for c in 77, 60, 90, 100:
    SCENARIOS[f'width_0_turmoil_{c}'] = Scenario([*lms(0x1c, 0x10)] * 43, 0, lines=225, writes=[
        ((34, 0), DLISTL, 0), ((34, 42), HSCROL, 4), ((34, 42), DMACTL, 0x22), ((42, c), DMACTL, 0),
        ((201, 4), DLISTL, 0), ((201, 16), DMACTL, 0x22), ((216, 77), DMACTL, 0)])
# The display list is turned off in a mode line, and the mode stays through the vertical blank into the next picture
for n, m, off in ('2', 2, 0x02), ('e', 14, 0x01), ('0', 0x8f, 0x00), ('jvb', 0x41, 0x02):
    SCENARIOS[f'dlist_off_mode_{n}'] = Scenario([0x70, 0x70, *lms(2), *([m] * 20 if m != 0x41 else JVB)], lines=340, nmien=0xc0,
                                                writes=[((45, 60), DMACTL, off), ((370, 60), DMACTL, 0x22)], reads=2)
SCENARIOS['jvb_dli'] = Scenario([0x70, *lms(2), 0xc1, DL & 255, DL >> 8], lines=345, nmien=0xc0, reads=2)
# Hires lines on into the vertical sync, where DMACTL decides on AN2. Interlace on a VBXE or a TV uses this
SCENARIOS['vsync_hires'] = Scenario(lms(2) + [2] * 40 + JVB, lines=330, writes=[
    ((l, l * 7 % 114), DMACTL, [0x20, 0x22, 0x21, 0x23][l % 4]) for l in range(245, 312)])
SCENARIOS['vsync_hires_ntsc'] = Scenario(lms(2) + [2] * 40 + JVB, lines=280, pal=False, writes=[
    ((l, l * 7 % 114), DMACTL, [0x20, 0x22, 0x21, 0x23][l % 4]) for l in range(245, 262)])
# The same with an interlaced field: the playfield is on until the middle of line 251, so that the sync begins there
SCENARIOS['interlace_ntsc'] = Scenario(lms(2) + [2] * 40 + JVB, lines=280, pal=False, writes=[
    ((251, 52), DMACTL, 0x20)])
