#!/bin/bash
# cpu_cache with sdram_multiport, GHDL 4.x. About a minute. usage: ./run.sh [generics, as -gmode=2 -gtrace_file=/x/trace.txt -gsteps=100000]
set -e
cd "$(dirname "$0")"
GHDL=${GHDL:-ghdl}
W=$(mktemp -d)
trap 'rm -rf $W' EXIT
O="--std=08 -frelaxed --workdir=$W -Wno-hide -Wno-shared -Wno-specs -Wno-library"
C=../../components
# random bytes, without STP and WAI
awk 'BEGIN{srand(1); for(i=0;i<262144;i++){b=int(rand()*256); if(b==219||b==203)b=234; printf "%02X\n",b}}' > $W/memory
$GHDL -a $O $C/sdram_pkg.vhdl $C/sdram_{timer,bank,port,refresh,or_before,arbiter,init,pins,multiport}.vhdl $C/tb_sdram/sdram_model.vhd \
	../../cpu_65816/cpu_65816_pkg.vhdl ../../cpu_65816/cpu_65816.vhdl ../cpu_write_buffer.vhdl cpu_cache_ram_check.vhd ../cpu_cache.vhdl tb_cpu_cache.vhd
(cd $W; $GHDL -e $O tb_cpu_cache)
if [ $# -gt 0 ]; then configurations=("$*"); else
	configurations=(
		"-gmode=0"
		"-gmode=0 -gseed=2 -ghold_percent=20 -ggap=10"
		"-gmode=0 -gseed=3 -ghold_percent=70 -gsteps=150000"
		"-gmode=1 -gseed=4"
		"-gmode=1 -gseed=5 -ghold_percent=20"
		"-gmode=1 -gseed=6 -ggap=5"
	)
fi
pids=()
for i in "${!configurations[@]}"; do
	(cd $W; $GHDL -r $O tb_cpu_cache -gmemory_file=$W/memory ${configurations[$i]} --ieee-asserts=disable --max-stack-alloc=0 > $W/$i.log 2>&1) &
	pids+=($!)
done
ok=1
for i in "${!configurations[@]}"; do
	wait ${pids[$i]} || true
	echo "== ${configurations[$i]}"; sed 's/^.*(report note): //' $W/$i.log | grep -v "^simulation finished" | tail -5
	grep -q PASSED $W/$i.log || ok=0
done
if [ $ok = 1 ]; then echo "ALL PASSED"; else echo FAILED; exit 1; fi
