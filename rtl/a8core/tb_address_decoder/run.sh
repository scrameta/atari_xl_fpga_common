#!/bin/bash
# The address decoder against the one before it was split, which comes from git. For all settings of the boards, about a minute.
# ONLY=name for one of the configurations below, BUNDLES=how many times the masters ask, SEED=another
set -e
cd "$(dirname "$0")"
OLD=7c270f1
W=$(mktemp -d)
trap 'rm -rf $W' EXIT
git show $OLD:./../address_decoder.vhdl | sed -E 's/(ENTITY|END|OF) address_decoder\b/\1 address_decoder_old/' > $W/address_decoder_old.vhdl
O="--std=08 -fsynopsys -frelaxed --workdir=$W -Wno-hide -Wno-library -Wno-binding"
A=..
ghdl -a $O $A/../components/generic_ram_infer.vhdl $A/mmu.vhdl $A/pbi_area.vhdl $A/cart_logic.vhd $A/freezer_logic.vhd \
	$A/address_decoder_pkg.vhdl $A/ram_banks.vhdl $A/freezer_area.vhdl $A/atari_map.vhdl $A/atari5200_map.vhdl \
	$A/pbi_cycles.vhdl $A/memory_arbiter.vhdl $A/memory_data_select.vhdl $A/sdram_address.vhdl $A/vbxe_hide.vhdl $A/address_decoder.vhdl \
	$A/firmware_address_pkg.vhdl $A/memory_access_pkg.vhdl $A/memory_share.vhdl $A/firmware_port.vhdl $A/memory_masters.vhdl \
	$W/address_decoder_old.vhdl tb_pkg.vhd side.vhd tb_address_decoder.vhd
ghdl -e $O tb_address_decoder 2>/dev/null || true

configurations=(
	"sdram -ginternal_ram=0"                                                  # mist, mcctv, chameleon
	"block_ram -ginternal_ram=65536"                                          # EclaireXL
	"sram_512k -ginternal_ram=524288"                                         # tonnere before
	"sram_2mb -ginternal_ram=2097152 -gram_address_width=21"                  # tonnere
	"block_ram_16k -ginternal_ram=16384 -gcovox=0"
	"aeon_lite -glow_memory=1 -ginternal_ram=0"
	"papilio_duo -glow_memory=2 -ginternal_ram=0"
	"5200 -gsystem=10 -ginternal_ram=0 -gcovox=0"
	"5200_block_ram -gsystem=10 -ginternal_ram=16384 -gcovox=0"
)
pids=()
for c in "${configurations[@]}"; do
	set -- $c "" ; name=$1; shift
	[ -n "$ONLY" ] && [ "$ONLY" != "$name" ] && continue
	ghdl -r $O tb_address_decoder "${@:1:$#-1}" -gseed=${SEED:-1} -gbundles=${BUNDLES:-10000} --ieee-asserts=disable-at-0 > $W/$name.log 2>&1 &
	pids+=("$!:$name")
done
ok=1
for p in "${pids[@]}"; do
	name=${p#*:}
	wait ${p%%:*} || true
	if grep -q PASSED $W/$name.log && ! grep -q "error)" $W/$name.log; then echo "$name: $(grep -o 'PASSED.*' $W/$name.log)"; else echo "$name: FAILED"; grep -v "^ghdl\|^  from" $W/$name.log | head -${LINES_SHOWN:-30}; ok=0; fi
done
[ $ok = 1 ] && echo "ALL PASSED"
