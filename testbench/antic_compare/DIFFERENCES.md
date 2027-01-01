# Where antic.vhdl differs from the decap version

What `run.py` shows. Cycle 0 of a line is the missile DMA, and a colour clock is half a cycle. "Measured" is from the two simulations, and
"cause" is from reading `antic.vhdl`. Nothing was synthesised.

89 of the 120 scenarios are the same in every cycle. That is every mode in every width, with every HSCROL, VSCROL writes at any cycle, player DMA, NMIs,
WSYNC, CHBASE, the light pen, both vertical syncs, CHACTL, PMBASE, DLISTL and HALT. The others change DMACTL or HSCROL inside the line.

## Still different

| | Difference | Who sees it | Scenario |
|---|---|---|---|
| 2 | The DMA clock after a write that breaks it | Tricks with HSCROL or DMACTL inside a line | `probe_*_hscrol_*`, `mid_hscrol_*`, `mid_dmactl_*`, `width_0_bands` |

**2.** Measured: such a write can leave a DMA clock that never stops, or more than one. `antic.vhdl` doesn't always have the same ones running afterwards.
Most of the differences in these scenes come after the first one. Two DMAs that meet are as in the reference now, see below.

## Changed in antic.vhdl

| Difference | What it is now | Scenario |
|---|---|---|
| AN was one colour clock later against the bus | It isn't. `gtia.vhdl` now delays AN by one, which an ANTIC that was late had hidden | all |
| A write to HSCROL worked on the odd colour clock at once | 3 colour clocks later | `probe_f_hscrol_down` |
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
| NTSC vertical sync was in lines 255-257 | 251-253. Both syncs begin 3 cycles after VCOUNT changes | `ntsc`, `vsync_hires*`, `interlace_ntsc` |
| The light pen position followed the input while it was low, and PENH was 12 lower | Taken once, when it goes low | `light_pen*` |
| AN0 in the horizontal blank changed 1.5 cycles early at a mode change | | nearly all |
| DMA was decided when it began. There was no early HALT, and a write in the cycle before still changed it | Decided a cycle earlier, and HALT goes out then. See below | `halt` in all, `probe_*_to_off`, `mid_pmg`, `mid_pmbase`, `mid_dlistl`, `mid_chactl_*` |

| Two DMAs in one cycle: one address was lost, and its data | The address is the OR of both, and each gets the byte | `width_0_turmoil_77` |
| The line buffer's counter started with the playfield's DMA, and ran on without an end | It is held at the start in cycles 0 to 7 of every line, and has 63 values for the 48 bytes | `width_0_turmoil_77` |

Width 0 is how Turmoil and Spider City keep the playfield off (commit 51d86a9). `width_0` and `width_0_bands` have that, with player DMA.
Turmoil writes it in cycle 77 of a line with HSCROL, so its DMA clock runs until the playfield is back, 159 lines later, and into the line after. There it meets
the two address bytes of the display list. `width_0_turmoil_77` has this.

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
