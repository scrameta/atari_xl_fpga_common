#!/usr/bin/env python3
"""Compares antic.vhdl with the FxAntic reference, cycle by cycle. See README.md."""
import argparse, collections, concurrent.futures, os, pathlib, re, shutil, subprocess, sys
import scenarios

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parents[1]
LINE = 114
FIRST_LINE = 3  # the lines before have the setup writes, and bits that have no reset
FIELDS = ['bus', 'next', 'halt', 'rdy', 'nmi', 'vcount', 'penh', 'penv', 'nmist', 'nmist_low', 'an']
REGISTERS = ['vcount', 'penh', 'penv', 'nmist']
# antic.vhdl's AN is this many colour clocks later than the reference's (a constant of the pipeline, not an error)
AN_LATER = 1
VHDL = ['components/delay_line.vhdl', 'components/complete_address_decoder.vhdl', 'components/generic_ram_infer.vhdl',
        'components/latch_delay_line.vhdl', 'a8core/wide_delay_line.vhdl', 'a8core/simple_counter.vhdl',
        'a8core/antic_counter.vhdl', 'a8core/antic_dma_clock.vhdl', 'a8core/antic.vhdl']


def sh(cmd, log, **kw):
    with open(log, 'w') as f:
        if subprocess.run([str(c) for c in cmd], stdout=f, stderr=subprocess.STDOUT, **kw).returncode:
            sys.exit(f'failed: {" ".join(map(str, cmd))}\n' + open(log).read()[-3000:])


def build_ref(work, anticmax):
    src = anticmax / 'AnticMax'
    if not (src / 'FxAntic.sv').exists():
        sys.exit(f'{src}/FxAntic.sv not found. Give the anticmax repository with --anticmax')
    exe = work / 'ref' / 'ref_tb'
    files = [src / 'FxAntic.sv', src / 'fxAntGtia.sv', HERE / 'ref_tb.sv']
    if not exe.exists() or any(f.stat().st_mtime > exe.stat().st_mtime for f in files):
        sh(['verilator', '--binary', '--timing', '-Wno-fatal', '-Wno-lint', '-Wno-MULTIDRIVEN', '-Wno-BLKANDNBLK', '-Wno-UNOPTFLAT', '-O3', '--timescale', '1ns/1ns', '--top-module', 'ref_tb',
            '--Mdir', work / 'ref', '-o', 'ref_tb', *files], work / 'build_ref.log')
    return exe


def build_dut(work, antic=None):
    d = work / 'dut'
    shutil.rmtree(d, ignore_errors=True)
    d.mkdir(parents=True)
    files = [ROOT / 'rtl' / f for f in VHDL]
    # starts a few lines before the vertical blank, as the reference does in ref_tb.sv. Nothing else is changed
    text = (antic or files[-1]).read_text(encoding='latin-1')
    text, count = re.subn(r"vcount_reg <= \(others=>'0'\);", 'vcount_reg <= "011110000";', text)
    assert count == 1
    files[-1] = d / 'antic_start.vhdl'
    files[-1].write_text(text, encoding='latin-1')
    opts = ['--std=08', '-fsynopsys', '-frelaxed', f'--workdir={d}']
    sh(['ghdl', '-a', *opts, *files, HERE / 'dut_tb.vhd'], work / 'build_dut.log')
    return ['ghdl', '-r', *opts, 'dut_tb']


def cycle_of(t):
    return (t[0] - 1) * LINE + t[1]


def simulate(name, s, work, ref, dut, cycle_length=16):
    d = work / name
    d.mkdir(exist_ok=True)
    cycles = (s.lines - 1) * LINE
    (d / 'mem.hex').write_text('\n'.join(f'{b:02x}' for b in s.mem) + '\n')
    (d / 'writes.txt').write_text(''.join(f'{cycle_of(t)} {a} {v}\n' for t, a, v in s.writes))
    (d / 'lp.txt').write_text(''.join(f'{cycle_of(t)} {v}\n' for t, v in s.lp))
    par = dict(dir=d, pal=int(s.pal), cycles=cycles, reads=s.reads)
    sh([ref, *(f'+{k}={v}' for k, v in par.items())], d / 'ref.log')
    sh(dut + [f'-g{k}={v}' for k, v in {**par, 'cycle_length': cycle_length}.items()] + ['--ieee-asserts=disable'], d / 'dut.log')
    return load(d / 'ref.txt', s.reads), load(d / 'dut.txt', s.reads)


def load(path, reads):
    rows = []
    for l in open(path):
        cycle, _, _, own, addr, rdy, nmi, an0, an1, halt, *early, data = l.split()
        # the refresh address is not compared: antic.vhdl always gives 0, as the core makes its own
        rows.append(dict(bus=own + (addr.lower() if own == 'D' else ''), next=early[0].lower() if early else None, halt=halt, rdy=rdy, nmi=nmi, an=(an0, an1)))
        if data != '--':
            reg = {0: REGISTERS[int(cycle) // 5 % 4], 1: 'vcount', 2: 'nmist'}[reads]
            if reg == 'nmist':
                bits = ''.join(f'{int(x, 16):04b}' if x != 'X' else 'XXXX' for x in data)
                rows[-1]['nmist'], rows[-1]['nmist_low'] = bits[:3], bits[3:]
            else:
                rows[-1][reg] = data.lower()
    rows[-1].pop('next')
    for r, after in zip(rows, rows[1:]):
        if r['next'] is None:  # the reference doesn't tell it. It is the address that it has in the next cycle
            r['next'] = after['bus'][1:] if after['bus'][0] == 'D' else '-'
    an = [a for r in rows for a in r['an']]
    for i, r in enumerate(rows):
        r['an_all'] = an
    return rows


def compare(ref, dut, an_later=None):
    """{field: [(cycle, half, reference, antic.vhdl)]}"""
    an_later = AN_LATER if an_later is None else an_later
    assert len(ref) == len(dut), (len(ref), len(dut))
    diff = {f: [] for f in FIELDS}
    first = (FIRST_LINE - 1) * LINE
    for i, (r, d) in enumerate(zip(ref, dut)):
        if i < first:
            continue
        for f in FIELDS[:-1]:
            if f in ('bus', 'next') and 'x' in d.get(f, ''):  # the character name comes from a place in the line buffer that was never written
                continue
            if f in r and f in d and r[f] != d[f]:  # a read that only one of them allows is in the bus differences
                diff[f].append((i, 0, r[f], d[f]))
    a, b = ref[0]['an_all'], dut[0]['an_all']
    for i in range(2 * first, len(a)):
        if 0 <= i + an_later < len(b) and a[i] != b[i + an_later] and not set('XU') & set(b[i + an_later]):
            diff['an'].append((i // 2, i % 2, a[i], b[i + an_later]))
    return diff


def report(diff, limit, blocks=()):
    if blocks:  # one line for neighbours that differ in the same way. Leaves out AN0 at cycles 1 and 2, which every mode change has
        groups = []
        for first, last, label in blocks:
            text = []
            for f in FIELDS:
                d = [x for x in diff[f] if first <= x[0] // LINE + 1 <= last and f != 'nmist_low'
                     and not (f == 'an' and x[0] % LINE in (1, 2) and x[2][:2] == x[3][:2] == '01')]
                if d:
                    lines = sorted({x[0] // LINE + 1 - first for x in d})
                    text.append(f'{f} on line {",".join(map(str, lines))} of it')
                    text[-1] += f' ({d[0][0] % LINE}: {d[0][2]}/{d[0][3]}, {len(d)} in all)'
            key = re.sub(r'\(.*?\)', '', '; '.join(text))
            if groups and groups[-1][0] == key:
                groups[-1][2] = label
            else:
                groups.append([key, label, label, '; '.join(text)])
        for key, a, b, text in groups:
            print(f'    {a}{" to " + b.split()[-1] if a != b else ""}: ' + (text or 'same'))
        return
    for f in FIELDS:
        if not diff[f]:
            continue
        lines = collections.Counter(c // LINE + 1 for c, *_ in diff[f])
        print(f'    {f}: {len(diff[f])} differences on {len(lines)} lines')
        for c, half, r, d in diff[f][:limit]:
            print(f'        line {c // LINE + 1} cycle {c % LINE}{".5" if half else ""}: reference {r}, antic.vhdl {d}')


# Errors put into a copy of antic.vhdl to show that the comparison finds them: (name, pattern, replacement, scenario, field)
FAULTS = [
    ('mode 2 is a line too short', r'(when X"2" =>.*?instruction_final_row_next <= )X"7"', r'\1X"6"', 'modes_normal', 'bus'),
    ('WSYNC ends a cycle late', r'when X"D2" =>', 'when X"D0" =>', 'wsync', 'rdy'),
    ('odd HSCROL is ignored', r"hscrol_reg\(0\)='1' and", "hscrol_reg(0)='U' and", 'hscrol_01', 'an'),
    ('DLI never comes', r'dli_enabled_next <= instruction_reg\(7\)', "dli_enabled_next <= '0'", 'dli', 'nmi'),
    ('the next address comes a cycle late', r'next_dma_address <= dma_early_address_reg', 'next_dma_address <= dma_address_reg', 'dli', 'next'),
    ('VCOUNT counts two cycles early', r'when X"DE" =>', 'when X"DA" =>', 'ntsc', 'vcount'),
    ('HALT comes a cycle late', r"'0'&refresh_early_reg&halt_dma_reg", "'0'&refresh_fetch_reg&dma_fetch_reg", 'dli', 'halt'),
]


def self_test(work, ref):
    text = (ROOT / 'rtl/a8core/antic.vhdl').read_text(encoding='latin-1')

    def differences(name, antic, scenario):
        w = work / name
        w.mkdir(exist_ok=True)
        file = w / 'antic_faulty.vhdl'
        file.write_text(antic, encoding='latin-1')
        return compare(*simulate(scenario, scenarios.SCENARIOS[scenario], w, ref, build_dut(w, file)))

    def check(n, fault):
        name, a, b, scenario, field = fault
        bad, count = re.subn(a, b, text, count=1, flags=re.S)
        assert count == 1, name
        good = differences(f'good{n}', text, scenario)[field]
        new = len(set(differences(f'fault{n}', bad, scenario)[field]) - set(good))
        print(f'{"found " if new else "MISSED"} {name}: {new} new differences in {field} of {scenario}', flush=True)
        return new > 0

    with concurrent.futures.ThreadPoolExecutor(os.cpu_count()) as pool:
        return all(list(pool.map(check, range(len(FAULTS)), FAULTS)))


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('scenario', nargs='*', help='names, or the start of names. All when left out')
    p.add_argument('--anticmax', type=pathlib.Path, default=os.environ.get('ANTICMAX', ROOT.parent / 'anticmax'))
    p.add_argument('--work', type=pathlib.Path, default=pathlib.Path('/tmp/antic_compare'))
    p.add_argument('--show', type=int, default=4, help='how many differences to print for each signal')
    p.add_argument('--cycle-length', type=int, default=16)
    p.add_argument('--self-test', action='store_true', help='put errors into antic.vhdl and check that they are found')
    p.add_argument('--list', action='store_true', help='print the names of the scenarios')
    a = p.parse_args()
    if a.list:
        return print('\n'.join(scenarios.SCENARIOS))
    a.work.mkdir(parents=True, exist_ok=True)
    ref = build_ref(a.work, pathlib.Path(a.anticmax).resolve())
    if a.self_test:
        sys.exit(not self_test(a.work, ref))
    names = [n for n in scenarios.SCENARIOS if not a.scenario or any(n.startswith(x) for x in a.scenario)]
    if not names:
        sys.exit('no such scenario, see --list')
    dut = build_dut(a.work)
    bad = 0
    pool = concurrent.futures.ThreadPoolExecutor(os.cpu_count())
    runs = [pool.submit(lambda n=n: compare(*simulate(n, scenarios.SCENARIOS[n], a.work, ref, dut, a.cycle_length))) for n in names]
    for n, run in zip(names, runs):
        diff = run.result()
        same = not any(diff.values())
        bad += not same
        print(f'{"same     " if same else "DIFFERENT"} {n}', flush=True)
        report(diff, a.show, scenarios.SCENARIOS[n].blocks)
    print(f'{len(names) - bad} of {len(names)} scenarios are the same')
    sys.exit(bad > 0)


if __name__ == '__main__':
    main()
