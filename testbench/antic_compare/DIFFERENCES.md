# Where antic.vhdl differs from the decap version

What `run.py` shows. Cycle 0 of a line is the missile DMA, and a colour clock is half a cycle. "Measured" is from the two simulations, and
"cause" is from reading `antic.vhdl`. Nothing was synthesised.

85 of the 115 scenarios are the same in every cycle. That is every mode in every width, with every HSCROL, VSCROL writes at any cycle, player DMA, NMIs,
WSYNC, CHBASE, the light pen, both vertical syncs, CHACTL, PMBASE, DLISTL and HALT. The others change DMACTL or HSCROL inside the line.

## Still different

| | Difference | Who sees it | Scenario |
|---|---|---|---|
| 1 | DMA that runs into the next line | Tricks that break the DMA clock with HSCROL or DMACTL | `probe_*_hscrol_*`, `mid_hscrol_*`, `mid_dmactl_*`, `width_0_bands` |
| 2 | AN is a colour clock later | See below | taken out in all |

**1.** Measured: when the DMA clock isn't stopped and meets another DMA, the address in the reference is the OR of both, and the display list then reads rubbish.
`antic.vhdl` also goes wrong, in its own way. Most of the differences in these scenes come after the first one.

**2. AN.** AN of `antic.vhdl` is one colour clock later than the reference, relative to the bus. `gtia.vhdl` takes its horizontal position from AN, so
players and playfield can't shift against each other. What could shift is where a 6502 write takes effect on the screen. The scope
measurements in `doc/gtia-prior-timing` were of a real 600XL, and include a colour write followed by a player's edge: 840 ns there, and 846 ns in the simulated core.
One colour clock is 282 ns. So the core as a whole is right, and GTIA makes up for it. AN has to change together with GTIA.

## Changed in antic.vhdl

| Difference | What it is now | Scenario |
|---|---|---|
| DMA was decided when it began. There was no early HALT, and a write in the cycle before still changed it | Decided a cycle earlier, and HALT goes out then. See below | `halt` in all, `probe_*_to_off`, `mid_pmg`, `mid_pmbase`, `mid_dlistl`, `mid_chactl_*` |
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

## The early HALT

The reference pulls HALT low about 35 ns after PHI2 falls in the cycle *before* each DMA and refresh cycle, and keeps it low until the last of them begins.
`next_cycle_type` of `antic.vhdl` now gives that: 001 before a DMA cycle and 010 before refresh, from the first clock of the cycle before. A board with a real
HALT pin drives it low when `next_cycle_type` isn't 000. `next_dma_address` has the address when it is 001. `dma_fetch_out`, `dma_address_out` and `refresh_out` are where they were, so the core isn't affected.

- Each decision is made a cycle earlier. Then the request, address, destination and refresh wait in `dma_early_*` and `refresh_early_reg`.
- The playfield takes the tap before in the DMA clock, and its start pulse for the first byte.
- The display list address counts at the request, and after an instruction only if the display list is still on.
- Everything after the fetch has the timing it had, so AN doesn't move.

## To check on the real machine

DMACTL, VSCROL and the rows of mode 2 can each be a small program. The left edge can be seen on the screen.

## Limits of the harness

- After a change from a narrow to a wider line, the line buffer has bytes that were never written. The simulations start with different ones, so
  `run.py` leaves those out (X in `dut.txt`). In character modes the addresses after them may still differ.
- CHBASE of $D4 makes the reference read its own registers. The scenes avoid it.
