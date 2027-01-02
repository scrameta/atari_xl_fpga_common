#!/bin/bash
# Tests cpu6502_cache + cpu6502_map_table against the real address_decoder (GHDL 4.x).
# Also verifies VHDL-93 syntax compatibility for Quartus on the new cache files.
set -e
cd "$(dirname "$0")"
W=$(mktemp -d)
trap 'rm -rf $W' EXIT
A=..

# 1. Quartus VHDL-93 compatibility check on the new/modified RTL files
echo "Checking VHDL-93 compatibility..."
ghdl -a --std=93 -fsynopsys -fexplicit --workdir=$W -Wno-hide \
	$A/../components/generic_ram_infer.vhdl $A/mmu.vhdl $A/pbi_area.vhdl $A/cart_logic.vhd $A/freezer_logic.vhd \
	$A/address_decoder_pkg.vhdl $A/ram_banks.vhdl $A/freezer_area.vhdl $A/atari_map.vhdl $A/atari5200_map.vhdl \
	$A/pbi_cycles.vhdl $A/memory_arbiter.vhdl $A/memory_data_select.vhdl $A/sdram_address.vhdl $A/vbxe_hide.vhdl $A/address_decoder.vhdl \
	$A/cpu_65xx_e.vhd $A/cpu_65xx_a.vhd $A/cpu.vhd $A/cpu_6510.vhd \
	$A/cpu6502_cache_ram.vhdl $A/cpu6502_map_table.vhdl $A/cpu6502_cache.vhdl $A/cpu_decoder_arbiter.vhdl

# 2. Full simulation with real address_decoder
rm -f $W/*.cf $W/*.o
O="--std=08 -fsynopsys -frelaxed --workdir=$W -Wno-hide -Wno-library -Wno-binding"
ghdl -a $O $A/../components/generic_ram_infer.vhdl $A/mmu.vhdl $A/pbi_area.vhdl $A/cart_logic.vhd $A/freezer_logic.vhd \
	$A/address_decoder_pkg.vhdl $A/ram_banks.vhdl $A/freezer_area.vhdl $A/atari_map.vhdl $A/atari5200_map.vhdl \
	$A/pbi_cycles.vhdl $A/memory_arbiter.vhdl $A/memory_data_select.vhdl $A/sdram_address.vhdl $A/vbxe_hide.vhdl $A/address_decoder.vhdl \
	$A/cpu6502_cache_ram.vhdl $A/cpu6502_map_table.vhdl $A/cpu6502_cache.vhdl $A/cpu_decoder_arbiter.vhdl \
	tb_cpu6502_cache.vhd
(
	cd "$W"
	ghdl -m $O tb_cpu6502_cache

	for sb in 12 13; do
		for rd in 0 1; do
			echo "== size_bits=$sb reg_dec=$rd =="
			ghdl -r $O tb_cpu6502_cache -gsize_bits=$sb -greg_dec=$rd -gops=${OPS:-25000} -gseed=${SEED:-1} --ieee-asserts=disable-at-0
		done
	done
)
