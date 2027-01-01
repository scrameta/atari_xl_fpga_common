# Where antic.vhdl differs from the decap version

What `run.py` shows, most useful to fix first. Cycle 0 of a line is the missile DMA, and a colour clock is half a cycle. "Measured" is from
the two simulations, and "cause" is from reading `antic.vhdl`. Sizes are estimates; nothing was synthesised. The order weighs how likely
software is to show it against the work.

What is the same: in scenes that don't change registers in the picture, all DMA and refresh cycles and the DMA addresses, RDY, NMI and
VCOUNT. Also every mode's picture in narrow and normal width without HSCROL, and WSYNC and NMIEN writes at any cycle.

| | Difference | Who sees it | Work | Scenario |
|---|---|---|---|---|
| 1 | DMACTL bit 5 off also stops the playfield | Software that turns off only the display list | Small | `probe_2_no_dlist`, `probe_pf_only`, `mid_dlist_off` |
| 2 | Left edge in modes 6-C, with HSCROL or wide | Scrolling games, 1 to 10 colour clocks | Small to medium | `hscrol_*`, `modes_wide` |
| 3 | VSCROL has to be written two cycles earlier | Raster effects, and the DLI | Small | `probe_vscrol_end`, `probe_vscrol_dli`, `vscrol_late` |
| 4 | DMA is decided a cycle late. No early HALT | A board with a real HALT pin. Writes in the cycle before a DMA | Medium | `probe_f_to_off`, `mid_pmg`, `mid_pmbase`, `mid_dlistl`, `mid_chactl_*` |
| 5 | Width 0 doesn't stop the font DMA | DMACTL writes in character modes. Takes cycles from the 6502 | Small | `probe_2_to_off`, `probe_6_to_off` |
| 6 | NMIST bits 4-0 read 0, not 1. **Confirmed on a real machine** | Any read, but rarely matters | Trivial | any |
| 7 | NTSC vertical sync is 4 lines late | The picture's height on an NTSC screen | Trivial | `ntsc` |
| 8 | Mode 3 is blank in rows 10 to 15 | VSCROL above 9 in mode 3 | Trivial | `ten_lines_of_mode3` |
| 9 | A playfield DMA too many in cycle 0 of the next line | Width or HSCROL writes late in a line | Small | `probe_f_to_narrow`, `probe_f_hscrol_down` |
| 10 | The picture goes on and off too early after a DMACTL write | Up to 8 colour clocks, in the line of the write | Small | `probe_f_to_off`, `probe_f_from_off` |
| 11 | CHBASE works a cycle late | Writes just before the first character | Trivial, after 4 | `probe_2_chbase`, `mid_chbase_*` |
| 12 | The light pen | Light pen software | Small | `light_pen`, `light_pen_lines` |
| 13 | NMIRES in cycle 8 doesn't clear NMIST | Hardly any | Trivial | `mid_nmires` |
| 14 | DMA that runs into the next line | Tricks that break the DMA clock with HSCROL | Large to match in full | `probe_*_hscrol_up`, `mid_hscrol_*` |
| 15 | AN0 in the horizontal blank changes 1.5 cycles early at a mode change | Not visible as far as known | Small | nearly all |

## Notes

**1. Bit 5.** Measured: with DMACTL changed from $22 to $02 the reference goes on with the playfield DMA of the current mode line, and only
fetches no new instructions. `antic.vhdl` stops both. Cause: the playfield requests are gated with `dmactl_delayed_enabled`.

**2. Left edge.** Measured: modes 2-5 and D-F are right. In 6-C the first pixels are the wrong ones, or are shifted, in each line, and the
rest of the line is right. Modes 8 and 9 are the worst. In wide
lines the last colour clock is also different now and then, in all kinds of modes. Cause: what is left in the shift register, and the phase of the shift clock, before the first byte is
loaded. The code has a TODO for this.

**3. VSCROL.** Measured: for the end of a scrolled region the reference takes a write up to cycle 108, and `antic.vhdl` up to 106. For the DLI
it is 7 and 5. Cause: `vscrol_delayed_reg`, and where the value is compared.

**4. The early HALT.** Measured: the reference pulls HALT low about 35 ns after PHI2 falls in the cycle *before* each DMA and refresh cycle. `antic.vhdl`
raises `dma_fetch_out` at the start of the DMA cycle. The same cycle is seen from software: a write to DMACTL, DLISTL, PMBASE or CHACTL in the cycle
just before a DMA is too late for the reference, but still changes that DMA in `antic.vhdl`.

So it is one change for both. `antic.vhdl` must decide a cycle earlier and then hold the decision, not only give out a signal earlier:

- Move the decisions a cycle forward: the `hcount` values of the missile, player and display list DMA, the taps of the DMA clock, and refresh, which
  depends on them.
- Add a register stage for the request, address, destination and refresh, about 25 flip-flops. HALT comes from before this stage.
- Increment the display list address when a byte is requested, not when it arrives. Else the second address byte is asked for before the first
  has counted.
- The character has to be out of the line buffer a cycle earlier. There is one to spare now, so it should fit but leaves none.
- Keep the timing of everything after the fetch, so that AN doesn't move.

Little logic, but it touches most of the DMA code at once. The scenes that are the same now are what makes this safe to try. It was not tried yet, so the list
may not be complete. `next_cycle_type`, which is a TODO, would come from the same place.

**7. NTSC.** Measured: the vertical sync starts at line 251 in the reference, and at 255 in `antic.vhdl`. PAL is at the same lines, and a few
colour clocks differ at its ends.

**9.** Measured: after such writes `antic.vhdl` still has a fetch left at the end of the line, and does it in cycle 0, where the missile DMA is.

**12. Light pen.** Measured: the reference stores the position when the input goes low. `antic.vhdl` follows it for as long as it is low. PENH is also 12 lower for the
same moment.

**14.** Measured: when the DMA clock isn't stopped and meets another DMA, the address in the reference is the OR of both, and the display list then reads rubbish.
`antic.vhdl` also goes wrong, in its own way. Most of the differences in these scenes come after the first one.

## The offset of AN

AN of `antic.vhdl` is one colour clock later than the reference, relative to the bus. `gtia.vhdl` takes its horizontal position from AN, so
players and playfield can't shift against each other. What could shift is where a 6502 write takes effect on the screen. The scope
measurements in `doc/gtia-prior-timing` were of a real 600XL, and include a colour write followed by a player's edge: 840 ns there, and 846 ns in the simulated core.
One colour clock is 282 ns. So the core as a whole is right, and GTIA makes up for it. AN should stay where it is, unless GTIA changes with it.

## To check on the real machine

- 6 is done: `PRINT PEEK(54287)` gives a steady 31 on Mark's real machine, as the reference does. To be changed in `antic.vhdl`.
- 1, 3, 5 and 8 can each be a small program.
- 2 can be seen on the screen.
- 4 in the cycle before a DMA needs exact timing, but the change of the address shows on the screen.

## Limits of the harness

- After a change from a narrow to a wider line, the line buffer has bytes that were never written. The simulations start with different ones, so those
  differences (addresses with X) mean nothing.
- CHBASE of $D4 makes the reference read its own registers. The scenes avoid it.
