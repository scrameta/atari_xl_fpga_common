# The GTIA core against the GTIA's die

`gtia_die.vhdl` and `gtia_die_player.vhdl` are the NTSC GTIA's die in VHDL, for simulation. They were written from Jorge Cwik's
"ATARI NTSC Gtia reconstructed schematics" 1.0, which he reverse engineered from the chip's die. `./run.sh` gives the core and the
die the same AN, register writes and DMA, and counts the half colour clocks where the two pictures differ. `./run.sh "midline GRAF" -v`
lists them for one scenario.

## AN comes one colour clock earlier in the real machine

The die shows the widths that were measured on the 600XL only when AN comes one colour clock earlier against PHI2 than the core's ANTIC gave
it. So the core's ANTIC and GTIA were both one clock out, and that cancelled. `gtia.vhdl` now delays AN by that colour clock (`an_delay`), and it
needs an ANTIC that gives AN when the chip does. That takes PHI2's fall as the core's `enable_179`.

| LUM3 in `colour-timing.xex`, colour clocks | | | | |
|---|---|---|---|---|
| Measured on the 600XL, [doc/gtia-prior-timing](../../../doc/gtia-prior-timing/gtia-prior-timing.md) | 3 | 6 | 10 | 5 |
| Core, real AN | 3 | 6 | 10 | 5 |
| Die, real AN | 3 | 6 | 10 | 5 |
| Core, AN one clock later (`-early=0`) | 4 | 5 | 11 | 4 |
| Die, AN one clock later (`-early=0`) | 5 | 4 | 12 | 3 |

## Same as the die

Players, missiles, HPOS, SIZE, GRAF, colours, PRIOR bits 0 to 5, hires, steady modes 9 to 11, PM DMA with VDELAY, collisions, HITCLR, the
picture around vertical sync.

These were different, and the core was changed to do what the die does:

- GRAFP0-3 and GRAFM writes took effect 3 colour clocks too early.
- HITCLR cleared the collisions once, at the start of the write's cycle. The die holds them clear until PHI2 rises in the next cycle.
- Mode 9, fifth player over a player: the pixel's luminance was ORed in. The die doesn't when there is a player.
- Mode 11, fifth player over a pixel of 0: COLPF3's luminance was kept. On the die it is 0, like the background's.
- The first colour clock of vertical sync was the background colour. It is black.

## Different

| What | Core | Die |
|---|---|---|
| Entering modes 9 to 11 in a line | | one or two clocks show a mix of both modes |
| Leaving modes 9 and 11 in a line | `PRIOR_HOLD` | see below |
| First DMA of a line in cycle 8, GRACTL on, no missile DMA | not taken for the missiles | taken |
| CSYNC | 2 clocks earlier against the picture, and the first broad pulse 6 | |
| Burst | 9 clocks | 12 clocks, from the end of sync. NTSC |

## The repeated pixel is a race

PHI2 falls about 10 ns before OSC. The new PRIOR then races the end of the clock phase F02. If it is late the last playfield pixel
is repeated on leaving modes 9 and 11 (`PRIOR_HOLD=1`), and if it is early it isn't (`PRIOR_HOLD=0`, as on the 600XL). That would explain
why machines differ. The schematics have no delays, so the model has one for all registers, `write_delay`. With it early, PRIOR
bits 0 to 5 and SIZE are a clock earlier too, which the 600XL didn't show for bit 5. One delay can't match all of the 600XL.

## Not covered

The PAL GTIA's die, the chroma delay line, and reads of TRIG, CONSOL and PAL.
