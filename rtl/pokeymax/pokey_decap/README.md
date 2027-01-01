# POKEY reference model from the die

The real chip's logic, gate by gate, for simulation only. It is there to compare
`../pokey/pokey.vhdl` against. It uses latches, charge on nodes and `after` delays,
so it does not synthesise.

Source: "ATARI Pokey reconstructed schematics" v1.3 by Jorge Cwik (ijor), which he
reverse engineered from the die. The PDF is not in this repository.

| File | Contents |
| --- | --- |
| `pokey_decap.vhdl` | The chip at its pins, with the clock generator and the precharged read bus |
| `pokey_decap_sheet1.vhdl` | Data bus, address decoder |
| `pokey_decap_sheet2.vhdl` | Keyboard, IRQ, SKCTL, SKSTAT |
| `pokey_decap_sheet3.vhdl` | Pots, 15 kHz and 64 kHz dividers |
| `pokey_decap_sheet4.vhdl` | Polynomial counters, timers, audio |
| `pokey_decap_sheet5.vhdl` | Serial port |
| `pokey_decap_cells.vhdl` | The schematic's numbered cells, written by hand |
| `pokey_decap_pkg.vhdl` | Gate and pass transistor primitives |
| `extract/` | The scripts that made the sheets from the PDF's vector data |

Test: `../tb_pokey_decap/run.sh`. Comparison with `pokey.vhdl`: `../tb_pokey_lockstep`. To make the sheets again:
`extract/regenerate.sh PokeyReSchem-13.pdf`. Do not edit them by hand.

## Reading the sheets

- Each gate has a comment with where it is drawn, in PDF points. A net without a name
  on the schematic is `n_x_y` after the gate that drives it, or has a name from `extract/gen.py`.
- `dyn_not(s01, a or b, y)` is a gate drawn with a 1 inside: inputs clocked by phase 1.
  `s01` is high while PHI2 is low, `s02` while it is high. An input with an X on the
  drawing is not clocked.
- The second inverters that only strengthen a pull-up ("super buffers") are left out.

## Where the drawing had to be interpreted

- The circle where Phi2B crosses each data line (sheet 1) is a pass transistor. The same
  symbol in the decoder and the PLAs is a transistor to ground, but this line has no pull-up,
  and writes only work this way: the strobe comes after PHI2 falls, with the data held.
- nLd on the left of SERIN (to setSdiCompl) and nLd on its right are one net, through the cells.
- Delays are 1 ns a gate, not measured. They only set the order of events.
- All nodes start at a fixed value. The real chip starts at random.
- The AUD pin is four 4-bit levels, one for each channel. The analogue sum is not modelled.
- Cwik's three unused flops and the disconnected keyboard feedback are not in.
