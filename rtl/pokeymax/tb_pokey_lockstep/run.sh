#!/bin/bash
# Lockstep comparison of pokey.vhdl with the die model. Needs ghdl and python3.
# usage: run.sh [-c coredir] [group ...]     coredir: where pokey.vhdl and pokey_*.vhdl are (default ../pokey)
# The slow groups keyboard and pots only run when named. All the others take about a minute on four cores.
set -e
cd "$(dirname "$0")"; C=../pokey
if [ "$1" = -c ]; then C=$2; shift 2; fi
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
X=../../components; A=../../a8core; D=../pokey_decap
ghdl -a --std=08 -fsynopsys -frelaxed --workdir="$W" $X/complete_address_decoder.vhdl $X/synchronizer.vhdl $X/delay_line.vhdl \
  $X/latch_delay_line.vhdl $A/wide_delay_line.vhdl $X/syncreset_enable_divider.vhd $A/enable_divider.vhdl "$C"/pokey_*.vhdl "$C"/pokey.vhdl \
  $D/pokey_decap_pkg.vhdl $D/pokey_decap_cells.vhdl $D/pokey_decap_sheet?.vhdl $D/pokey_decap.vhdl tb_pokey_lockstep.vhd
[ $# -gt 0 ] || set -- hpf audio irq init serout twotone serin extclk potsfast
printf '%s\n' "$@" | xargs -P "$(nproc)" -I{} sh -c 'python3 compare.py "$1" {} > "$1/{}.out" 2>&1 || echo "{}: failed" >> "$1/{}.out"' sh "$W"
for g in "$@"; do cat "$W/$g.out"; done
