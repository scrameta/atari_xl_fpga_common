# pokey.vhdl in lockstep with the die model

Both POKEYs get the same register writes, reads and pins on every cycle. `compare.py` makes random stimulus for one
feature at a time, and prints for each signal how often the two differ and where that starts.

    ./run.sh                     all groups but the slow ones, about a minute on four cores
    ./run.sh hpf serin           some groups
    ./run.sh keyboard pots       the slow groups
    ./run.sh harness_init ...     the register programs of the hardware test harness (see harness.py)
    ./run.sh -c /path hpf        another copy of pokey.vhdl and pokey_*.vhdl

It needs GHDL and Python 3. It reports, it does not pass or fail. Each run starts with a warm-up, so the power-up state
does not count.

Audio is the same on every cycle, except that the core may put out a pulse a cycle later than the chip when nothing else
can tell (`compare.py` works out the delay, and takes a difference of a single cycle as equal). What is left:

- one-cycle differences in `irq`, `oclk`, `bclk` and the start bit on `sod`, and one bad read of a pot or status register
  in the cycle where it changes.
- `oclk` for up to three cycles when SKCTL changes the clock.
- KBCODE (`r9`) until the first key: power-up state.
- IRQEN written in the cycle of a serial input interrupt: the chip keeps the interrupt, the core loses it (`serin`).
- a start bit within about three cycles of the clock edge that arms the start bit detector, such as just after selecting
  an asynchronous mode: the model misses it and waits for the next one, the core receives it (`extclk`). Left like this
  on purpose.

The `harness_` groups must show 0 cases that differ.
