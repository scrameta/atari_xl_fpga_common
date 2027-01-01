# Measuring the 6581's envelope DAC

`amplitudeModulator.vhdl` makes the 6581's envelope and waveform DACs uneven. How uneven depends on one
number, the 2R/R ratio of their resistor ladders, and the sources disagree about it:

| Source | 2R/R | |
|---|---|---|
| [Decap](https://github.com/libsidplayfp/SID_schematics/wiki/6581-DACs) | 2.02 | From the resistor shapes of a 6581R2. The schematic says its values "probably contain errors". |
| reSID, reSIDfp, MiSTer | 2.20 | Chosen to fit the output. reSIDfp notes that the schematics say otherwise. |

We use 2.20. A real 6581 can settle it.

## What to measure

The size of a steady tone at envelope level 127, and again at 128. Every bit of the DAC changes between the
two, so this is where the ratio shows most. Only the change matters, not the volts:

| 2R/R | 63 to 64 | 127 to 128 | 191 to 192 |
|---|---|---|---|
| 2.00 | 0.0% | 0.0% | 0.0% |
| 2.02 (decap) | -0.6% | **-0.7%** | -0.2% |
| 2.05 | -1.6% | -1.6% | -0.5% |
| 2.10 | -3.1% | -3.2% | -1.1% |
| 2.15 | -4.6% | -4.7% | -1.6% |
| 2.20 (ours) | -6.1% | **-6.1%** | -2.2% |

So at 2.20 level 128 is clearly quieter than 127 (0.55dB), and at 2.02 you can hardly measure it (0.06dB).
An even DAC with its end resistor, as in the 8580, goes up by 0.8%.

The chip's amplifiers bend this by up to about 1%, so take the three steps together, or use the sweep below.

## The program

`envstep.c` plays a 1kHz pulse on voice 3 and stops its envelope at any level. It needs a C64 with a 6581 at $D400.

    cl65 -t c64 -O -o envstep.prg envstep.c

| Key | |
|---|---|
| 1, 2 | level 127, 128 |
| 3, 4 | level 63, 64 |
| 5, 6 | level 191, 192 |
| 0, 9 | level 0, 255 |
| + - | next, previous level |
| a | this level and the one above, a second each |
| s | sweep all 256 levels, 32ms each |
| q | quit |

The screen shows the level asked for and the level read back from ENV3. If it says MOVED, pick the level again.

## How to measure it

Use the C64's audio output. Turn off any automatic gain, loudness or noise reduction in whatever records it.

**With a scope or an AC voltmeter:** note the reading at 127 (key 1) and 128 (key 2), then 100 * (b/a - 1).
Go back and forth a few times, or use `a`, so that drift doesn't matter. Do the same for 63/64 and 191/192.

**With a sound card (better, it uses all the levels):**

1. Press 9 and set the recording level so that it doesn't clip. That is the loudest it gets.
2. Record, press s and wait for the tone to come back.
3. Save as an uncompressed .wav and run `python3 sweep.py recording.wav`.

It prints the three steps and the ratio that fits best.

Please also note the chip's marking (6581, 6581R3, 6581R4AR...) and date code, as they may differ. Several chips
would be better than one.

## What this doesn't measure

The pulse only uses the waveform DAC's two end values, so its steps play no part. That ladder is drawn the same
way and both sources give it the same ratio as the envelope's, so we assume the answer holds for it too.

## Checked so far

In VICE 3.8 (x64sc, reSID), not on a real C64. Levels hold for 40 seconds without moving. `sweep.py` finds
2.21 for its 6581, which is built with 2.20, and 2.02 for its 8580, which is even (2.00).

## When there is an answer

Near 2.20: nothing to do. Near 2.02: the DACs are as good as even, so take `wave_dac` and `envelope_dac` out of
`amplitudeModulator.vhdl`, which saves about 45 LEs a SID. In between: work the two tables out again.
