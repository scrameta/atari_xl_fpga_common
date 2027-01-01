#!/bin/bash
# Tests cpu6502_cache + cpu6502_map_table against the real address_decoder (GHDL 4.x).
# Also verifies VHDL-93 syntax compatibility for Quartus on the new cache files.
set -e
cd "$(dirname "$0")"
W=$(mktemp -d)
trap 'rm -rf $W' EXIT
A=..

# 1. Quartus VHDL-93 compatibility check on the new RTL files
echo "Checking VHDL-93 compatibility..."
ghdl -a --std=93 -fsynopsys --workdir=$W -Wno-hide \
	$A/address_decoder_pkg.vhdl $A/cpu6502_cache_ram.vhdl $A/cpu6502_map_table.vhdl $A/cpu6502_cache.vhdl

# 2. Full simulation with real address_decoder
rm -f $W/*.cf $W/*.o
O="--std=08 -fsynopsys -frelaxed --workdir=$W -Wno-hide -Wno-library -Wno-binding"
ghdl -a $O $A/../components/generic_ram_infer.vhdl $A/mmu.vhdl $A/pbi_area.vhdl $A/cart_logic.vhd $A/freezer_logic.vhd \
	$A/address_decoder_pkg.vhdl $A/ram_banks.vhdl $A/freezer_area.vhdl $A/atari_map.vhdl $A/atari5200_map.vhdl \
	$A/pbi_cycles.vhdl $A/memory_arbiter.vhdl $A/memory_data_select.vhdl $A/sdram_address.vhdl $A/vbxe_hide.vhdl $A/address_decoder.vhdl \
	$A/cpu6502_cache_ram.vhdl $A/cpu6502_map_table.vhdl $A/cpu6502_cache.vhdl \
	tb_cpu6502_cache.vhd
ghdl -e $O -o $W/tb_cpu6502_cache tb_cpu6502_cache 2>/dev/null || true

for sb in 12 13; do
	echo "== size_bits=$sb =="
	$W/tb_cpu6502_cache -gsize_bits=$sb -gops=${OPS:-25000} -gseed=${SEED:-1} --ieee-asserts=disable-at-0
done
