#!/bin/bash
# Tests of the POKEY reference model, with GHDL. usage: ./run.sh [test ...]
set -e
cd "$(dirname "$0")/.."
W=$(mktemp -d); trap 'rm -rf $W' EXIT
O="--std=08 --workdir=$W"
ghdl -a $O pokey_decap/pokey_decap_pkg.vhdl pokey_decap/pokey_decap_cells.vhdl pokey_decap/pokey_decap_sheet?.vhdl \
  pokey_decap/pokey_decap.vhdl tb_pokey_decap/tb_pokey_decap.vhd
pids=""; fail=0
for t in ${@:-random timers irq keyboard pots serial}; do
  timeout 900 ghdl --elab-run $O tb_pokey_decap -gtest=$t --ieee-asserts=disable > $W/log.$t 2>&1 & pids="$pids $!"
done
for p in $pids; do wait $p || fail=1; done
cat $W/log.* | sed 's/^[^ ]*vhd:[0-9]*:[0-9]*:@//'
[ $fail = 0 ] && echo "ALL PASSED" || { echo FAILED; exit 1; }
