# Where antic.vhdl differs from the decap version

What `run.py` shows. Cycle 0 of a line is the missile DMA, and a colour clock is half a cycle. "Measured" is from the two simulations, and
"cause" is from reading `antic.vhdl`. Nothing was synthesised.

72 of the 115 scenarios are the same in every cycle. That is every mode in every width, with every HSCROL, VSCROL writes at any cycle, player DMA, NMIs,
WSYNC, CHBASE, the light pen and both vertical syncs. The others change DMACTL, HSCROL, CHACTL, PMBASE or DLISTL inside the line.

## Still different

| | Difference | Who sees it | Scenario |
|---|---|---|---|
| 1 | DMA is decided a cycle late. No early HALT | A board with a real HALT pin. Writes in the cycle before a DMA | `probe_*_to_off`, `probe_*_no_dlist`, `mid_pmg`, `mid_pmbase`, `mid_dlistl`, `mid_chactl_*`, `mid_dlist_off` |
| 2 | DMA that runs into the next line | Tricks that break the DMA clock with HSCROL or DMACTL | `probe_*_hscrol_*`, `mid_hscrol_*`, `mid_dmactl_*`, `width_0_bands` |
| 3 | AN is a colour clock later | See below | taken out in all |

**1. The early HALT.** Measured: the reference pulls HALT low about 35 ns after PHI2 falls in the cycle *before* each DMA and refresh cycle. `antic.vhdl`
raises `dma_fetch_out` at the start of the DMA cycle. Software sees the same cycle: a write to DMACTL, DLISTL, PMBASE or CHACTL (upside down) in the cycle
just before a DMA is too late for the reference, but still changes that DMA in `antic.vhdl`.

**2.** Measured: when the DMA clock isn't stopped and meets another DMA, the address in the reference is the OR of both, and the display list then reads rubbish.
`antic.vhdl` also goes wrong, in its own way. Most of the differences in these scenes come after the first one.

**3. AN.** AN of `antic.vhdl` is one colour clock later than the reference, relative to the bus. `gtia.vhdl` takes its horizontal position from AN, so
players and playfield can't shift against each other. What could shift is where a 6502 write takes effect on the screen. The scope
measurements in `doc/gtia-prior-timing` were of a real 600XL, and include a colour write followed by a player's edge: 840 ns there, and 846 ns in the simulated core.
One colour clock is 282 ns. So the core as a whole is right, and GTIA makes up for it. AN has to change together with GTIA.

## Changed in antic.vhdl

| Difference | What it is now | Scenario |
|---|---|---|
| DMACTL bit 5 off also stopped the playfield | It is for the display list only | `dlist_off_mode_*` |
| Width 0 didn't stop the font DMA | No playfield DMA at all, also with HSCROL | `width_0`, `probe_2_to_off` |
| A DMA clock that ran on into the next line turned off player and display list DMA there, and took cycle 0 | It can't, and it never has cycle 0 | `width_0_bands`, `probe_f_to_narrow` |
| The picture went on and off too early after a DMACTL write | 7.5 cycles after it | `probe_f_from_off`, `mid_dmactl_width_mode15` |
| Wrong pixels at the left edge in modes 6-C, with HSCROL or wide | Nothing of the last line is left, and the shift clock is right from the first byte | `hscrol_*`, `modes_wide` |
| VSCROL had to be written two cycles earlier | Up to cycle 108 for the last line of a region, and 7 for the DLI | `probe_vscrol_*`, `vscrol_late`, `vscrol_dli` |
| Mode 3 was blank in rows 10 to 15, and mode 2 never | Both are blank in rows 8 and 9 only, except for characters 96 to 127 | `vscrol_rows_*`, `ten_lines_of_mode3` |
| CHACTL's blank and invert worked at once | Blank is decided for each character when its data comes, and invert is 4 colour clocks later | `probe_2_chactl`, `mid_chactl_*` |
| CHBASE worked a cycle late | | `probe_2_chbase`, `mid_chbase_*` |
| NMIST bits 4-0 read 0 | They read 1. Mark's real machine gives a steady 31 for `PRINT PEEK(54287)` | any |
| NMIRES in cycle 8 didn't clear NMIST | It does | `mid_nmires` |
| NTSC vertical sync was in lines 255-257 | 251-253. Both syncs begin 3 cycles after VCOUNT changes | `ntsc`, `vsync_hires*` |
| The light pen position followed the input while it was low, and PENH was 12 lower | Taken once, when it goes low | `light_pen*` |
| AN0 in the horizontal blank changed 1.5 cycles early at a mode change | | nearly all |

Width 0 is how Turmoil and Spider City keep the playfield off (commit 51d86a9). `width_0` and `width_0_bands` have that, with player DMA.

## To check on the real machine

DMACTL, VSCROL and the rows of mode 2 can each be a small program. The left edge can be seen on the screen.

## Limits of the harness

- After a change from a narrow to a wider line, the line buffer has bytes that were never written. The simulations start with different ones, so
  `run.py` leaves those out (X in `dut.txt`). In character modes the addresses after them may still differ.
- CHBASE of $D4 makes the reference read its own registers. The scenes avoid it.
