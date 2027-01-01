#!/usr/bin/env python3
# Remakes ay_die.txt from the transistor level model of the AY-3-8910's die, with Icarus Verilog.
# usage: ./make_ay_die.py ay-3-8910_reverse_engineered/rtl/ay_model.v > ay_die.txt
# The model is GPL, so it isn't here: https://github.com/lvd2/ay-3-8910_reverse_engineered
import os, re, subprocess, sys, tempfile

here = os.path.dirname(os.path.abspath(__file__))

# length in clocks, and the writes: time, register, value
# A: fixed volumes. B, C: tones, one with its period changed on the way
scenarios = [(1400, [(0,7,0x39), (1,2,3), (2,9,15), (3,4,9), (4,10,9)]
              + [(40+40*i,8,i) for i in range(16)] + [(800,4,2)])]
# every envelope shape
for shape in range(16):
    scenarios.append((2400, [(0,7,0x3f), (1,11,2), (2,8,16), (200,13,shape)]))
# envelope periods, and a restart on the way
for period in (0, 1, 7):
    scenarios.append((3000, [(0,7,0x3f), (1,11,period), (2,8,16), (200,13,13), (900,13,10)]))

# Icarus has no trireg: a wire with a weak keeper holds the charge instead
def keeper(m):
    width, name = m.group(1) or '', m.group(2)
    return (f"wire {width} {name}; reg {width} {name}_k; integer {name}_i; always @({name}) "
            f"for({name}_i=0;{name}_i<$bits({name});{name}_i={name}_i+1) "
            + (f"if({name}[{name}_i]!==1'bz) {name}_k[{name}_i]={name}[{name}_i]; " if width else
               f"if({name}!==1'bz) {name}_k={name}; ")
            + f"assign (weak0,weak1) {name}={name}_k;")

with tempfile.TemporaryDirectory() as w:
    model = re.sub(r'^\s*trireg\s*(\[[^\]]*\])?\s*(\w+);', keeper, open(sys.argv[1]).read(), flags=re.M)
    open(f'{w}/ay.v', 'w').write(model)
    subprocess.run(['iverilog', '-g2012', '-o', f'{w}/ay', f'{here}/tb_ay.v', f'{w}/ay.v'],
                   check=True, stderr=subprocess.DEVNULL)
    for length, writes in scenarios:
        print('S', length, 0, 0)
        with open(f'{w}/in', 'w') as f:
            for x in writes:
                print('W', *x)
                print(*x, file=f)
        subprocess.run(['vvp', f'{w}/ay', f'+in={w}/in', f'+out={w}/out', f'+len={length}'],
                       check=True, stdout=subprocess.DEVNULL)
        levels = [line.split() for line in open(f'{w}/out')]
        for channel in range(3):
            last = levels[0][channel]
            for t, x in enumerate(levels):
                if x[channel] != last:
                    last = x[channel]
                    print('E', t, channel, last)
print('X 0 0 0')
