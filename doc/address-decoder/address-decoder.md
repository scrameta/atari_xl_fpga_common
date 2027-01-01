# The memories and the address decoder

## Two levels

![The Atari and the firmware both go to each memory, and the firmware also to the Atari](masters.svg)

The masters go directly to each memory. The Atari is one of these masters: ANTIC, the 6502, their map, the chips and the PBI are all inside it. The firmware, which is the STM32 or the ZPU, is another. It can also be a master inside the Atari, where it sees what the 6502 sees.

| File in `rtl/a8core` | Does |
| --- | --- |
| [`memory_masters`](../../rtl/a8core/memory_masters.vhdl) | connects the masters and the memories. All boards use the same one |
| [`memory_share`](../../rtl/a8core/memory_share.vhdl) | one memory for several masters. There is one for each memory |
| [`firmware_port`](../../rtl/a8core/firmware_port.vhdl) | takes the firmware's access in registers, and asks in the window where its address is |
| [`firmware_address_pkg`](../../rtl/a8core/firmware_address_pkg.vhdl) | the windows, and the ZPU's addresses converted to them |
| [`memory_access_pkg`](../../rtl/a8core/memory_access_pkg.vhdl) | the record with which a master asks a memory |
| [`sdram_firmware_port`](../../rtl/components/sdram_firmware_port.vhdl) | the firmware's own port to the SDRAM controller |

What `memory_share` guarantees:

- The Atari goes straight through when the memory is free. Who has the memory is in a register, so its path only gets a multiplexer, and no clock more.
- An access is never interrupted. So the Atari waits for at most one access of the firmware, and only when both want the same memory.
- After each access of the firmware the Atari can go first. And a 6502 that asks all the time, as in turbo, can't keep the firmware out.

With `firmware_sdram_port=1` the firmware has its own port to the SDRAM controller instead, as on tonnere and the EclaireXL v3. It doesn't use the cache. After each write it tells the cache to forget that address, and only then the write is complete for the firmware.

Where a window has no memory an access is complete at once. What is read there has no meaning.

## The Atari

Every access of the 6502, ANTIC, another master and PokeyMAX's sample RAM goes through [`address_decoder`](../../rtl/a8core/address_decoder.vhdl). It decides three things: who is next, where the address is, and when the access is complete. VBXE reads its own memory directly, without the decoder.

It is in the middle of the core's longest paths, so it is arranged for few levels of logic.

## The blocks

![The masters at the top, the maps beside the arbiter, and the devices below](blocks.svg)

| File in `rtl/a8core` | Does | Registers |
| --- | --- | --- |
| [`address_decoder`](../../rtl/a8core/address_decoder.vhdl) | connects the blocks, and makes the requests and write enables | none |
| [`address_decoder_pkg`](../../rtl/a8core/address_decoder_pkg.vhdl) | types (`access_t`, `memory_map_t`), names of the RAM sizes, and where all is in SDRAM | |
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
- **`access_t`** is an access: who, address, place, data, and write or read. It is always one byte.

## Who is next

![ANTIC has its own map. The others share one, after the choice between them](choice.svg)

1. ANTIC
2. DMA, which is any other master, such as the firmware
3. the 6502 and the sample RAM, in turns

`ANTIC_FETCH` is the last signal to arrive. So ANTIC has its own map, and the next access of the others is also decoded already. `ANTIC_FETCH` then only drives the last multiplexer.

The firmware's accesses come from the registers of `firmware_port`. This costs it one clock, and keeps its address out of the long paths.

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

![The Atari's 64K, the firmware's windows and the SDRAM](maps.svg)

`internal_ram` says how much RAM the board has at `RAM_ADDR`, in bytes. RAM banks above that are in SDRAM at the same address. `ram_address_width` is the width of `RAM_ADDR`.

| Board | `internal_ram` | At `RAM_ADDR` |
| --- | --- | --- |
| EclaireXL | 64K or 128K, by version | base RAM, and the first banks with 128K, in block RAM |
| tonnere | 2MB | all RAM up to the 1088K settings, in SRAM |
| others with SDRAM only | 0 | nothing |

The SDRAM addresses are in one table, `sdram_layout` in `address_decoder_pkg`, with a version for 8MB, 1MB and 512K (`low_memory` 0, 1 and 2). The firmware puts the OS, BASIC, cartridges and freezer there, so it has to agree with this table.

The firmware's windows are the same for all boards. The STM32 has enough address bits for them. The ZPU only has 24, so `zpu_address` converts its addresses and its firmware doesn't need to know. SRAM1 on tonnere is VBXE's. It has a window but isn't connected: a use could be screenshots, or to clear it at a cold reset.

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

**A new master to the memories**
1. In `memory_masters`, make its `memory_request_t` for each memory it needs.
2. Put it in the `_others` array of those memories, and raise `others_count`. The lowest number goes first.
3. If it needs the SDRAM at full speed, give it its own port of `sdram_multiport` instead. If it writes there, the cache must forget those addresses.

**A new master inside the Atari,** as another CPU
1. If it takes the place of the 6502, it can use the 6502's port of `address_decoder`.
2. Otherwise add a `by_` bit to `access_t`, and give it a place in the arbiter: `next_`, `start_`, `running_` and its ready.
3. If it is fast or its request is late, give it its own map. If a clock more doesn't matter, put registers in front as `firmware_port` does.

**A new RAM size:** add its name to `address_decoder_pkg` and its bank to `ram_banks`.

Then look at the longest path again. The choice of the master should stay the last step.

## Tests

| Test in `rtl/a8core` | Checks | Takes |
| --- | --- | --- |
| [`tb_address_decoder`](../../rtl/a8core/tb_address_decoder/run.sh) | random accesses with the settings of all boards, with `memory_masters`, against the decoder before it was split | 1 minute |
| [`tb_memory_masters`](../../rtl/a8core/tb_memory_masters/run.sh) | the Atari and the firmware at the same time on all memories, with the real SDRAM controllers and the cache: the data, and how long the Atari waits | 1 minute |
| [`tb_pbi_regions`](../../rtl/a8core/tb_pbi_regions/run.sh) | the whole core with the real bus | about 10 minutes, with `GHDL=ghdl-gcc FLAGS=-Wc,-O1` |
| [`tb_vbxe`](../../rtl/a8core/tb_vbxe/run.sh) | the whole core with VBXE and MEMAC | the same |
| [`tb_pokeymax_atari`](../../rtl/a8core/tb_pokeymax_atari/run.sh) | PokeyMAX and its sample RAM through the decoder | 5 minutes |

`tb_address_decoder` only works as long as both behave the same. A change of behaviour needs its own exception there.
