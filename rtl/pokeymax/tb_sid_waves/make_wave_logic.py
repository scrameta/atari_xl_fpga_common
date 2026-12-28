#!/usr/bin/env python3
"""Makes ../SID/wave_logic.vhdl, the SID's combined waves as logic, from captured_waves.txt.

usage: make_wave_logic.py          (needs numpy)
       make_wave_logic.py --import <sidsimplify.out>   remake captured_waves.txt from the flash table

In a combined wave the generators pull against each other on one bus. In the captures (kevtris) this
follows two rules:
 - pulling one more source bit high never makes an output bit go low
 - pulse+triangle depends on the source only as the triangle, so it is the same rising and falling
So each output bit is an and/or of source bits, with no inversion. As a table lookup, bit by bit:
   node = low or (source bit and high)
where low and high are the nodes for that source bit being 0 and 1. Nodes are shared between the
output bits of a wave, and each wave looks at the source bits in the order that takes the fewest.

The few points in the captures that break a rule (single read, so noise) are moved to follow it.
"""
import os
import re
import sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
TABLE = os.path.join(HERE, 'captured_waves.txt')
OUT = os.path.join(HERE, '..', 'SID', 'wave_logic.vhdl')
NAMES = [chip + '_' + wave for chip in ('m8580', 'm6581') for wave in ('st', 'pt', 'ps', 'pst')]  # order in the flash
PHASE = np.arange(4096)


def import_flash(path):
    """keep where the value changes: table, oscillator, value"""
    data = [int(v, 16) for v in re.findall(r'0x([0-9a-f]+)', open(path).read())]
    assert len(data) == 8 * 4096 and all(v % 16 == 0 for v in data)
    with open(TABLE, 'w') as f:
        for i in range(8):
            last = None
            for osc in range(4096):
                v = data[i * 4096 + osc] // 16
                if v != last:
                    f.write('%d %d %d\n' % (i, osc, v))
                last = v


def read_table():
    tables = np.zeros((8, 4096), int)
    for line in open(TABLE):
        i, osc, v = map(int, line.split())
        tables[i, osc:] = v
    return tables


def follow_rule(f):
    """nearest of: raise what is above a high point, lower what is below a low one"""
    up, down = f.copy(), f.copy()
    for k in range(12):
        zero = np.where((PHASE >> k & 1) == 0)[0]
        up[zero | 1 << k] |= up[zero]
        down[zero] &= down[zero | 1 << k]
    return up if (up != f).sum() < (down != f).sum() else down


def permute(f, order):
    index = np.zeros(4096, int)
    for pos, k in enumerate(order):
        index |= (PHASE >> (11 - pos) & 1) << k
    return f[index].tobytes()


def count(bits, order):
    level, total = {permute(f, order) for f in bits}, 0
    for _ in range(12):
        after = set()
        for b in level:
            low, high = b[:len(b) // 2], b[len(b) // 2:]
            total += low != high
            after |= {low, high}
        level = after
    return total


def best_order(bits):
    order = list(range(11, -1, -1))
    best = count(bits, order)
    improved = True
    while improved:
        improved = False
        for k in list(order):
            rest = [o for o in order if o != k]
            for pos in range(12):
                trial = rest[:pos] + [k] + rest[pos:]
                n = count(bits, trial)
                if n < best:
                    best, order, improved = n, trial, True
    return best, order


def nodes(name, source, bits):
    """equations for the 8 output bits"""
    _, order = best_order([f for f in bits if f.any()])
    memo, lines = {}, []

    def node(b, pos):
        if not any(b):
            return "'0'"
        if all(b):
            return "'1'"
        low, high = b[:len(b) // 2], b[len(b) // 2:]
        if low == high:
            return node(low, pos + 1)
        if b not in memo:
            low, high = node(low, pos + 1), node(high, pos + 1)
            e = '%s(%d)' % (source, order[pos])
            if high != "'1'":
                e = e + ' and ' + high
            if low != "'0'":
                e = low + ' or ' + ('(' + e + ')' if ' and ' in e else e)
            memo[b] = '%s(%d)' % (name, len(memo))
            lines.append('\t%s <= %s;' % (memo[b], e))
        return memo[b]

    outs = [node(permute(f, order), 0) for f in bits]
    lines += ['\t%s_wave(%d) <= %s;' % (name, b, outs[b]) for b in range(7, -1, -1)]
    return len(memo), lines


HEADER = '''---------------------------------------------------------------------------
-- (c) 2026 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
--
-- The combined waves of the SID as logic, in place of the 64KB table in flash. No clock.
--
-- MADE BY tb_sid_waves/make_wave_logic.py FROM tb_sid_waves/captured_waves.txt: DO NOT EDIT.
-- That has how it works. tb_sid_waves/run.sh compares this with the captures.
--
-- The pulse wave isn't in here: with it low the output is 0, which is up to the user of this.
---------------------------------------------------------------------------

LIBRARY ieee;
USE ieee.std_logic_1164.all;

ENTITY SID_wave_logic IS
PORT
(
	SIDTYPE : IN STD_LOGIC;                            -- 0=8580, 1=6581
	WAVESELECT : IN STD_LOGIC_VECTOR(2 downto 0);      -- pulse, sawtooth, triangle: two or more of them
	OSC : IN STD_LOGIC_VECTOR(11 downto 0);

	WAVE : OUT STD_LOGIC_VECTOR(7 downto 0)
);
END SID_wave_logic;

ARCHITECTURE vhdl OF SID_wave_logic IS
'''

MUX = '''	-- the one asked for
	process(SIDTYPE, WAVESELECT, %s)
		variable which : std_logic_vector(3 downto 0);
	begin
		which := SIDTYPE & WAVESELECT;
		case which is
%s		when others =>
			WAVE <= (others=>'0');
		end case;
	end process;

END vhdl;
'''


def main():
    if len(sys.argv) == 3 and sys.argv[1] == '--import':
        import_flash(sys.argv[2])
    selects = {'st': '011', 'pt': '101', 'ps': '110', 'pst': '111'}
    decl, body, total, moved = '', '', 0, 0
    for name, table in zip(NAMES, read_table()):
        chip, wave = name.split('_')
        captured, source = table, 'OSC'
        if wave == 'pt':
            source = 'triangle'
            table = np.tile(table[:2048], 2)  # the rising half; bit 11 has no effect
        bits = [follow_rule((table >> b & 1).astype(bool)) for b in range(8)]
        made = sum(f.astype(int) << b for b, f in enumerate(bits))
        if wave == 'pt':
            made = made[np.where(PHASE < 2048, PHASE, 4095 - PHASE)]
        different = int((made != captured).sum())
        n, lines = nodes(name, source, bits)
        total += n
        moved += different
        print('%s: %d nodes, %d of 4096 points differ from the capture' % (name, n, different))
        decl += '\tsignal %s : std_logic_vector(%d downto 0);\n' % (name, n - 1)
        decl += '\tsignal %s_wave : std_logic_vector(7 downto 0);\n' % name
        body += '\t---------------------------------------------------------------------\n'
        body += '\t-- %s %s\n' % (chip[1:], '+'.join({'p': 'pulse', 's': 'sawtooth', 't': 'triangle'}[c] for c in wave))
        body += '\n'.join(lines) + '\n\n'
    print('total: %d nodes, %d of 32768 points differ' % (total, moved))
    decl += '\n\tsignal triangle : std_logic_vector(10 downto 0);\n'
    fold = '\t-- the oscillator folded: up, then down\n\tfold : for i in 0 to 10 generate\n'
    fold += '\t\ttriangle(i) <= OSC(i) xor OSC(11);\n\tend generate fold;\n\n'
    whens = ''.join('\t\twhen "%d%s" =>\n\t\t\tWAVE <= %s_wave;\n' % (n.startswith('m6581'), selects[n.split('_')[1]], n)
                    for n in NAMES)
    with open(OUT, 'w') as f:
        f.write(HEADER + decl + 'BEGIN\n' + fold + body + MUX % (', '.join(n + '_wave' for n in NAMES), whens))


main()
