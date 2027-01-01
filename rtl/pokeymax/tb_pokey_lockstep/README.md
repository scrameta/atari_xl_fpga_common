# pokey.vhdl in lockstep with the die model

Both POKEYs get the same register writes, reads and pins on every cycle. `compare.py` makes random stimulus for one
feature at a time, and prints for each signal how often the two differ and where that starts.

    ./run.sh                     all groups but the slow ones, about a minute on four cores
    ./run.sh hpf serin           some groups
    ./run.sh keyboard pots       the slow groups
    ./run.sh harness_init ...     the register programs of the hardware test harness (see harness.py)
    ./run.sh -c /path hpf        another copy of pokey.vhdl and pokey_*.vhdl

It needs GHDL and Python 3. It reports, it does not pass or fail: `pokey.vhdl` is known to differ from the schematic.

Not real differences:
- `sod` and KBCODE (`r9`) until the first byte or key: power-up state.
- `oclk` outside the serial groups: the OCLK level while the clock is idle.
- one-cycle `irq` differences: the core's IRQ pin is sampled a clock before its register changes.
- one bad read of a pot or status register in the cycle where it changes.
