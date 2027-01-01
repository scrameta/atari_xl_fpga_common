# The address decoder

Every access of the 6502, ANTIC, the firmware and PokeyMAX's sample RAM goes through [`address_decoder`](../../rtl/a8core/address_decoder.vhdl). It decides three things: who is next, where the address is, and when the access is complete. VBXE reads its own memory directly, without the decoder.

It is in the middle of the core's longest paths, so it is arranged for few levels of logic.

## The blocks

![The masters at the top, the maps beside the arbiter, and the devices below](blocks.svg)

| File in `rtl/a8core` | Does | Registers |
| --- | --- | --- |
| [`address_decoder`](../../rtl/a8core/address_decoder.vhdl) | connects the blocks, and makes the requests and write enables | none |
| [`address_decoder_pkg`](../../rtl/a8core/address_decoder_pkg.vhdl) | types (`access_t`, `memory_map_t`), names of the RAM sizes, and where all is in SDRAM | |
| [`dma_request`](../../rtl/a8core/dma_request.vhdl) | takes the firmware's access, and decodes it with [`firmware_map`](../../rtl/a8core/firmware_map.vhdl) | the access |
| [`memory_arbiter`](../../rtl/a8core/memory_arbiter.vhdl) | who is next, and until when | the access in progress |
| [`atari_map`](../../rtl/a8core/atari_map.vhdl) | where an address of the XL/XE or 800 is, on the original MMU's equations ([`mmu`](../../rtl/a8core/mmu.vhdl)) | none |
| [`atari5200_map`](../../rtl/a8core/atari5200_map.vhdl) | the same for the 5200, in its place | none |
| [`ram_banks`](../../rtl/a8core/ram_banks.vhdl) | which 16K bank is at `$4000` | Axlon bank, BASIC |
| [`freezer_area`](../../rtl/a8core/freezer_area.vhdl) | is this address the freezer's now? | none |
| [`pbi_cycles`](../../rtl/a8core/pbi_cycles.vhdl) | which accesses are on the real bus, with [`pbi_area`](../../rtl/a8core/pbi_area.vhdl) | what the bus did |
| [`sdram_address`](../../rtl/a8core/sdram_address.vhdl) | the address in SDRAM | none |
| [`memory_data_select`](../../rtl/a8core/memory_data_select.vhdl) | the data, and when it is complete | last data on the bus |
| [`vbxe_hide`](../../rtl/a8core/vbxe_hide.vhdl) | hides VBXE's memory while the firmware's menu is open | hidden or not |
| [`cart_logic`](../../rtl/a8core/cart_logic.vhd), [`freezer_logic`](../../rtl/a8core/freezer_logic.vhd) | emulated cartridges and the freezer, by Matthias Reichl | their banks and state |

Two records go between them:

- **`memory_map_t`** is a place. It has one bit for each device, such as `ram`, `sdram` or `gtia`, and the upper address bits in that memory. There is no encoding, so a request or write enable is only a few gates from it.
- **`access_t`** is an access: who, address, place, data, write or read, and width.

## Who is next

![ANTIC has its own map. The others share one, after the choice between them](choice.svg)

1. ANTIC
2. DMA, which is the firmware
3. the 6502 and the sample RAM, in turns

`ANTIC_FETCH` is the last signal to arrive. So ANTIC has its own map, and the next access of the others is also decoded already. `ANTIC_FETCH` then only drives the last multiplexer.

DMA goes through registers first. This costs the firmware one clock when the memory is free, and keeps its address out of the long paths.

Two rules for the sample RAM: it is only there with `low_memory=0`, and `SAMPLE_RAM_URGENT` stops new accesses of the 6502 until it is 0 again.

## One access

![Waveforms of four accesses](access.svg)

The waveforms are from a simulation in which the SDRAM takes 3 clocks.

- There is one access at a time, and nobody can interrupt it. A master keeps its request, address and data until its `MEMORY_READY`.
- A request to a memory is one clock. Its address and data stay until it is complete.
- While an access is in progress the arbiter holds it in `access_reg`, with its place. So a write to PORTB can't move it to another bank halfway.
- GTIA, ANTIC, PIA and VBXE's registers are complete at once. PokeyMAX takes longer, so it has a request and complete as the memories do.

Some devices can take an access away from where the map put it. In `memory_data_select` this is the order:

1. the freezer, which the maps know about already
2. the real bus
3. VBXE's MEMAC window, if the map says RAM and VBXE answers with `memac_check` in the same clock
4. the place from the map

## Where things are

![The Atari's 64K, the firmware's 16MB and the SDRAM](maps.svg)

`internal_ram` says how much RAM the board has at `RAM_ADDR`, in bytes. RAM banks above that are in SDRAM at the same address. `ram_address_width` is the width of `RAM_ADDR`.

| Board | `internal_ram` | At `RAM_ADDR` |
| --- | --- | --- |
| EclaireXL | 64K or 128K, by version | base RAM, and the first banks with 128K, in block RAM |
| tonnere | 2MB | all RAM up to the 1088K settings, in SRAM |
| others with SDRAM only | 0 | nothing |

The SDRAM addresses are in one table, `sdram_layout` in `address_decoder_pkg`, with a version for 8MB, 1MB and 512K (`low_memory` 0, 1 and 2). The firmware puts the OS, BASIC, cartridges and freezer there, so it has to agree with this table.

Firmware accesses to `040000` to `1FFFFF` are never complete, so they stop everything.

## The PBI and cartridge port

There are two ways to use the real bus:

- **`PBI_REGIONS=0`:** the board says with `PBI_TAKEOVER` that an access is on the bus.
- **`PBI_REGIONS=1`:** only addresses in the regions of `pbi_area` go to the bus, so the rest runs at full speed.

![A bus cycle that is answered, and one that isn't](pbi.svg)

With regions, the 6502 waits until a bus cycle can start. If nothing answers, the same access is done again in the core. A write is done in both.

ANTIC can't wait for that. `pbi_cycles` starts its bus cycle as soon as `PBI_WINDOW` allows, even when another access is still in the memory, and the arbiter joins when that is finished.

## To change it

**A new chip or memory**
1. Add a bit to `memory_map_t`.
2. Set it in `atari_map`, and set `instant` if it is always complete at once.
3. Make its request or write enable in `address_decoder`.
4. Add its data, and its complete if it has one, to `memory_data_select`.

**A new master**
1. Add a `by_` bit to `access_t`.
2. Give it a place in the arbiter: `next_`, `start_`, `running_` and its ready.
3. If it is fast or its request is late, give it its own map. If a clock more doesn't matter, put registers in front as `dma_request` does.

**A new RAM size:** add its name to `address_decoder_pkg` and its bank to `ram_banks`.

Then look at the longest path again. The choice of the master should stay the last step.

## Tests

| Test in `rtl/a8core` | Checks | Takes |
| --- | --- | --- |
| [`tb_address_decoder`](../../rtl/a8core/tb_address_decoder/run.sh) | random accesses with the settings of all boards, against the decoder before it was split | 1 minute |
| [`tb_pbi_regions`](../../rtl/a8core/tb_pbi_regions/run.sh) | the whole core with the real bus | about 10 minutes, with `GHDL=ghdl-gcc FLAGS=-Wc,-O1` |
| [`tb_vbxe`](../../rtl/a8core/tb_vbxe/run.sh) | the whole core with VBXE and MEMAC | the same |
| [`tb_pokeymax_atari`](../../rtl/a8core/tb_pokeymax_atari/run.sh) | PokeyMAX and its sample RAM through the decoder | 5 minutes |

`tb_address_decoder` only works as long as both behave the same. A change of behaviour needs its own exception there.
