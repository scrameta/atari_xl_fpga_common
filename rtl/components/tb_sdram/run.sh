#!/bin/bash
# GHDL 4.x test of sdram_multiport and sdram_cache. usage: ./run.sh [seeds]
set -e
cd "$(dirname "$0")/.."
GHDL=${GHDL:-ghdl}
W=$(mktemp -d); trap 'rm -rf $W' EXIT
O="--std=08 -frelaxed -Wno-hide -Wno-shared -Wno-specs --workdir=$W"
$GHDL -a $O sdram_pkg.vhdl sdram_{timer,bank,port,refresh,or_before,arbiter,init,pins,multiport}.vhdl \
  tb_sdram/sdram_cache_ram_check.vhd sdram_cache.vhdl tb_sdram/sdram_model.vhd tb_sdram/tb_sdram.vhd
cd $W; $GHDL -e $O tb_sdram
run() { $GHDL -r $O tb_sdram $* > log.$n 2>&1 || echo FAILED >> log.$n; }
n=0; start() { n=$((n+1)); echo "== $*" > name.$n; run $* & }
for s in $(seq 1 ${1:-2}); do start -gseed=$s; done
start -gseed=21 -gpaced=1 -glimit=24 -gaccesses=15000
start -gseed=22 -gpaced=1 -glimit=24 -gaccesses=15000 -gfast_command=0
start -gseed=11 -gfast_command=0
start -gseed=13 -gfast_command=0 -gregistered=1
start -gseed=23 -gpaced=1 -glimit=25 -gaccesses=15000 -gfast_command=0 -gregistered=1
start -gseed=12 -grow_width=12 -gcolumn_width=8 -gaccesses=5000
wait
for i in $(seq 1 $n); do cat name.$i; sed 's/^.*(report note): //' log.$i | grep -v @0ms; done
grep -q FAILED log.* && { echo FAILED; exit 1; }
echo "ALL PASSED"
