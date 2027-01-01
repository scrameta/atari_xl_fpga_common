# Multi-bank SDRAM controller: design and first results

Written 2026-12-29.

In simulation the 6502 runs at about 15x from SDRAM with the new controller and an 8KB cache, against about 4x today. It has been built for EclaireXL v3, where it meets timing inside the FPGA and passes XRAM21 at 1x and 32x.

## Results

The same compiled C program (sieve, copies, sorting, text) in turbo, on the core's own 6502, address decoder and Antic refresh, with the screen off:

| Program and data in | 6502 speed |
| --- | --- |
| SDRAM, today's controller | 3.8x |
| SDRAM, new, 256 byte cache | 10.9x |
| SDRAM, new, 2KB cache | 14.5x |
| SDRAM, new, 8KB cache | 14.8x |
| Block RAM | 15.5x |

With made-up VBXE and sample traffic running at the same time, the 8KB version still reached 14.8x. That traffic was a 16 byte picture burst every 21 clocks, a sample read every 16, and a blitter doing about 7 separate accesses per Atari cycle.

| Read, in core clocks from request to data | Today | New |
| --- | --- | --- |
| In the cache | 8 | 1 |
| Not in the cache, row already open | 8 | 6 |
| Not in the cache, another row open in that bank | 8 | 9 |
| Then each further 4 bytes | 8 | 1 |

With all four ports asking at random, 81% of core clocks moved 4 bytes. The "today" figure of 8 is for `sdram_statemachine`, also measured in simulation.

The speeds come from [`tb_sdram_speed`](../../rtl/a8core/tb_sdram_speed/run.sh), and the random traffic from [`tb_sdram`](../../rtl/components/tb_sdram/run.sh).

## No missed cycles at 1x

In simulation, no 6502 or Antic cycle is missed at normal speed. Over one PAL frame with the screen on, all 33,366 accesses had the same cycle, address and data as with block RAM. An Atari cycle is 32 core clocks:

| Memory | Slowest access complete, in clock of 32 |
| --- | --- |
| Block RAM | 2 |
| SDRAM, today's controller | 8 |
| SDRAM, new, 8KB cache | 13 |
| Same, with the other ports busy | 15 |
| Same, with only a 64 byte cache | 16 |

In turbo this has not been checked for Antic.

## How it works

![The Atari goes through one cache to port 0, and the others have their own ports](block-diagram.svg)

This is the EclaireXL v3 with VBXE. Without VBXE, and on tonnere where VBXE has its own SRAM, there are only the ports for the cache, the samples and the firmware. The 6502 reaches VBXE's memory (MEMAC) through port 0, beside the cache.

**The controller** ([`sdram_multiport.vhdl`](../../rtl/components/sdram_multiport.vhdl)) has several ports and keeps one row open in each of the 4 banks. It still runs the SDRAM at exactly 2x the core clock, but decides everything on the core clock. Each core clock has room for two SDRAM commands:

- **First half:** a read or write. The SDRAM burst length stays 2, so 32 bits take exactly one core clock and a new one can start in every clock.
- **Second half:** opening or closing a row in another bank while that data flows. This is the interleaving.

This is also how low latency and high bandwidth mix. A long burst is a run of 32-bit words, and the controller picks the port again for each word. The 6502 gets in between two words of a VBXE burst rather than waiting for its end. The Atari's port always goes first. Among the others, a port that has waited too long goes first.

Its parts are separate entities:

| Entity | What it is |
| --- | --- |
| `sdram_port` | For each port: the request being done, the next one, and how long it has waited |
| `sdram_bank` | For each bank: its open row, and three `sdram_timer` for the waits |
| `sdram_arbiter` | Two priority encoders, no registers: one picks the read or write, one the row to open or close. `sdram_or_before` keeps them shallow. While a port has waited too long, only that one and the Atari's are served |
| `sdram_refresh` | Counts the refreshes due and says when to do one |
| `sdram_init` | The start-up sequence |
| `sdram_pins` | The registers on the SDRAM clock |

**The cache** ([`sdram_cache.vhdl`](../../rtl/components/sdram_cache.vhdl)) sits between the address decoder and port 0, with the same signals as `sdram_statemachine`. It is 8KB, direct mapped, with 16 byte lines.

- A hit answers in the next clock, like block RAM.
- A miss fetches the wanted word first. The 6502 carries on while the rest of the line arrives behind it.
- Writes go straight to SDRAM, and the 6502 does not wait for them unless the write before is still queued.
- Antic and the 6502 both go through it. The firmware has a port of its own, and the cache forgets what the firmware writes, so they all see the same data.

**Refresh** still uses Antic's refresh cycles, when the 6502 is stopped anyway. If those are not enough it uses idle time or makes the other ports wait. It only makes the Atari wait when 12 are overdue.

**Today's refresh is slower than the datasheet asks.** The counter in `sdram_statemachine` allows at most one refresh each 2048 SDRAM clocks, about 17.8 µs. A 32MB chip needs one each 7.8 µs ([K4S561632E](https://www.fdi.ucm.es/profesor/mendias/DAS-ise-spartan/docs/k4s561632e.pdf): 8192 in 64 ms). In a PAL frame at 1x it did 49 per ms, where 128 are needed. Antic is not the limit: it offered 131 refresh cycles per ms. The counter suits the DE1's chip, which has 4096 rows and needs 64 per ms. Boards can still work, as chips usually hold data much longer than specified, but it is outside the datasheet. The new controller did 129.

## The rules in detail

Everything in this section is in the RTL. A core clock is 17.4 ns, and an Atari cycle is 32 of them.

### The cache

It is one cache for everything the address decoder sends to SDRAM: 6502 code and data, and Antic's DMA.

| Property | Choice |
| --- | --- |
| Kind | Direct mapped: each address has one possible place |
| Size | 8KB, 512 lines of 16 bytes (a generic sets the size) |
| Address | The SDRAM address, after bank switching, so switching banks needs no flush |
| Write to a cached line | Updates the cache and the SDRAM (write through) |
| Write to any other line | SDRAM only (no allocate) |
| Read miss | Fetches 16 bytes, the wanted word first |
| After reset | Empty, cleared in 512 clocks |

- **During a fetch:** words of the new line can be used as they arrive, and hits elsewhere still answer. A second miss waits for the fetch to end.
- **Writes:** the 6502 is told at once that a write is done. If that write is still waiting for the SDRAM, the next access waits behind it.
- **Other ports:** the cache does not see what they write, unless they say so on `FORGET`. Then it drops that address. The firmware's port [`sdram_firmware_port`](../../rtl/components/sdram_firmware_port.vhdl) does that: it writes, reads the same word back to know that the write is done, and then tells the cache. Only then the firmware's write is complete. VBXE and sample memory must never be read through it, so the 6502 has to reach them through ports 2 and 3.
- **Registers and block RAM:** these never reach the cache, as the decoder answers them itself.
- **Slower FPGAs:** with the generic `registered=1` the answer comes from registers, one core clock later. It cuts the path from the tags and data to the 6502. In simulation the 6502 then reaches 9.9x with 4KB of cache, and at 1x each bus cycle is still the same as with block RAM.

### Which port goes first

1. Port 0, the Atari, always.
2. Then any port that has waited more than 32 core clocks, set by a generic for each port.
3. Then ports 1, 2 and 3 in that order.

This is decided again in each core clock, for each 32-bit word. If the first choice is still waiting for its row to open, a later port with an open row can use the clock.

Two exceptions protect the first choice. If it needs a different row in a bank, later ports may not keep using the old row. If it is a write waiting for the bus to turn round, later reads may not get in front.

### What a port can ask for

- **Reads:** 4, 8, 16 or 32 bytes. The wanted word comes first, then the rest of that aligned block.
- **Writes:** 4 bytes per request, with an enable for each byte. A burst is one request in each clock.
- **Queue:** each port holds the request being done and the next one, and keeps them in order.

### Rows and banks

A row is 1KB. It stays open after use, and closes only when a request needs another row in that bank, or for a refresh. The controller looks at each port's next request too, and opens its row early if that bank is free.

| Wait at 115 MHz | SDRAM clocks |
| --- | --- |
| Open a row, then read or write | 3 |
| Close a row, then open another | 3 |
| Open a row, then close it | at least 6 |
| Open two rows in the same bank | at least 8 apart |
| Open rows in two banks | at least 2 apart |
| Write, then close the row | 3 |
| Read, then write, any bank | 6 |
| Refresh, then open a row | 9 |

Opening and closing in one bank can overlap data moving in another. That is what the extra banks buy. The wait between a read and a write is on the shared data bus, so banks don't help there.

### Refresh

One refresh is due each 7.8 µs, and the controller counts those not yet done. A refresh closes all four banks, so the next access to each has to open its row again. It starts when:

- 1 is due and Antic is in a refresh cycle,
- 2 are due and no port wants anything,
- 8 are due and the Atari wants nothing,
- 12 are due, whatever is waiting.

## Banks and ports

Each bank of the 32MB chip is 8MB, so today's whole memory map fits in one bank unchanged.

| Port, highest priority first | Bank | Use |
| --- | --- | --- |
| 0: cache | 0 | 6502 and Antic, with today's 8MB map. Also MEMAC, their way into VBXE's memory |
| 1: VBXE picture | 2 and 3 | Bursts of 16 bytes, read ahead of the beam |
| 2: PokeyMAX samples | 1 | Its own bank, with room for up to 8MB instead of 64KB |
| 3: VBXE blitter | 2 and 3 | Through a 4KB cache |
| 4: firmware | 0 | The ZPU or STM32, in the same 8MB as port 0. Without a cache |

VBXE gets two banks so a copy can often keep its source and destination rows open together.

PokeyMAX's samples are connected on EclaireXL, through `sdram_byte_port` and the generic `sample_ram_port` of `atari800core`. This works on the board, playing and recording. Without VBXE they are on port 1, and the firmware is on port 2. The 6502 still waits after it uses RAMDATA until that byte is written or read ahead, as before. With PokeyMAX playing 4 channels and running the copper, and no ANTIC or ZPU traffic, the slowest 6502 access in the simulation is complete in clock 11 of 32.

### VBXE

VBXE was written for memory that always answers at once, with one access after the other in 8 slots of each Atari cycle. With the generic `vbxe_split_memory=1` it has three separate ways to its memory, and [`vbxe_sdram`](../../rtl/a8core/vbxe/vbxe_sdram.vhdl) connects them to the ports. Without it nothing changes, so other boards can keep their fast RAM.

- **Picture** (`vbxe_sdram_display`): the overlay, the XDL and the colour map are each read ahead, two blocks of 16 bytes at a time. A byte that is there takes 2 clocks. Characters of a font are read one at a time, when their code is known.
- **MEMAC**: straight to the SDRAM, on the Atari's port. The 6502 and ANTIC wait for either that or their own memory, so they never compete, and `sdram_share` is enough to join them.
- **Blitter** (`vbxe_blitter_slots`): VBXE still counts the slots that the original would have given the blitter. The blitter takes a step for each, as soon as its last access is complete. If it has to wait it catches up afterwards, but it is never faster than the original.

What can differ from a VBXE with its own fast RAM:

- The picture is read up to 32 bytes ahead, and once a line. A write that is less than that ahead of the beam shows one line later.
- The blitter is late when its steps are wide, as each byte is then a miss. The result is right, but it finishes later.
- The blitter's last writes may still be queued when it says that it is ready. The controller does them within a few clocks.

### How VBXE's 512KB is split

VBXE's memory alternates between banks 2 and 3 every 1KB, which is one SDRAM row, not every other word. An open row already delivers 4 bytes in each core clock, so alternating words can't make a burst faster. It only keeps two banks busy with one stream.

| Core clocks per 32 bytes | Picture read in order | Copy to an even number of KB away | Copy to an odd number of KB away |
| --- | --- | --- | --- |
| All in one bank | 9.1 | 24.4 | 24.4 |
| Alternate each 1KB | 9.0 | 24.2 | 19.7 |
| Alternate each word | 9.0 | 26.0 | 26.0 |

These are from simulation of the controller with a simple copy engine and one Atari write per cycle. That bench is not in the repository. The minimum is 8 for a read and 16 for a copy.

With 1KB blocks, a copy is faster when source and destination fall in different banks, about half of the time for unrelated addresses. A 2KB font also fits in two rows, one in each bank, so both can stay open. The split is only wiring of address bits, in `vbxe_sdram`.

## MiST and Turbo Chameleon

These have a 25K logic element Cyclone III and use [`sdram_atari`](../../rtl/components/sdram_atari.vhdl): a 4KB cache with `registered=1` on port 0 and `fast_command=0`. Their PokeyMAX has no samples; `sample_port=1` adds port 1 for them. `multiport=0` builds the old controller instead. None of these boards has been through Quartus or on a board with this yet.

## Getting past 15x

Memory is no longer the limit at about 15x. The same program from block RAM also reaches only 15.5x, not 32x, because the address decoder takes two core clocks for each read: one to ask, one to answer.

Reaching 32x needs a read in every clock. The 6502's next address depends on the byte just read, so that byte would have to go through the 6502 and the decoder and back into the RAM within one 17 ns clock. The decoder's comments already call this address path the longest in the core. It is a separate project in the 6502 and decoder, and the SDRAM side would not need to change for it.

## Not proven yet

- **Timing in Quartus with four ports.** With two ports the EclaireXL v3 (A4) meets timing inside the FPGA, with `fast_command=0`. The arbiter has since been made shorter: by logic levels four ports now take less than those two did, but that build has not been made.
- **Real software.** The test program is small compiled C, which suits a cache. Code that jumps around more will run slower than 15x.
- **Other SDRAM chips.** The timing model covers the usual -6 and -7 parts, and one board with an AS4C16M16SA-6 has run it.

## Next steps

1. Done: EclaireXL v3 with only the Atari's port. It passes XRAM21 at 1x and 32x on the board.
2. Done: PokeyMAX's samples on their own port and bank, playing and recording on the board.
3. VBXE on ports 1 and 3, and MEMAC on port 0. A demo runs on the board at 2x and 32x, 1x is still to be tried. The PBI and cartridge port are off in that build.
