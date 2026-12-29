# VBXE and PokeyMAX samples torture test

An Atari program (XEX) that keeps VBXE and PokeyMAX's sample engine busy at the same time and checks the results of both, to test
the shared SDRAM on the board. It needs VBXE (FX core) at $D640 and PokeyMAX with samples and 64KB of sample RAM. No OS calls after
the start; BASIC on or off makes no difference.

Load it and leave it running, at 1x and at the turbo speeds. The top of the screen has a line for each test:

| Test | Checks |
|---|---|
| 1 SAMPLES | Four channels play. The program reads back the bytes that play: channels 1 and 2 count up, 3 and 4 (a new byte every 13 and 17 cycles) have marked data. |
| 2 ADPCM | Now and then channel 1 plays ADPCM. The decoded values must be those of the first time, before VBXE was on. |
| 3 SAMP.RAM | The 6502 writes and reads $A000-$FFFF of the sample RAM, and reads the data that is playing. |
| 4 PICTURE | The overlay, 336 pixels with a colour map read for each line, and text. A wrong pixel sets VBXE's collision register. |
| 5 BLITTER | Copies in three ways, compared with XOR and the collision code. |
| 6 MEMAC | The 6502 writes and reads $70000-$7FFFF of VBXE's memory. |
| 7 RAM | The same for $4000-$7FFF and, if they are there, the four 130XE banks. |

`ROUNDS` must keep counting and `ERRS` must stay 0000. The background goes red at the first error. `AT`, `OK` and `GOT` are the first
error of the test: address, expected and found. For SAMPLES the address is the channel (0-3), for ADPCM the number of the value, for
BLITTER the list (0-2), for MEMAC the last four digits. All in hex. Tests 3, 6 and 7 check data one whole round after it was written, so it comes
from the SDRAM and not from the cache.

Below that: coloured stripes, then the text of the overlay and at the bottom a line that ANTIC reads from VBXE's memory. **Red in the stripes
or in the overlay's text is a wrong pixel.** The program can't check ANTIC's line, but it must stand still.

Keys: **1** to **7** turn each test off and on, to find out which combination gives an error. **S**: sound. **START**: clear the counters.

## Build and test

    ./build.sh                          # vbxe_torture.xex. Needs ca65 and ld65 of cc65
    ./model.py vbxe_torture.xex         # quick, needs py65: no errors on good hardware, and each test sees a fault put in for it
    ../../rtl/a8core/tb_vbxe_sdram/run.sh torture    # a smaller version on the real VHDL with the SDRAM controller

`-D SIM=1` makes that smaller version, a 16KB ROM.
