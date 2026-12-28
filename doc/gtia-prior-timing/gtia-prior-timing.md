# GTIA PRIOR timing: hardware measurements

Measured 2026-12-28.

On a PAL 600XL with stock GTIA, ANTIC and 6502, leaving a GTIA mode mid-line gives **three dark colour clocks and no repeated pixel**. In the core that is `PRIOR_EARLY=1` and `PRIOR_HOLD=0`.

This is one machine. The Altirra Hardware Reference Manual (section 6.10) says the repeated pixel appears on some systems and not on others.

## Machine and setup

- **Machine:** Atari 600XL, PAL, composite video to a CRT.
- **Chips:** stock GTIA and 6502 throughout. An aftermarket ANTIC was fitted at first, then swapped for a stock one. Each result below says which.
- **Scope:** Siglent SDS 1104X-E, 100 MHz, 10X probe setting, DC coupled.
- **Colour clock:** 282 ns. The scope read OSC as 3.54686 MHz.
- **Test program:** `acp.xex`, the Atari Control Picture. It leaves GTIA mode 9 at the right end of its colour block, just after the brightest column (F).

Values marked "by eye" were read from photos of the scope screen, not with cursors.

## LUM1 and LUM3 at the end of the colour block

Stock ANTIC. LUM3 drops at the end of column F and stays low for three colour clocks, and LUM1 never pulses in that gap.

![LUM3 low for three colour clocks, then one pulse, with LUM1 flat low](lum1-lum3-stock-antic.jpg)

| Channel | Signal | Colour on screen |
|---|---|---|
| 1 | GTIA LUM1 | Yellow |
| 2 | CSYNC, probe ground not connected, so noisy | Pink |
| 3 | GTIA LUM3 | Blue |

The scope was at 100 ns and 1 V per division, with a falling slope trigger on CSYNC and a 14.2 us delay. Because CSYNC was noisy, the exact scan line is unknown.

| LUM3 low time | Value |
|---|---|
| Read at the scope | About 900 ns |
| Read from the photo at mid level, by eye | About 840 ns |
| Expected with `PRIOR_EARLY=1`, 3 colour clocks | 846 ns |
| Expected with `PRIOR_EARLY=0`, 2 colour clocks | 564 ns |

Both readings are closest to three clocks. LUM3 rises more slowly than it falls, so the reading depends on the level used.

A repeated pixel (`PRIOR_HOLD=1`) would show as a 282 ns pulse on LUM1 inside the gap. In the simulated core, 125 of the block's 128 lines show that pulse when the repeat is turned on, so an unlucky line is an unlikely explanation.

## Colour register, PRIOR bit 5 and entering mode 11

Stock GTIA and 6502, with the stock ANTIC. All four LUM3 widths match the simulated core with `PRIOR_EARLY=1`, so its colour register and bit 5 timing need no change.

The test program `colour-timing.xex` draws the same thing on every scan line. The background goes dark, a two-player block starts at a fixed position, PRIOR bit 5 is cleared inside it, the block ends, and mode 11 turns the background black. The player edges don't depend on when the writes happen, so they act as a ruler.

![LUM1 and LUM3 together, showing all four widths at 500 ns per division](colour-timing-overview.jpg)

| LUM3 after the long high stretch | What it tests | Read at the scope | Read from the photo | Simulated core | From the Altirra manual |
|---|---|---|---|---|---|
| Low | Colour register write | 800 to 900 ns | About 840 ns | 846 ns (3 clocks) | 1410 ns (5) |
| High | PRIOR bit 5 write | 1500 to 1600 ns | About 1660 ns | 1692 ns (6) | 1128 ns (4) |
| Low | Bit 5 write to block end | | About 2830 ns | 2819 ns (10) | 3383 ns (12) |
| High | Entering mode 11 | | About 1480 ns | 1410 ns (5) | Not given for a blank background |

The photo values are corrected for the camera angle using the scope's grid. The last edge is close to the edge of the screen, so its value is the least certain. With `PRIOR_EARLY=0` the core gives 1692 ns there, and the falling edge would have been off the screen.

![First low stretch at 100 ns per division](colour-timing-first-low.jpg)

![First high stretch at 200 ns per division](colour-timing-first-high.jpg)

The manual (section 6.10) puts colour register writes on screen after 1 colour clock and bit 5 after 2. This machine takes 3 and 4. Both differ by two colour clocks, which is one CPU cycle, so the manual may count the write one cycle differently there. That is a guess. Its figure for the GTIA mode bits, mainly 4 clocks, agrees with the core.

## PHI2 against OSC

With stock chips, PHI2 falls steadily about 10 ns before OSC falls. This matters because PHI2 loads the PRIOR register, while OSC clocks the pixel logic it feeds.

| ANTIC | Trigger | PHI2 falls before OSC, by eye | Steadiness |
|---|---|---|---|
| Aftermarket | OSC rising, 2.68 V | About 5 to 10 ns | Usually. The order was sometimes seen reversed |
| Stock | PHI2 falling, 1.37 V | About 10 ns at the trigger level | PHI2 first, with little jitter |

OSC was on channel 1 (yellow) and PHI2 on channel 3 (blue), at 50 ns and 500 mV per division. OSC has a slow tail, so the gap looks wider lower down the edge.

The ANTIC and the trigger changed together, so the reversed order can't be pinned on either. OSC runs at twice the rate of PHI2, so triggering on OSC lands on both halves of the PHI2 cycle.

Stock ANTIC:

![PHI2 falling just before OSC, stock ANTIC](phi2-osc-stock-antic.jpg)

Aftermarket ANTIC:

![PHI2 falling just before OSC, aftermarket ANTIC](phi2-osc-aftermarket-antic.jpg)

## Screen photos

Close-ups of the same edge on the CRT agree that there is no visible repeat, but composite blur makes them weaker evidence than the scope. The gap from column F to the white frame measures about 2.5 colour clocks with the aftermarket ANTIC, and about 2.6 in a later close-up assumed to be with the stock one.

## Not measured yet

- **PRIOR bits 0 to 4.** Only bit 5 was tested.
- **Entering modes 9 and 10, and leaving modes 10 and 11.** The captures cover leaving mode 9 and entering mode 11 over a blank background.
- **Other machines.** No NTSC machine or second PAL machine has been measured.
- **LUM1 and LUM3 with the aftermarket ANTIC.**
