# Which lines have vertical sync?

`vsync-lines.xex` finds the lines in which ANTIC sends vertical sync, on a real machine and without a scope. It is for an NTSC ANTIC:
the decap version has the sync in lines 251 to 253, and `antic.vhdl` had it in 255 to 257 before PR 33. It works on PAL too, where
both have 275 to 277.

## Running it

Needs an Atari 400, 800, XL or XE with a GTIA, and 32K or more. Load the xex in any way. It takes some 2 seconds, and the picture may shake.
Then it shows what ANTIC sends in each line, and the result:

| Last line but two | Meaning |
|---|---|
| `VERTICAL SYNC IS IN LINES 251 TO 253` | As the decap version, and `antic.vhdl` now |
| `VERTICAL SYNC IS IN LINES 255 TO 257` | As `antic.vhdl` before |
| `NO CLEAR RESULT` | A CTIA, an emulator without the hires bug, or something not thought of. The numbers at the right are the collisions |

Emulators only show what their authors knew, so it has to be a real machine.

## How it works

When the last display list instruction is a hires one, ANTIC keeps the picture on in the vertical blank for as long as DMACTL has a
playfield width. GTIA then gets AN=111 in the blank lines, and 101 in the vertical sync lines. In GTIA mode 10 these are COLPF3 and
COLPF1, so the collisions of a player tell them apart: 8 is a blank line and 2 is a sync line. Each frame does this in one line only, and
each line gets 8 frames. The two numbers are the collisions seen in any of the 8, and in all of them.

## What was checked

In simulation only, with a 6502, `gtia.vhdl` and the program as it is here, or with one frame for each line:

| ANTIC | Result |
|---|---|
| Decap version, NTSC | 251 to 253 |
| Decap version, PAL | 275 to 277 |
| `antic.vhdl`, NTSC | 251 to 253 |
| `antic.vhdl`, NTSC, with the sync moved back to 255 | 255 to 257 |
| `antic.vhdl`, PAL | 275 to 277 |

The GTIA from the die (`rtl/a8core/tb_gtia_die`) gives the same collisions as `gtia.vhdl` for the decap version's AN in all 14 NTSC lines.

## What is known already

The [Altirra Hardware Reference Manual](https://www.virtualdub.org/downloads/Altirra%20Hardware%20Reference%20Manual.pdf) gives lines 251-253
for NTSC and 275-277 for PAL. Its figure 14 is a scope capture of a real NTSC machine, with line 247 in hires. AN1 goes low for the sync
after three more lines, which is line 251.
