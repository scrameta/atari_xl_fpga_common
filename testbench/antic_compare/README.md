# ANTIC against the decap version

Runs `rtl/a8core/antic.vhdl` and FxAntic, the ANTIC from the decapped chip, with the same memory, register writes and light pen, and
compares their outputs in each machine cycle.

FxAntic is in the [anticmax](https://github.com/scrameta/anticmax) repository and is Jorge Cwik's copyright. It is read from there when the
test is built. None of it is copied here, and none of it may go into `antic.vhdl`: compare what the two do, not how.

    ./run.py                        # all scenarios, about 5 minutes with 4 CPUs
    ./run.py modes hscrol_03        # those whose name starts with these
    ./run.py --show 20 dli          # print more of the differences
    ./run.py --cycle-length 32 dli  # the clock of most boards. The default is 16, which is quicker
    ./run.py --self-test            # puts errors into a copy of antic.vhdl, and checks that they are found

Needs GHDL 4, Verilator 5 and Python 3. anticmax is expected beside this repository, else give `--anticmax` or set `ANTICMAX`.

The exit code is 1 when there are differences. 85 of the 115 scenarios have none. Those must stay the same when `antic.vhdl` is changed.
[DIFFERENCES.md](DIFFERENCES.md) lists what is left, and what was changed.

## How it works

`scenarios.py` has the scenarios. `ref_tb.sv` runs FxAntic on a bus with the timing of the real machine. A write waits for the first cycle
that FxAntic leaves to the 6502, and that list of cycles is then given to `dut_tb.vhd`, so both get each write in the same cycle.
`dut_tb.vhd` runs `antic.vhdl` with the enables and the memory timing that the core gives it. Each writes a line for each cycle, in
`/tmp/antic_compare/<scenario>/ref.txt` and `dut.txt`: cycle, its own vertical and horizontal counter, who has the bus (C: 6502, D: DMA,
R: refresh), address, RDY, NMI, AN in both colour clocks, HALT for the next cycle, the address of the next cycle (`dut.txt` only), and the register that was read.

Cycle 0 of a line is the missile DMA. That lines up the two without any other adjustment for the bus, RDY, NMI and reads.

What is compared: `bus`, `next` (the DMA address of the next cycle, from the first clock to the last), `halt`, `rdy`, `nmi`, `an`, and reads of `vcount`, `penh`, `penv`, `nmist` (bits 7-5) and `nmist_low` (bits 4-0).

Good to know:

- `antic.vhdl`'s AN is one colour clock later than FxAntic's, relative to the bus. `AN_LATER` in `run.py` takes that out. GTIA makes
  up for it, see DIFFERENCES.md.
- The refresh address is not compared. `antic.vhdl` doesn't have it.
- Both start at line 240, to get to the vertical blank at once. Differences before line 3 are left out.
- There is no 6502. A write happens although RDY is low, and when `antic.vhdl` takes the bus for that cycle it still gets the write.
- FxAntic is the reference, but it is a model too. Where it matters, check a difference on a real machine.

The `mid_*` scenarios write a register at another cycle in each line, and never recover from an error. The `probe_*` ones do one write for each
mode line and start afresh after it, so they show which cycles go wrong. A few of theirs still run on into the next write.
