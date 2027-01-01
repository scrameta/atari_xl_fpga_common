#!/bin/bash
# memory_masters with its memories, GHDL 4.x. About a minute. usage: ./run.sh [generics, as -gsdram=2 -gseed=3]
set -e
cd "$(dirname "$0")"
W=$(mktemp -d)
trap 'rm -rf $W' EXIT
O="--std=08 -frelaxed --workdir=$W -Wno-hide -Wno-shared -Wno-specs -Wno-library"
A=..
C=../../components
ghdl -a $O $C/sdram_pkg.vhdl $C/sdram_{timer,bank,port,refresh,or_before,arbiter,init,pins,multiport}.vhdl $C/generic_ram_infer.vhdl \
	$C/sdram_cache_ram.vhdl $C/sdram_cache.vhdl $C/sdram_byte_port.vhdl $C/sdram_firmware_port.vhdl $C/sdram_statemachine.vhdl $C/sdram_atari.vhdl \
	$C/tb_sdram/sdram_model.vhd $A/firmware_address_pkg.vhdl $A/memory_access_pkg.vhdl $A/memory_share.vhdl $A/firmware_port.vhdl $A/memory_masters.vhdl \
	tb_memory_masters.vhd
ghdl -e $O tb_memory_masters 2>/dev/null || true
if [ $# -gt 0 ]; then configurations=("$*"); else
	configurations=(
		"-gsdram=0"                           # small boards: one memory for both
		"-gsdram=0 -ggap=30"
		"-gsdram=1"
		"-gsdram=2"                           # EclaireXL v3, tonnere: the firmware with its own port
		"-gsdram=2 -ggap=30 -gseed=2"
		"-gsdram=2 -gregistered=0 -ggap=5 -gseed=3"
	)
fi
pids=()
for i in "${!configurations[@]}"; do
	ghdl -r $O tb_memory_masters ${configurations[$i]} --ieee-asserts=disable-at-0 > $W/$i.log 2>&1 &
	pids+=($!)
done
ok=1
for i in "${!configurations[@]}"; do
	wait ${pids[$i]} || true
	echo "== ${configurations[$i]}"; sed 's/^.*(report note): //' $W/$i.log | grep -v "^simulation finished"
	grep -q PASSED $W/$i.log || ok=0
done
if [ $ok = 1 ]; then echo "ALL PASSED"; else echo FAILED; exit 1; fi
